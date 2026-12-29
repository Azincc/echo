import 'package:flutter/material.dart' show ThemeMode;

import '../../core/design/tokens/echo_appearance.dart';

/// 外观和交互设置。旧版配色与玻璃档位只在读取时转换。
class AppearanceSettings {
  const AppearanceSettings({
    this.mode = ThemeMode.system,
    this.colorTheme = EchoColorTheme.celadon,
    this.oled = false,
    this.glassQuality = EchoGlassQuality.auto,
    this.hapticLevel = EchoHapticLevel.standard,
    this.density = EchoDensity.standard,
    this.textScale = 1.0,
    this.songRowStyle = EchoSongRowStyle.standard,
  });

  /// 应用内文字缩放下限与上限（独立于系统字体缩放）。
  static const double minTextScale = 0.85;
  static const double maxTextScale = 1.3;

  static double normalizeTextScale(double? value) =>
      value != null && value.isFinite
      ? value.clamp(minTextScale, maxTextScale)
      : 1.0;

  final ThemeMode mode;
  final EchoColorTheme colorTheme;
  final bool oled;
  final EchoGlassQuality glassQuality;
  final EchoHapticLevel hapticLevel;
  final EchoDensity density;
  final double textScale;
  final EchoSongRowStyle songRowStyle;

  EchoAppearance get appearance => EchoAppearance(
    songRowStyle: songRowStyle,
    colorTheme: colorTheme,
    glassQuality: glassQuality,
    hapticLevel: hapticLevel,
  );

  AppearanceSettings copyWith({
    ThemeMode? mode,
    EchoColorTheme? colorTheme,
    bool? oled,
    EchoGlassQuality? glassQuality,
    EchoHapticLevel? hapticLevel,
    EchoDensity? density,
    double? textScale,
    EchoSongRowStyle? songRowStyle,
  }) {
    return AppearanceSettings(
      mode: mode ?? this.mode,
      colorTheme: colorTheme ?? this.colorTheme,
      oled: oled ?? this.oled,
      glassQuality: glassQuality ?? this.glassQuality,
      hapticLevel: hapticLevel ?? this.hapticLevel,
      density: density ?? this.density,
      textScale: textScale ?? this.textScale,
      songRowStyle: songRowStyle ?? this.songRowStyle,
    );
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'colorTheme': colorTheme.name,
    'oled': oled,
    'glassQuality': glassQuality.name,
    'hapticLevel': hapticLevel.name,
    'density': density.name,
    'textScale': textScale,
    'songRowStyle': songRowStyle.name,
  };

  factory AppearanceSettings.fromJson(Map<String, dynamic> json) {
    T choice<T extends Enum>(String key, List<T> values, T fallback) => values
        .firstWhere((value) => value.name == json[key], orElse: () => fallback);

    final oled = json['oled'];
    final legacyGlassEnabled = json['glassEnabled'];
    final legacyGlassMode = json['glassMode'];
    final legacyPalette = json['palette'];
    final savedQuality = json['glassQuality'];
    final legacyMinimal =
        legacyGlassEnabled == false ||
        legacyPalette == 'contrast' ||
        legacyGlassMode == 'solid' ||
        legacyGlassMode == 'light';
    return AppearanceSettings(
      mode: choice('mode', ThemeMode.values, ThemeMode.system),
      colorTheme: choice(
        'colorTheme',
        EchoColorTheme.values,
        EchoColorTheme.celadon,
      ),
      oled: oled is bool ? oled : legacyPalette == 'amoled',
      glassQuality: savedQuality is String
          ? choice(
              'glassQuality',
              EchoGlassQuality.values,
              EchoGlassQuality.auto,
            )
          : legacyMinimal
          ? EchoGlassQuality.minimal
          : EchoGlassQuality.auto,
      hapticLevel: choice(
        'hapticLevel',
        EchoHapticLevel.values,
        EchoHapticLevel.standard,
      ),
      density: choice('density', EchoDensity.values, EchoDensity.standard),
      textScale: normalizeTextScale(
        double.tryParse(json['textScale'].toString()),
      ),
      songRowStyle: choice(
        'songRowStyle',
        EchoSongRowStyle.values,
        EchoSongRowStyle.standard,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppearanceSettings &&
      other.mode == mode &&
      other.colorTheme == colorTheme &&
      other.oled == oled &&
      other.glassQuality == glassQuality &&
      other.hapticLevel == hapticLevel &&
      other.density == density &&
      other.textScale == textScale &&
      other.songRowStyle == songRowStyle;

  @override
  int get hashCode => Object.hash(
    mode,
    colorTheme,
    oled,
    glassQuality,
    hapticLevel,
    density,
    textScale,
    songRowStyle,
  );
}
