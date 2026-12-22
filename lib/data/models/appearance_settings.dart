import 'package:flutter/material.dart' show ThemeMode;

import '../../core/design/tokens/echo_appearance.dart';

/// 外观和交互设置。旧版配色与玻璃档位只在读取时转换。
class AppearanceSettings {
  const AppearanceSettings({
    this.mode = ThemeMode.system,
    this.oled = false,
    this.glassEnabled = true,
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
  final bool oled;
  final bool glassEnabled;
  final EchoHapticLevel hapticLevel;
  final EchoDensity density;
  final double textScale;
  final EchoSongRowStyle songRowStyle;

  EchoAppearance get appearance => EchoAppearance(
    songRowStyle: songRowStyle,
    glassEnabled: glassEnabled,
    hapticLevel: hapticLevel,
  );

  AppearanceSettings copyWith({
    ThemeMode? mode,
    bool? oled,
    bool? glassEnabled,
    EchoHapticLevel? hapticLevel,
    EchoDensity? density,
    double? textScale,
    EchoSongRowStyle? songRowStyle,
  }) {
    return AppearanceSettings(
      mode: mode ?? this.mode,
      oled: oled ?? this.oled,
      glassEnabled: glassEnabled ?? this.glassEnabled,
      hapticLevel: hapticLevel ?? this.hapticLevel,
      density: density ?? this.density,
      textScale: textScale ?? this.textScale,
      songRowStyle: songRowStyle ?? this.songRowStyle,
    );
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'oled': oled,
    'glassEnabled': glassEnabled,
    'hapticLevel': hapticLevel.name,
    'density': density.name,
    'textScale': textScale,
    'songRowStyle': songRowStyle.name,
  };

  factory AppearanceSettings.fromJson(Map<String, dynamic> json) {
    T choice<T extends Enum>(String key, List<T> values, T fallback) => values
        .firstWhere((value) => value.name == json[key], orElse: () => fallback);

    final oled = json['oled'];
    final glass = json['glassEnabled'];
    final legacyPalette = json['palette'];
    return AppearanceSettings(
      mode: choice('mode', ThemeMode.values, ThemeMode.system),
      oled: oled is bool ? oled : legacyPalette == 'amoled',
      // The old high-contrast palette always disabled transparency.
      glassEnabled: glass is bool
          ? glass
          : legacyPalette != 'contrast' && json['glassMode'] != 'solid',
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
      other.oled == oled &&
      other.glassEnabled == glassEnabled &&
      other.hapticLevel == hapticLevel &&
      other.density == density &&
      other.textScale == textScale &&
      other.songRowStyle == songRowStyle;

  @override
  int get hashCode => Object.hash(
    mode,
    oled,
    glassEnabled,
    hapticLevel,
    density,
    textScale,
    songRowStyle,
  );
}
