import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'echo_context.dart';
import 'tokens/echo_appearance.dart';

/// Only user gestures emit feedback. Player state notifications, automatic
/// advances and animation completion must never be wired to this class.
enum EchoHaptic { selection, control, detent, pickup }

/// Uses the platform's own feedback generators (UIKit on iOS and
/// performHapticFeedback on Android). No vibration permission or raw patterns.
abstract final class EchoHaptics {
  static void play(BuildContext context, EchoHaptic event) {
    if (!context.mounted) return;
    _emit(context.echoAppearance.hapticLevel, event);
  }

  /// Sample the newly selected level before the animated theme has caught up.
  static void preview(EchoHapticLevel level) => _emit(level, EchoHaptic.detent);

  static void _emit(EchoHapticLevel level, EchoHaptic event) {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.android)) {
      return;
    }
    final pulse = switch ((level, event)) {
      (EchoHapticLevel.off, _) ||
      (EchoHapticLevel.soft, EchoHaptic.selection) => null,
      (EchoHapticLevel.soft, EchoHaptic.pickup) => HapticFeedback.lightImpact,
      (EchoHapticLevel.soft, _) => HapticFeedback.selectionClick,
      (EchoHapticLevel.standard, EchoHaptic.pickup) =>
        HapticFeedback.mediumImpact,
      (EchoHapticLevel.standard, EchoHaptic.detent) =>
        HapticFeedback.lightImpact,
      (EchoHapticLevel.standard, _) => HapticFeedback.selectionClick,
      (EchoHapticLevel.strong, EchoHaptic.pickup) => HapticFeedback.heavyImpact,
      (EchoHapticLevel.strong, EchoHaptic.detent) =>
        HapticFeedback.mediumImpact,
      (EchoHapticLevel.strong, _) => HapticFeedback.lightImpact,
    };
    if (pulse != null) unawaited(_send(pulse));
  }

  static Future<void> _send(Future<void> Function() pulse) async {
    try {
      await pulse();
    } on MissingPluginException {
      // Some embedders expose the platform channel without supporting haptics.
    } on PlatformException {
      // A missing actuator must never fail or delay a playback command.
    }
  }
}
