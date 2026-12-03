import 'dart:async';

import 'package:flutter/foundation.dart';

import '../design/components/echo_message.dart';
import 'toast_notifier.dart';

/// 网络异常提示（带节流，避免同一时刻重复弹出）
class NetworkErrorNotifier {
  static DateTime? _lastShownAt;
  static DateTime? _lastPassiveAt;
  static Timer? _pendingPassive;
  static bool _faultBannerVisible = false;
  static ValueNotifier<bool> _dismissPassive = ValueNotifier(false);
  static const _throttle = Duration(seconds: 2);

  /// The shell reports visibility after its network fault debounce and dismissal.
  static void setFaultBannerVisible(bool visible) {
    if (_faultBannerVisible == visible) return;
    _faultBannerVisible = visible;
    if (visible) {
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

  /// Background loads share the fault banner when it is visible.
  static void showPassive(String message) {
    if (_faultBannerVisible || _pendingPassive != null) return;
    // Let the shell's 1.2s debounce and its following frame settle first.
    _pendingPassive = Timer(const Duration(milliseconds: 1400), () {
      _pendingPassive = null;
      final now = DateTime.now();
      if (_faultBannerVisible ||
          _recent(_lastShownAt, now) ||
          _recent(_lastPassiveAt, now)) {
        return;
      }
      _lastPassiveAt = now;
      ToastNotifier.show(
        message,
        kind: EchoMessageKind.error,
        dismissSignal: _dismissPassive,
      );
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
