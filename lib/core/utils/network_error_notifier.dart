import 'dart:async';

import 'package:flutter/foundation.dart';

import '../design/components/echo_message.dart';
import 'toast_notifier.dart';

/// 网络异常提示（带节流，避免同一时刻重复弹出）
class NetworkErrorNotifier {
  static DateTime? _lastShownAt;
  static DateTime? _lastPassiveAt;
  static Timer? _pendingPassive;
  static bool _connectionFault = false;
  static ValueNotifier<bool> _dismissPassive = ValueNotifier(false);
  static const _throttle = Duration(seconds: 2);

  /// A known connection fault is handled by the shell across route changes.
  static void setConnectionFault(bool active) {
    if (_connectionFault == active) return;
    _connectionFault = active;
    if (active) {
      clearPassive();
    }
  }

  static void clearPassive() {
    _pendingPassive?.cancel();
    _pendingPassive = null;
    final signal = _dismissPassive;
    _dismissPassive = ValueNotifier(false);
    // Listeners can be notified while the scaffold is rebuilding.
    scheduleMicrotask(() => signal.value = true);
  }

  /// Give a playback failure brief feedback when no server fault explains it.
  static void showPassive(String message) {
    if (_connectionFault || _pendingPassive != null) return;
    // Allow the monitor's debounced offline observation to arrive first.
    _pendingPassive = Timer(const Duration(milliseconds: 1600), () {
      _pendingPassive = null;
      final now = DateTime.now();
      if (_connectionFault ||
          _recent(_lastShownAt, now) ||
          _recent(_lastPassiveAt, now)) {
        return;
      }
      _lastPassiveAt = now;
      ToastNotifier.show(message, dismissSignal: _dismissPassive);
    });
  }

  static void show([String message = '网络异常']) {
    _pendingPassive?.cancel();
    _pendingPassive = null;
    final now = DateTime.now();
    if (_recent(_lastShownAt, now)) return;
    _lastShownAt = now;
    ToastNotifier.show(message, kind: EchoMessageKind.error);
  }

  static bool _recent(DateTime? last, DateTime now) =>
      last != null && now.difference(last) < _throttle;
}
