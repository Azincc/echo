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

/// Content preferences that cannot be expressed as numeric tokens.
///
/// Corner style, density, and palette are already encoded in the resolved
/// `EchoRadii`, `EchoSpacing`, `EchoInteraction`, and `EchoColors` extensions.
/// This extension carries the remaining choices that widgets branch on.
@immutable
class EchoAppearance extends ThemeExtension<EchoAppearance> {
  const EchoAppearance({required this.songRowStyle});

  /// Echo's shipped default. Every existing surface renders identically with
  /// this value, so migration never changes the default appearance.
  static const EchoAppearance standard = EchoAppearance(
    songRowStyle: EchoSongRowStyle.standard,
  );

  final EchoSongRowStyle songRowStyle;

  @override
  EchoAppearance copyWith({EchoSongRowStyle? songRowStyle}) {
    return EchoAppearance(songRowStyle: songRowStyle ?? this.songRowStyle);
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
    return other is EchoAppearance && other.songRowStyle == songRowStyle;
  }

  @override
  int get hashCode => songRowStyle.hashCode;
}
