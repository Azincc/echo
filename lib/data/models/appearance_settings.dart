import '../../core/design/tokens/echo_appearance.dart';

/// 外观个性化设置（持久化到 SharedPreferences）
///
/// 只描述用户的选择，不包含解析后的 token。token 由 `AppTheme` 依据这些
/// 枚举生成。新字段缺失时沿用默认值，保留已经保存的选项。
class AppearanceSettings {
  const AppearanceSettings({
    this.cornerStyle = EchoCornerStyle.standard,
    this.density = EchoDensity.standard,
    this.palette = EchoPaletteId.neutral,
    this.textScale = 1.0,
    this.songRowStyle = EchoSongRowStyle.standard,
    this.glassMode = EchoGlassMode.adaptive,
    this.hapticLevel = EchoHapticLevel.standard,
  });

  /// 应用内文字缩放下限与上限（独立于系统字体缩放）。
  static const double minTextScale = 0.85;
  static const double maxTextScale = 1.3;

  static double normalizeTextScale(double? value) =>
      value != null && value.isFinite
      ? value.clamp(minTextScale, maxTextScale)
      : 1.0;

  final EchoCornerStyle cornerStyle;
  final EchoDensity density;
  final EchoPaletteId palette;
  final double textScale;
  final EchoSongRowStyle songRowStyle;
  final EchoGlassMode glassMode;
  final EchoHapticLevel hapticLevel;

  /// 是否全部保持出厂默认。
  bool get isDefault =>
      cornerStyle == EchoCornerStyle.standard &&
      density == EchoDensity.standard &&
      palette == EchoPaletteId.neutral &&
      textScale == 1.0 &&
      songRowStyle == EchoSongRowStyle.standard &&
      glassMode == EchoGlassMode.adaptive &&
      hapticLevel == EchoHapticLevel.standard;

  /// 需要挂到主题上的内容偏好。
  EchoAppearance get appearance => EchoAppearance(
    songRowStyle: songRowStyle,
    glassMode: palette == EchoPaletteId.contrast
        ? EchoGlassMode.solid
        : glassMode,
    hapticLevel: hapticLevel,
  );

  AppearanceSettings copyWith({
    EchoCornerStyle? cornerStyle,
    EchoDensity? density,
    EchoPaletteId? palette,
    double? textScale,
    EchoSongRowStyle? songRowStyle,
    EchoGlassMode? glassMode,
    EchoHapticLevel? hapticLevel,
  }) {
    return AppearanceSettings(
      cornerStyle: cornerStyle ?? this.cornerStyle,
      density: density ?? this.density,
      palette: palette ?? this.palette,
      textScale: textScale ?? this.textScale,
      songRowStyle: songRowStyle ?? this.songRowStyle,
      glassMode: glassMode ?? this.glassMode,
      hapticLevel: hapticLevel ?? this.hapticLevel,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'cornerStyle': cornerStyle.name,
      'density': density.name,
      'palette': palette.name,
      'textScale': textScale,
      'songRowStyle': songRowStyle.name,
      'glassMode': glassMode.name,
      'hapticLevel': hapticLevel.name,
    };
  }

  /// 读取持久化数据；任何无法识别的值都回退到默认值。
  factory AppearanceSettings.fromJson(Map<String, dynamic> json) {
    final rawScale = json['textScale'];
    final parsedScale = rawScale is num
        ? rawScale.toDouble()
        : double.tryParse('${rawScale ?? ''}');
    return AppearanceSettings(
      cornerStyle: _enumByName(
        EchoCornerStyle.values,
        json['cornerStyle'],
        EchoCornerStyle.standard,
      ),
      density: _enumByName(
        EchoDensity.values,
        json['density'],
        EchoDensity.standard,
      ),
      palette: _enumByName(
        EchoPaletteId.values,
        json['palette'],
        EchoPaletteId.neutral,
      ),
      textScale: normalizeTextScale(parsedScale),
      glassMode: _enumByName(
        EchoGlassMode.values,
        json['glassMode'],
        EchoGlassMode.adaptive,
      ),
      hapticLevel: _enumByName(
        EchoHapticLevel.values,
        json['hapticLevel'],
        EchoHapticLevel.standard,
      ),
      songRowStyle: _enumByName(
        EchoSongRowStyle.values,
        json['songRowStyle'],
        EchoSongRowStyle.standard,
      ),
    );
  }

  static T _enumByName<T>(List<T> values, Object? raw, T fallback) {
    if (raw is! String) return fallback;
    for (final value in values) {
      if (value is Enum && value.name == raw) return value;
    }
    return fallback;
  }

  @override
  bool operator ==(Object other) {
    return other is AppearanceSettings &&
        other.cornerStyle == cornerStyle &&
        other.density == density &&
        other.palette == palette &&
        other.textScale == textScale &&
        other.songRowStyle == songRowStyle &&
        other.glassMode == glassMode &&
        other.hapticLevel == hapticLevel;
  }

  @override
  int get hashCode => Object.hash(
    cornerStyle,
    density,
    palette,
    textScale,
    songRowStyle,
    glassMode,
    hapticLevel,
  );
}
