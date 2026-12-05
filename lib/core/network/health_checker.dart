import 'dart:async';

import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/utils/logger.dart';
import 'package:echoes/data/models/server_address.dart';

class HealthChecker {
  static const _idleInterval = Duration(minutes: 1);

  final AddressPool _addressPool;
  final DateTime Function() _now;
  Timer? _timer;
  DateTime? _lastContact;
  bool _running = false;
  int _revision = 0;
  (String, String, String)? _failedRoute;
  int _failures = 0;

  HealthChecker(this._addressPool, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  void start() {
    if (_running) return;
    _running = true;
    // AddressPool already checks routes during startup.
    _lastContact ??= _now();
    _schedule(_idleInterval - _now().difference(_lastContact!));
  }

  void stop() {
    _running = false;
    _revision++;
    _timer?.cancel();
    _timer = null;
    _failures = 0;
  }

  void recordRequestSuccess() {
    _lastContact = _now();
    _failures = 0;
    _revision++;
    _addressPool.recordRequestSuccess();
    if (_running) _schedule(_idleInterval);
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(_run()));
  }

  Future<void> _run() async {
    final revision = _revision;
    try {
      if (!_addressPool.isProbingAll) await _check(revision);
    } catch (error) {
      Logger.warnWithTag('HEALTH', 'health check failed', error);
    } finally {
      if (_running && revision == _revision) _schedule(_idleInterval);
    }
  }

  Future<void> _check(int revision) async {
    final active = _addressPool.activeAddress;
    bool stillCurrent() =>
        _revision == revision &&
        _addressPool.activeAddress?.routeIdentity == active?.routeIdentity;

    final addresses = _addressPool.addresses;
    if (active == null || active.status == ServerAddressStatus.failed) {
      final locked = _addressPool.isManualMode && !_addressPool.autoFallback;
      await _tryCandidates(locked ? [active!] : addresses, stillCurrent);
      return;
    }

    final current = await _addressPool.refreshAddress(
      active,
      shouldApply: (result) {
        if (!stillCurrent()) return false;
        if (result.status == ServerAddressStatus.ok) {
          _lastContact = _now();
          _failures = 0;
          return true;
        }
        if (_failedRoute != active.routeIdentity) {
          _failedRoute = active.routeIdentity;
          _failures = 0;
        }
        _failures++;
        return _failures >= 2;
      },
    );
    if (current == null || !stillCurrent()) return;
    if (current.status != ServerAddressStatus.ok) {
      if (_addressPool.isManualMode && !_addressPool.autoFallback) return;
      final alternatives = addresses.where((a) => a.id != active.id);
      await _tryCandidates(
        [
          ...alternatives.where((a) => a.status == ServerAddressStatus.ok),
          ...alternatives.where((a) => a.status != ServerAddressStatus.ok),
        ],
        stillCurrent,
        // Loss of service warrants one immediate try even for a route
        // cooling down from a previous, optional priority upgrade.
        retryNow: true,
      );
      return;
    }
    if (_addressPool.isManualMode) return;

    await _tryCandidates(
      addresses.where((a) => a.priority < active.priority),
      stillCurrent,
    );
  }

  Future<void> _tryCandidates(
    Iterable<ServerAddress> candidates,
    bool Function() stillCurrent, {
    bool retryNow = false,
  }) async {
    for (final candidate in candidates) {
      if (!stillCurrent()) return;
      if (!retryNow && !_addressPool.isProbeDue(candidate)) continue;
      // Rechecking the current route preserves a manual lock on recovery.
      final bool reachable;
      if (candidate.routeIdentity ==
          _addressPool.activeAddress?.routeIdentity) {
        final result = await _addressPool.refreshAddress(
          candidate,
          shouldApply: (_) => stillCurrent(),
        );
        reachable = result?.status == ServerAddressStatus.ok;
      } else {
        reachable = await _addressPool.switchTo(
          candidate,
          manual: false,
          stillCurrent: stillCurrent,
        );
      }
      if (reachable) {
        _lastContact = _now();
        _failures = 0;
        return;
      }
    }
  }
}
