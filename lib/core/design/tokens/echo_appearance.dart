import 'package:flutter/material.dart';

/// User-selectable information density for spacing and row metrics.
enum EchoDensity { compact, standard, comfortable }

/// How much information one song row carries.
enum EchoSongRowStyle { minimal, standard, detailed }

/// A preference for interaction events, independent of reduced motion.
enum EchoHapticLevel { off, soft, standard, strong }

/// User-selected rendering tier for Liquid Glass surfaces.
enum EchoGlassQuality { auto, minimal, standard, premium }

/// Preferences that widgets read directly from the active theme.
@immutable
class EchoAppearance extends ThemeExtension<EchoAppearance> {
  const EchoAppearance({
    required this.songRowStyle,
    this.glassQuality = EchoGlassQuality.auto,
    this.hapticLevel = EchoHapticLevel.standard,
  });

  /// Defaults for new installs and preferences saved before glass and haptics.
  static const EchoAppearance standard = EchoAppearance(
    songRowStyle: EchoSongRowStyle.standard,
  );

  final EchoSongRowStyle songRowStyle;
  final EchoGlassQuality glassQuality;
  final EchoHapticLevel hapticLevel;

  @override
  EchoAppearance copyWith({
    EchoSongRowStyle? songRowStyle,
    EchoGlassQuality? glassQuality,
    EchoHapticLevel? hapticLevel,
  }) {
    return EchoAppearance(
      songRowStyle: songRowStyle ?? this.songRowStyle,
      glassQuality: glassQuality ?? this.glassQuality,
      hapticLevel: hapticLevel ?? this.hapticLevel,
    );
  }

  @override
  EchoAppearance lerp(covariant EchoAppearance? other, double t) {
    if (other == null) {
      return this;
    }
    // Discrete choices switch at the midpoint instead of cross-fading.
    return t < 0.5 ? this : other;
  }

  @override
  bool operator ==(Object other) {
    return other is EchoAppearance &&
        other.songRowStyle == songRowStyle &&
        other.glassQuality == glassQuality &&
        other.hapticLevel == hapticLevel;
  }

  @override
  int get hashCode => Object.hash(songRowStyle, glassQuality, hapticLevel);
}
