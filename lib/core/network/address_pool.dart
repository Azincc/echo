import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:echoes/core/constants/api_constants.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/core/utils/logger.dart';

extension ServerAddressRouteIdentity on ServerAddress {
  (String, String, String) get routeIdentity => (libraryId, id, url);
}

/// 地址池：管理一个音乐库的多个地址
class AddressPool {
  static const _tag = 'ADDR_POOL';
  final Dio _dio;
  final DateTime Function() _now;
  final Map<String, String> Function(ServerAddress)? probeParameters;

  static const _retryDelays = [
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
  ];
  final _failedProbes =
      <(String, String, String), ({int stage, DateTime after})>{};

  List<ServerAddress> _addresses = [];
  ServerAddress? _activeAddress;
  ServerAddress? _publishedActive;
  final _reportedAddresses = <(String, String, String), ServerAddress>{};
  Future<ServerAddress?>? _probeAllFuture;
  bool _probeRefresh = false;
  (String, String, String)? _probeExcludedRoute;
  Completer<void>? _routeDecision;
  final _verifiedRoutes = <(String, String, String)>{};
  int _addressGeneration = 0;
  final _probes = <(String, String, String), int>{};
  final void Function(Set<String>)? onProbesChanged;

  /// Reports once a round has verified its active route or exhausted all routes.
  final void Function(String? libraryId)? onProbeRoundChanged;

  /// 自动回退开关：手动选择线路后，线路挂掉是否自动切换到可用线路
  bool autoFallback = true;

  // Callback to persist changes (e.g. latency updates)
  final Function(ServerAddress address)? onAddressUpdated;

  // Callback when active address changes
  final Function(ServerAddress? address)? onActiveAddressChanged;

  AddressPool(
    this._dio, {
    DateTime Function()? now,
    this.probeParameters,
    this.onAddressUpdated,
    this.onActiveAddressChanged,
    this.onProbesChanged,
    this.onProbeRoundChanged,
  }) : _now = now ?? DateTime.now;

  List<ServerAddress> get addresses => List.unmodifiable(_addresses);
  ServerAddress? get activeAddress => _activeAddress;
  ServerAddress? get readyAddress {
    final active = _activeAddress;
    if (active == null ||
        active.status != ServerAddressStatus.ok ||
        !_verifiedRoutes.contains(active.routeIdentity)) {
      return null;
    }
    return active;
  }

  bool get isProbingAll => _probeAllFuture != null;

  bool isProbeDue(ServerAddress address) {
    final retry = _failedProbes[address.routeIdentity];
    return retry == null || !_now().isBefore(retry.after);
  }

  void _recordProbeResult(ServerAddress address) {
    final route = address.routeIdentity;
    if (address.status == ServerAddressStatus.ok) {
      _verifiedRoutes.add(route);
      _failedProbes.remove(route);
      return;
    }
    _verifiedRoutes.remove(route);
    final previous = _failedProbes[route];
    final stage = previous == null
        ? 0
        : (previous.stage + 1).clamp(0, _retryDelays.length - 1);
    _failedProbes[route] = (
      stage: stage,
      after: _now().add(_retryDelays[stage]),
    );
  }

  /// 当前是否处于手动模式（有锁定的地址）
  bool get isManualMode => _activeAddress?.isLocked == true;

  void setAddresses(List<ServerAddress> newAddresses) {
    Logger.infoWithTag(_tag, 'setAddresses count=${newAddresses.length}');
    final libraryChanged =
        _addresses.firstOrNull?.libraryId !=
        newAddresses.firstOrNull?.libraryId;
    final routesChanged =
        libraryChanged ||
        newAddresses.length != _addresses.length ||
        newAddresses.any(
          (a) => !_addresses.any((b) => b.id == a.id && b.url == a.url),
        );
    final restartProbe = routesChanged && _probeAllFuture != null;
    if (routesChanged) {
      _addressGeneration++;
      _probeAllFuture = null;
      _finishRouteDecision(_routeDecision);
      _routeDecision = null;
    }
    if (libraryChanged) onProbeRoundChanged?.call(null);
    final previous = {for (final a in _addresses) a.routeIdentity: a};
    final configured = newAddresses.map((a) => a.routeIdentity).toSet();
    _verifiedRoutes.retainAll(configured);
    _failedProbes.removeWhere((route, _) => !configured.contains(route));
    _reportedAddresses.removeWhere((route, _) => !configured.contains(route));
    _addresses = newAddresses.map((address) {
      final route = address.routeIdentity;
      _reportedAddresses.putIfAbsent(route, () => address);
      final measured = previous[route];
      return measured == null
          ? address
          : address.copyWith(
              status: measured.status,
              lastLatencyMs: measured.lastLatencyMs,
            );
    }).toList()..sort((a, b) => a.priority.compareTo(b.priority));
    if (routesChanged && _probes.isNotEmpty) _publishProbes();

    // If active address is not in new list, reset or pick best
    if (_activeAddress != null) {
      _setActiveAddress(
        _addresses
            .where((a) => a.routeIdentity == _activeAddress!.routeIdentity)
            .firstOrNull,
      );
    }

    // 不立即选定 active，而是触发探测让 probeAll 选最优可达地址
    if (_activeAddress == null && _addresses.isNotEmpty) {
      final locked = _addresses.where((a) => a.isLocked).firstOrNull;
      if (locked != null) _setActiveAddress(locked);
      Logger.debugWithTag(_tag, 'no active address, probing all candidates');
      probeAll();
    } else if (restartProbe && _addresses.isNotEmpty) {
      probeAll();
    }
  }

  /// 启动时全量探测，选择最优可达地址
  Future<ServerAddress?> probeAll({bool networkChanged = false}) {
    // An in-flight ping from the old interface cannot verify the new one.
    if (networkChanged) {
      _addressGeneration++;
      _probeAllFuture = null;
      _verifiedRoutes.clear();
      _failedProbes.clear();
      _finishRouteDecision(_routeDecision);
    }
    return _probeAll(networkChanged: networkChanged);
  }

  Future<ServerAddress?> _probeAll({
    bool networkChanged = false,
    ServerAddress? failedAddress,
  }) {
    final inFlight = _probeAllFuture;
    if (inFlight != null) {
      Logger.debugWithTag(_tag, 'probeAll joined: existing probe in progress');
      return inFlight;
    }

    _probeRefresh = networkChanged;
    _probeExcludedRoute = failedAddress?.routeIdentity;
    final decision = _routeDecision = Completer<void>();
    final future = _probeAllInternal(
      networkChanged: networkChanged,
      decision: decision,
      failedAddress: failedAddress,
    );
    _probeAllFuture = future;
    future.whenComplete(() {
      _finishRouteDecision(decision);
      if (identical(_probeAllFuture, future)) {
        _probeAllFuture = null;
      }
    });
    return future;
  }

  static void _finishRouteDecision(Completer<void>? decision) {
    if (decision != null && !decision.isCompleted) decision.complete();
  }

  /// Waits for a verified active route, without waiting for slower backups.
  Future<ServerAddress?> waitForReadyAddress({
    bool refresh = false,
    ServerAddress? failedAddress,
  }) async {
    final libraryId = _addresses.firstOrNull?.libraryId;
    if (libraryId == null) return null;
    final ready = readyAddress;
    if (!refresh && ready != null) return ready;
    final failed = _activeAddress;
    final knownFailure =
        failed != null &&
            failed.status == ServerAddressStatus.failed &&
            failed.routeIdentity == failedAddress?.routeIdentity
        ? failed
        : null;
    if (knownFailure != null && knownFailure.isLocked && !autoFallback) {
      return null;
    }
    if (refresh &&
        isProbingAll &&
        (!_probeRefresh ||
            _probeExcludedRoute != knownFailure?.routeIdentity ||
            _routeDecision!.isCompleted)) {
      // An ordinary round can still accept a ping from the failed stream route.
      _addressGeneration++;
      _probeAllFuture = null;
      _finishRouteDecision(_routeDecision);
    }
    unawaited(_probeAll(networkChanged: refresh, failedAddress: knownFailure));
    while (true) {
      final decision = _routeDecision;
      if (decision == null) return null;
      await decision.future;
      if (_addresses.firstOrNull?.libraryId != libraryId) return null;
      if (identical(decision, _routeDecision)) return readyAddress;
    }
  }

  Future<ServerAddress?> _probeAllInternal({
    required bool networkChanged,
    required Completer<void> decision,
    required ServerAddress? failedAddress,
  }) async {
    final generation = _addressGeneration;
    if (_addresses.isEmpty) {
      Logger.warnWithTag(_tag, 'probeAll skipped: empty address list');
      return null;
    }

    Logger.debugWithTag(
      _tag,
      'probeAll start, count=${_addresses.length} '
      'manualMode=$isManualMode autoFallback=$autoFallback '
      'active=${_activeAddress?.label ?? 'none'} '
      'candidates=${_summarizeCandidates()}',
    );

    final results = <(String, String, String), ServerAddressStatus>{
      if (failedAddress != null)
        failedAddress.routeIdentity: ServerAddressStatus.failed,
    };
    var reported = false;
    await Future.wait(
      _addresses.map((addr) async {
        if (addr.routeIdentity == failedAddress?.routeIdentity) return;
        final probed = await probeAddress(addr);
        if (generation != _addressGeneration) return;
        _applyProbeResult(probed);
        results[probed.routeIdentity] = probed.status;
        _selectVerifiedRoute(results, networkChanged: networkChanged);
        final active = _activeAddress;
        if (!reported &&
            active?.status == ServerAddressStatus.ok &&
            results[active!.routeIdentity] == ServerAddressStatus.ok) {
          reported = true;
          _finishRouteDecision(decision);
          onProbeRoundChanged?.call(active.libraryId);
        } else if (active != null &&
            active.isLocked &&
            !autoFallback &&
            results[active.routeIdentity] == ServerAddressStatus.failed) {
          _finishRouteDecision(decision);
        }
      }),
    );
    if (generation != _addressGeneration) return _activeAddress;

    // 手动模式下只更新延迟数据，不切换活跃地址
    if (isManualMode) {
      // 更新当前活跃地址的探测结果
      final updatedActive = _addresses
          .where((a) => a.id == _activeAddress!.id)
          .firstOrNull;
      if (updatedActive != null) {
        _setActiveAddress(updatedActive);
        Logger.infoWithTag(
          _tag,
          'manual mode keeps active address: ${updatedActive.label}'
          ' status=${updatedActive.status.name}'
          ' latency=${updatedActive.lastLatencyMs ?? -1}ms',
        );
      }
    } else {
      // 自动模式：选择最优可达地址
      final newActive =
          _addresses
              .where(
                (a) =>
                    results[a.routeIdentity] == ServerAddressStatus.ok &&
                    a.status == ServerAddressStatus.ok,
              )
              .firstOrNull ??
          _activeAddress ??
          _addresses.first;
      _setActiveAddress(newActive);
      if (readyAddress == null) {
        Logger.warnWithTag(_tag, 'probeAll completed but no available address');
      }
    }
    if (!reported) onProbeRoundChanged?.call(_addresses.first.libraryId);
    return _activeAddress;
  }

  Future<ServerAddress> probeAddress(ServerAddress address) async {
    final route = address.routeIdentity;
    _probes[route] = (_probes[route] ?? 0) + 1;
    if (_probes[route] == 1) _publishProbes();
    try {
      return await _measureAddress(address);
    } finally {
      final remaining = _probes[route]! - 1;
      if (remaining == 0) {
        _probes.remove(route);
        _publishProbes();
      } else {
        _probes[route] = remaining;
      }
    }
  }

  void _publishProbes() {
    onProbesChanged?.call(
      Set.unmodifiable(
        _addresses
            .where((a) => _probes.containsKey(a.routeIdentity))
            .map((a) => a.id),
      ),
    );
  }

  Future<ServerAddress> _measureAddress(ServerAddress address) async {
    final start = DateTime.now();
    try {
      final base = address.url.replaceFirst(RegExp(r'/+$'), '');
      final response = await _dio
          .get(
            '$base${ApiConstants.ping}',
            queryParameters: {...?probeParameters?.call(address), 'f': 'json'},
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
              sendTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
            ),
          )
          .timeout(const Duration(seconds: 5));

      final latency = DateTime.now().difference(start).inMilliseconds;
      Logger.debugWithTag(
        _tag,
        'probe response: ${address.label} status=${response.statusCode} '
        'latency=${latency}ms',
      );
      final status = response.statusCode;
      if (status != null &&
          status >= 200 &&
          status < 300 &&
          status != 204 &&
          status != 205 &&
          _hasSuccessfulPing(response.data)) {
        Logger.debugWithTag(
          _tag,
          'probe success: ${address.label} latency=${latency}ms',
        );
        return address.copyWith(
          status: ServerAddressStatus.ok,
          lastLatencyMs: latency,
        );
      } else {
        Logger.warnWithTag(
          _tag,
          'probe failed (status=${response.statusCode}) for ${address.label}',
        );
        return address.copyWith(
          status: ServerAddressStatus.failed,
          lastLatencyMs: null,
        );
      }
    } catch (e) {
      final latency = DateTime.now().difference(start).inMilliseconds;
      Logger.warnWithTag(
        _tag,
        'probe exception for ${address.label} '
        'latency=${latency}ms (${e.runtimeType})',
      );
      return address.copyWith(
        status: ServerAddressStatus.failed,
        lastLatencyMs: null,
      );
    }
  }

  static bool _hasSuccessfulPing(Object? data) {
    final body = data is String ? jsonDecode(data) : data;
    return switch (body) {
      {'subsonic-response': {'status': 'ok'}} => true,
      _ => false,
    };
  }

  String _summarizeCandidates() {
    return _addresses
        .map(
          (address) =>
              '${address.label}@${address.url}'
              '[p=${address.priority},'
              'status=${address.status.name},'
              'locked=${address.isLocked},'
              'lat=${address.lastLatencyMs ?? -1}]',
        )
        .join('; ');
  }

  void _applyProbeResult(ServerAddress probed) {
    final index = _addresses.indexWhere(
      (a) => a.routeIdentity == probed.routeIdentity,
    );
    if (index == -1) return;
    _recordProbeResult(probed);
    final current = _addresses[index];
    final updated = current.copyWith(
      status: probed.status,
      lastLatencyMs: probed.lastLatencyMs,
    );
    _addresses[index] = updated;
    _reportAddress(updated);

    if (_activeAddress?.id == updated.id) {
      _setActiveAddress(updated);
    }

    Logger.debugWithTag(
      _tag,
      'updated probe result: ${updated.label}'
      ' status=${updated.status.name}'
      ' latency=${updated.lastLatencyMs ?? -1}ms',
    );
  }

  void _selectVerifiedRoute(
    Map<(String, String, String), ServerAddressStatus> results, {
    required bool networkChanged,
  }) {
    final current = _activeAddress;
    if (current != null) {
      final result = results[current.routeIdentity];
      if (current.isLocked &&
          (!autoFallback ||
              result != ServerAddressStatus.failed ||
              current.status != ServerAddressStatus.failed)) {
        return;
      }
      if (current.status == ServerAddressStatus.ok &&
          (!networkChanged || result == ServerAddressStatus.ok)) {
        return;
      }
    }
    final next = _addresses
        .where(
          (a) =>
              a.status == ServerAddressStatus.ok &&
              results[a.routeIdentity] == ServerAddressStatus.ok,
        )
        .firstOrNull;
    if (next == null) return;
    if (isManualMode) {
      _activateFallback(next);
    } else {
      _setActiveAddress(next);
    }
  }

  // Compare with the last published sample so gradual drift still becomes visible.
  static bool _shouldReport(ServerAddress? previous, ServerAddress? next) {
    if (previous == null || next == null) return previous != next;
    if (previous.copyWith(lastLatencyMs: next.lastLatencyMs) != next) {
      return true;
    }
    final before = previous.lastLatencyMs;
    final after = next.lastLatencyMs;
    if (before == null || after == null) return before != after;
    return (after - before).abs() >= 25;
  }

  void _reportAddress(ServerAddress address) {
    final key = address.routeIdentity;
    if (!_shouldReport(_reportedAddresses[key], address)) return;
    _reportedAddresses[key] = address;
    onAddressUpdated?.call(address);
  }

  void _setActiveAddress(ServerAddress? newActive) {
    final oldActive = _activeAddress;
    _activeAddress = newActive;

    if (!_shouldReport(_publishedActive, newActive)) return;
    _publishedActive = newActive;

    onActiveAddressChanged?.call(_activeAddress);
    if (newActive?.id != oldActive?.id) {
      final oldLabel = oldActive?.label ?? 'none';
      final newLabel = newActive?.label ?? 'none';
      Logger.infoWithTag(
        _tag,
        'active address changed: $oldLabel -> $newLabel',
      );
    }
  }

  /// Probe one configured route for the health checker on this interface.
  Future<ServerAddress?> refreshAddress(
    ServerAddress address, {
    bool Function(ServerAddress)? shouldApply,
  }) async {
    final generation = _addressGeneration;
    final probed = await probeAddress(address);
    if (generation != _addressGeneration ||
        shouldApply?.call(probed) == false) {
      return null;
    }
    _applyProbeResult(probed);
    return probed;
  }

  void recordRequestSuccess() {
    final current = _activeAddress;
    if (current != null &&
        current.status != ServerAddressStatus.ok &&
        _verifiedRoutes.contains(current.routeIdentity)) {
      _applyProbeResult(current.copyWith(status: ServerAddressStatus.ok));
    }
  }

  /// 标记某地址探测失败
  void markFailed(ServerAddress addr) {
    final index = _addresses.indexWhere(
      (a) => a.routeIdentity == addr.routeIdentity,
    );
    if (index != -1 && _addresses[index].status != ServerAddressStatus.failed) {
      Logger.warnWithTag(_tag, 'markFailed: ${addr.label}');
      _addresses[index] = _addresses[index].copyWith(
        status: ServerAddressStatus.failed,
      );
      _reportAddress(_addresses[index]);
      if (_activeAddress?.routeIdentity == addr.routeIdentity) {
        _setActiveAddress(_addresses[index]);
      }
    }
  }

  /// 获取下一个可用地址（按优先级）
  ServerAddress? getNextAvailable() {
    return _getNextAvailable();
  }

  ServerAddress? _getNextAvailable() {
    // Find first OK address
    final okAddress = _addresses
        .where(
          (a) =>
              a.status == ServerAddressStatus.ok &&
              !a.isLocked &&
              a.id != _activeAddress?.id,
        )
        .firstOrNull;
    if (okAddress != null) return okAddress;

    // No OK address found — try next in list after current active
    if (_activeAddress != null) {
      final currentIndex = _addresses.indexWhere(
        (a) => a.id == _activeAddress!.id,
      );
      if (currentIndex != -1 && _addresses.length > 1) {
        return _addresses[(currentIndex + 1) % _addresses.length];
      }
    } else if (_addresses.isNotEmpty) {
      return _addresses.first;
    }
    return null;
  }

  /// 切换到自动模式（解锁所有地址，自动选择最优）
  Future<void> setAutoMode() async {
    Logger.infoWithTag(_tag, 'switching to auto mode');
    for (int i = 0; i < _addresses.length; i++) {
      if (_addresses[i].isLocked) {
        _addresses[i] = _addresses[i].copyWith(isLocked: false);
        if (_activeAddress?.id == _addresses[i].id) {
          _setActiveAddress(_addresses[i]);
        }
        _reportAddress(_addresses[i]);
      }
    }
    await probeAll();
  }

  /// 切换到手动模式（锁定指定地址）
  Future<void> setManualMode(ServerAddress addr) async {
    Logger.infoWithTag(_tag, 'switching to manual mode: ${addr.label}');
    // Probe it first to update latency
    final generation = _addressGeneration;
    final probed = await probeAddress(addr);
    if (generation != _addressGeneration ||
        !_addresses.any((a) => a.routeIdentity == addr.routeIdentity)) {
      return;
    }
    _recordProbeResult(probed);

    // Update in list and lock it
    for (int i = 0; i < _addresses.length; i++) {
      var a = _addresses[i];
      if (a.id == addr.id) {
        // Update with probed data AND lock it
        _addresses[i] = probed.copyWith(isLocked: true);
        _reportAddress(_addresses[i]);
        _setActiveAddress(_addresses[i]);
        Logger.infoWithTag(
          _tag,
          'manual active address set: ${_activeAddress?.label ?? addr.label}',
        );
      } else if (a.isLocked) {
        // Unlock others
        _addresses[i] = a.copyWith(isLocked: false);
        _reportAddress(_addresses[i]);
      }
    }
  }

  /// 切换到指定地址 (Deprecated: use setManualMode)
  Future<bool> switchTo(
    ServerAddress addr, {
    bool manual = true,
    bool Function()? stillCurrent,
  }) async {
    Logger.infoWithTag(
      _tag,
      'switchTo requested: ${addr.label}, manual=$manual',
    );
    if (manual) {
      await setManualMode(addr);
      final ok = _activeAddress?.status == ServerAddressStatus.ok;
      Logger.infoWithTag(_tag, 'switchTo(manual) result=$ok');
      return ok;
    }

    final generation = _addressGeneration;
    final previous = _activeAddress;
    final probed = await probeAddress(addr);
    if (generation != _addressGeneration ||
        stillCurrent?.call() == false ||
        previous?.routeIdentity != _activeAddress?.routeIdentity ||
        previous?.isLocked != _activeAddress?.isLocked ||
        (isManualMode && !autoFallback) ||
        !_addresses.any((a) => a.routeIdentity == addr.routeIdentity)) {
      return false;
    }
    if (probed.status != ServerAddressStatus.ok) {
      _applyProbeResult(probed);
      return false;
    }
    _activateFallback(probed);
    return true;
  }

  void _activateFallback(ServerAddress probed) {
    _recordProbeResult(probed);
    ServerAddress? next;
    for (int i = 0; i < _addresses.length; i++) {
      final current = _addresses[i];
      if (current.routeIdentity == probed.routeIdentity) {
        _addresses[i] = current.copyWith(
          status: probed.status,
          lastLatencyMs: probed.lastLatencyMs,
          isLocked: false,
        );
        _reportAddress(_addresses[i]);
        next = _addresses[i];
      } else if (current.isLocked) {
        _addresses[i] = current.copyWith(isLocked: false);
        _reportAddress(_addresses[i]);
      }
    }
    if (next != null) _setActiveAddress(next);
  }

  /// 用户手动锁定某地址（不参与自动切换）
  void lockAddress(ServerAddress addr) {
    setManualMode(addr);
  }
}
