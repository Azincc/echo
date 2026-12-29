import 'package:flutter/material.dart';

/// User-selectable information density for spacing and row metrics.
enum EchoDensity { compact, standard, comfortable }

/// How much information one song row carries.
enum EchoSongRowStyle { minimal, standard, detailed }

/// A preference for interaction events, independent of reduced motion.
enum EchoHapticLevel { off, soft, standard, strong }

/// User-selected rendering tier for Liquid Glass surfaces.
enum EchoGlassQuality { auto, minimal, standard, premium }

/// User-selectable color theme tailored for Liquid Glass optics.
///
/// Ordered with [celadon] first as the shipped default (`2 -> 1 -> 3 -> 4`).
enum EchoColorTheme {
  /// 雾霭青玉（默认）— 温润海玻璃青玉透镜与清透水青微光。
  celadon('雾霭青玉', '温润海玻璃青玉透镜与清透水青微光，延续青绿记忆而不压迫玻璃。'),

  /// 冰晶曜石 — 纯粹无色差冰晶磨砂玻璃与冰川银蓝微光。
  crystal('冰晶曜石', '纯粹无色差冰晶与曜石半透玻璃，将色彩完全留给专辑封面。'),

  /// 冰川钴蓝 — 冷光学深海钴蓝半透玻璃与冰钴蓝微光。
  cobalt('冰川钴蓝', '契合玻璃天然冷折射率的深海钴蓝透镜与清透冰蓝信号。'),

  /// 钛金暖石英 — 暗房试听室暖钛磨砂玻璃与香槟石英微光。
  quartz('钛金暖石英', '石墨暖灰磨砂玻璃配低饱和香槟石英微光，夜间久听柔和沉静。');

  const EchoColorTheme(this.label, this.description);

  final String label;
  final String description;
}

/// Preferences that widgets read directly from the active theme.
@immutable
class EchoAppearance extends ThemeExtension<EchoAppearance> {
  const EchoAppearance({
    required this.songRowStyle,
    this.colorTheme = EchoColorTheme.celadon,
    this.glassQuality = EchoGlassQuality.auto,
    this.hapticLevel = EchoHapticLevel.standard,
  });

  /// Defaults for new installs and preferences saved before glass and haptics.
  static const EchoAppearance standard = EchoAppearance(
    songRowStyle: EchoSongRowStyle.standard,
  );

  final EchoSongRowStyle songRowStyle;
  final EchoColorTheme colorTheme;
  final EchoGlassQuality glassQuality;
  final EchoHapticLevel hapticLevel;

  @override
  EchoAppearance copyWith({
    EchoSongRowStyle? songRowStyle,
    EchoColorTheme? colorTheme,
    EchoGlassQuality? glassQuality,
    EchoHapticLevel? hapticLevel,
  }) {
    return EchoAppearance(
      songRowStyle: songRowStyle ?? this.songRowStyle,
      colorTheme: colorTheme ?? this.colorTheme,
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
        other.colorTheme == colorTheme &&
        other.glassQuality == glassQuality &&
        other.hapticLevel == hapticLevel;
  }

  @override
  int get hashCode =>
      Object.hash(songRowStyle, colorTheme, glassQuality, hapticLevel);
}
