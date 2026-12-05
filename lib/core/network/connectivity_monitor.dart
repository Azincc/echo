import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/utils/logger.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:flutter/foundation.dart' show setEquals;

/// 网络类型枚举
enum NetworkType { wifi, mobile, none }

class ConnectivityMonitor {
  static const _tag = 'CONNECTIVITY';
  final AddressPool _addressPool;
  final Connectivity _connectivity;
  Timer? _offlineTimer;
  Set<ConnectivityResult>? _interfaces;
  Timer? _recoveryCooldown;
  bool _pendingRecovery = false;

  /// 当前网络类型的 StreamController
  final _networkTypeController = StreamController<NetworkType>.broadcast();

  /// 当前网络类型
  NetworkType? _currentNetworkType;

  ConnectivityMonitor(this._addressPool, {Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  StreamSubscription<List<ConnectivityResult>>? _subscription;

  /// 当前网络类型 Stream
  Stream<NetworkType> get networkTypeStream => _networkTypeController.stream;

  /// 当前网络类型
  NetworkType get currentNetworkType => _currentNetworkType ?? NetworkType.none;

  /// Null until the platform reports its first connectivity observation.
  NetworkType? get observedNetworkType => _currentNetworkType;

  void start() {
    if (_subscription != null || _networkTypeController.isClosed) return;
    Logger.infoWithTag(_tag, 'connectivity monitor started');
    var receivedEvent = false;
    _subscription = _connectivity.onConnectivityChanged.listen(
      (results) {
        receivedEvent = true;
        _observe(results);
      },
      onError: (e) {
        Logger.warnWithTag(_tag, 'connectivity stream error', e);
      },
    );
    _connectivity
        .checkConnectivity()
        .then((results) {
          if (!receivedEvent && !_networkTypeController.isClosed) {
            _observe(results);
          }
        })
        .catchError((e) {
          Logger.warnWithTag(_tag, 'initial connectivity check failed', e);
        });
  }

  void _observe(List<ConnectivityResult> results) {
    final interfaces = results.toSet();
    if (setEquals(_interfaces, interfaces)) return;
    _interfaces = interfaces;
    final newType = _resolveNetworkType(results);
    if (newType == NetworkType.none) {
      if (_currentNetworkType == NetworkType.none) return;
      // Roaming and VPN handovers can briefly report no interface.
      _offlineTimer ??= Timer(const Duration(milliseconds: 1500), () {
        _offlineTimer = null;
        _publish(NetworkType.none);
        _clearRecovery();
      });
      return;
    }
    final wasDisconnected = _offlineTimer != null;
    _offlineTimer?.cancel();
    _offlineTimer = null;
    final previous = _currentNetworkType;
    if (newType != previous) {
      _publish(newType);
      _clearRecovery();
      if (previous != null || wasDisconnected) {
        // Startup probes may already have failed on the transient offline interface.
        _recoverIfNeeded(bearerChanged: true);
      } else if (!_addressPool.isProbingAll) {
        _recoverIfNeeded();
      }
    } else {
      // A VPN attachment or a handover between Wi-Fi networks can restore
      // server access without changing the bearer used for audio quality.
      _recoverIfNeeded();
    }
  }

  void _publish(NetworkType type) {
    _currentNetworkType = type;
    _networkTypeController.add(type);
    Logger.infoWithTag(_tag, 'network type changed: $type');
  }

  void _recoverIfNeeded({bool bearerChanged = false}) {
    if (_addressPool.addresses.isEmpty ||
        (!bearerChanged &&
            _addressPool.activeAddress?.status == ServerAddressStatus.ok)) {
      return;
    }
    if (_recoveryCooldown != null) {
      _pendingRecovery = true;
      return;
    }
    // Probe on the first hint and coalesce later hints across a probe timeout.
    _recoveryCooldown = Timer(const Duration(seconds: 5), () {
      _recoveryCooldown = null;
      if (!_pendingRecovery) return;
      _pendingRecovery = false;
      if (_offlineTimer == null) _recoverIfNeeded();
    });
    unawaited(_addressPool.probeAll(networkChanged: true));
  }

  void _clearRecovery() {
    _recoveryCooldown?.cancel();
    _recoveryCooldown = null;
    _pendingRecovery = false;
  }

  NetworkType _resolveNetworkType(List<ConnectivityResult> results) {
    if (results.contains(ConnectivityResult.wifi)) {
      return NetworkType.wifi;
    } else if (results.contains(ConnectivityResult.mobile)) {
      return NetworkType.mobile;
    } else if (results.contains(ConnectivityResult.ethernet)) {
      return NetworkType.wifi; // 有线视为 Wi-Fi（不限流量）
    } else if (results.contains(ConnectivityResult.vpn)) {
      // Some platforms temporarily omit the underlying interface.
      return _currentNetworkType == NetworkType.wifi
          ? NetworkType.wifi
          : NetworkType.mobile;
    } else if (results.every((r) => r == ConnectivityResult.none)) {
      return NetworkType.none;
    }
    // 其他情况（bluetooth 等）视为 mobile
    return NetworkType.mobile;
  }

  void stop() {
    _subscription?.cancel();
    _offlineTimer?.cancel();
    _clearRecovery();
    Logger.infoWithTag(_tag, 'connectivity monitor stopped');
    _networkTypeController.close();
  }
}
