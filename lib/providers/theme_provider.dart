import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design/tokens/echo_appearance.dart';
import '../data/models/appearance_settings.dart';
import '../data/sources/local_storage.dart';

final themeSettingsProvider =
    StateNotifierProvider<ThemeSettingsNotifier, AppearanceSettings>(
      (ref) => ThemeSettingsNotifier(),
    );

class ThemeSettingsNotifier extends StateNotifier<AppearanceSettings> {
  ThemeSettingsNotifier() : super(const AppearanceSettings()) {
    _ready = _load();
  }

  late final Future<void> _ready;

  Future<void> _load() async {
    final settings = await LocalStorage.getAppearanceSettings();
    if (mounted) state = settings;
  }

  Future<void> setThemeMode(ThemeMode value) =>
      _save((current) => current.copyWith(mode: value));

  Future<void> setColorTheme(EchoColorTheme value) =>
      _save((current) => current.copyWith(colorTheme: value));

  Future<void> setOled(bool value) =>
      _save((current) => current.copyWith(oled: value));

  Future<void> setGlassQuality(EchoGlassQuality value) =>
      _save((current) => current.copyWith(glassQuality: value));

  Future<void> setDensity(EchoDensity value) =>
      _save((current) => current.copyWith(density: value));

  Future<void> setTextScale(double value) => _save(
    (current) => current.copyWith(
      textScale: AppearanceSettings.normalizeTextScale(value),
    ),
  );

  Future<void> setSongRowStyle(EchoSongRowStyle value) =>
      _save((current) => current.copyWith(songRowStyle: value));

  Future<void> setHapticLevel(EchoHapticLevel value) =>
      _save((current) => current.copyWith(hapticLevel: value));

  Future<void> resetAppearance() =>
      _save((current) => AppearanceSettings(mode: current.mode));

  Future<void> _save(
    AppearanceSettings Function(AppearanceSettings) update,
  ) async {
    await _ready;
    if (!mounted) return;
    final next = update(state);
    if (state == next) return;
    state = next;
    await LocalStorage.setAppearanceSettings(next);
  }
}
