import 'package:flutter/material.dart';

/// User-selectable corner language for Echo's surfaces and controls.
///
/// The numeric radii live in `EchoRadii`; this enum only names the families a
/// person can choose between.
enum EchoCornerStyle { sharp, standard, soft, pill }

/// User-selectable information density for spacing and row metrics.
enum EchoDensity { compact, standard, comfortable }

/// Neutral palette family used by the application chrome.
///
/// Accent colour stays independent: a palette only replaces canvas, surface,
/// raised, ink, muted, and divider.
enum EchoPaletteId { neutral, warm, cool, contrast, amoled }

/// How much information one song row carries.
enum EchoSongRowStyle { minimal, standard, detailed }

/// Automatic uses the device's rendering budget. Solid never samples content.
enum EchoGlassMode { adaptive, light, solid }

/// A preference for interaction events, independent of reduced motion.
enum EchoHapticLevel { off, soft, standard, strong }

/// Content preferences that cannot be expressed as numeric tokens.
///
/// Corner style, density, and palette are already encoded in the resolved
/// `EchoRadii`, `EchoSpacing`, `EchoInteraction`, and `EchoColors` extensions.
/// This extension carries the remaining choices that widgets branch on.
@immutable
class EchoAppearance extends ThemeExtension<EchoAppearance> {
  const EchoAppearance({
    required this.songRowStyle,
    this.glassMode = EchoGlassMode.adaptive,
    this.hapticLevel = EchoHapticLevel.standard,
  });

  /// Defaults for new installs and preferences saved before glass and haptics.
  static const EchoAppearance standard = EchoAppearance(
    songRowStyle: EchoSongRowStyle.standard,
  );

  final EchoSongRowStyle songRowStyle;
  final EchoGlassMode glassMode;
  final EchoHapticLevel hapticLevel;

  @override
  EchoAppearance copyWith({
    EchoSongRowStyle? songRowStyle,
    EchoGlassMode? glassMode,
    EchoHapticLevel? hapticLevel,
  }) {
    return EchoAppearance(
      songRowStyle: songRowStyle ?? this.songRowStyle,
      glassMode: glassMode ?? this.glassMode,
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
        other.glassMode == glassMode &&
        other.hapticLevel == hapticLevel;
  }

  @override
  int get hashCode => Object.hash(songRowStyle, glassMode, hapticLevel);
}
