import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design/components/echo_message.dart';
import 'logger.dart';

final rootScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

class ToastNotifier {
  static const _tag = 'TOAST';
  static String? _pendingMessage;
  static EchoMessageKind _pendingKind = EchoMessageKind.info;
  static ValueListenable<bool>? _pendingDismissSignal;

  static void show(
    String message, {
    EchoMessageKind kind = EchoMessageKind.info,
    ValueListenable<bool>? dismissSignal,
  }) {
    final messenger = rootScaffoldMessengerKey.currentState;
    if (messenger == null) {
      _pendingMessage = message;
      _pendingKind = kind;
      _pendingDismissSignal = dismissSignal;
      return;
    }
    showEchoMessage(
      messenger.context,
      message,
      kind: kind,
      messenger: messenger,
      dismissSignal: dismissSignal,
    );
  }

  static void flush() {
    final message = _pendingMessage;
    if (message == null) return;
    final messenger = rootScaffoldMessengerKey.currentState;
    if (messenger == null) {
      Logger.warnWithTag(_tag, 'Echo message host is not ready');
      return;
    }
    final kind = _pendingKind;
    final dismissSignal = _pendingDismissSignal;
    _pendingMessage = null;
    _pendingKind = EchoMessageKind.info;
    _pendingDismissSignal = null;
    if (dismissSignal?.value == true) return;
    showEchoMessage(
      messenger.context,
      message,
      kind: kind,
      messenger: messenger,
      dismissSignal: dismissSignal,
    );
  }
}
