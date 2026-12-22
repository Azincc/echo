import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design/tokens/echo_appearance.dart';
import '../core/theme/color_scheme.dart';
import '../data/models/appearance_settings.dart';
import '../data/sources/local_storage.dart';

class ThemeSettings {
  final ThemeMode mode;
  final Color seedColor;
  final AppearanceSettings appearance;

  const ThemeSettings({
    this.mode = ThemeMode.system,
    this.seedColor = AppColorScheme.defaultSeedColor,
    this.appearance = const AppearanceSettings(),
  });

  ThemeSettings copyWith({
    ThemeMode? mode,
    Color? seedColor,
    AppearanceSettings? appearance,
  }) {
    return ThemeSettings(
      mode: mode ?? this.mode,
      seedColor: seedColor ?? this.seedColor,
      appearance: appearance ?? this.appearance,
    );
  }
}

final themeSettingsProvider =
    StateNotifierProvider<ThemeSettingsNotifier, ThemeSettings>(
      (ref) => ThemeSettingsNotifier(),
    );

class ThemeSettingsNotifier extends StateNotifier<ThemeSettings> {
  ThemeSettingsNotifier() : super(const ThemeSettings()) {
    _ready = _load();
  }

  late final Future<void> _ready;

  Future<void> _load() async {
    final modeRaw = await LocalStorage.getThemeModeSetting();
    final seedColorValue = await LocalStorage.getThemeSeedColorValue();
    final appearance = await LocalStorage.getAppearanceSettings();

    if (!mounted) return;
    state = ThemeSettings(
      mode: _modeFromStorage(modeRaw),
      seedColor: Color(seedColorValue),
      appearance: appearance,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _ready;
    if (!mounted || state.mode == mode) return;
    state = state.copyWith(mode: mode);
    await LocalStorage.setThemeModeSetting(_modeToStorage(mode));
  }

  Future<void> setSeedColor(Color color) async {
    await _ready;
    if (!mounted || state.seedColor.toARGB32() == color.toARGB32()) return;
    state = state.copyWith(seedColor: color);
    await LocalStorage.setThemeSeedColorValue(color.toARGB32());
  }

  Future<void> resetSeedColor() async {
    await setSeedColor(AppColorScheme.defaultSeedColor);
  }

  // ---- 外观个性化 ----

  Future<void> setCornerStyle(EchoCornerStyle value) =>
      _saveAppearance((current) => current.copyWith(cornerStyle: value));

  Future<void> setDensity(EchoDensity value) =>
      _saveAppearance((current) => current.copyWith(density: value));

  Future<void> setPalette(EchoPaletteId value) =>
      _saveAppearance((current) => current.copyWith(palette: value));

  Future<void> setTextScale(double value) => _saveAppearance(
    (current) => current.copyWith(
      textScale: AppearanceSettings.normalizeTextScale(value),
    ),
  );

  Future<void> setSongRowStyle(EchoSongRowStyle value) =>
      _saveAppearance((current) => current.copyWith(songRowStyle: value));

  Future<void> setGlassMode(EchoGlassMode value) =>
      _saveAppearance((current) => current.copyWith(glassMode: value));

  Future<void> setHapticLevel(EchoHapticLevel value) =>
      _saveAppearance((current) => current.copyWith(hapticLevel: value));

  /// 恢复外观与交互偏好。
  /// 外观模式与强调色保持用户当前选择。
  Future<void> resetAppearance() =>
      _saveAppearance((_) => const AppearanceSettings());

  Future<void> _saveAppearance(
    AppearanceSettings Function(AppearanceSettings) update,
  ) async {
    await _ready;
    if (!mounted) return;
    final next = update(state.appearance);
    if (state.appearance == next) return;
    state = state.copyWith(appearance: next);
    await LocalStorage.setAppearanceSettings(next);
  }

  static ThemeMode _modeFromStorage(String raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      case 'system':
      default:
        return ThemeMode.system;
    }
  }

  static String _modeToStorage(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }
}
