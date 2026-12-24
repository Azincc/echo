import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/logger.dart';

bool get supportsControlCenterLyrics =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

@immutable
class ControlCenterLyricsSettings {
  const ControlCenterLyricsSettings({
    this.enabled = false,
    this.useSubtitle = false,
    this.leadMs = 0,
  });

  static const leadStepMs = 500;
  static const maxLeadMs = 5000;

  final bool enabled;
  final bool useSubtitle;
  final int leadMs;

  static int _normalizeLead(int ms) =>
      (ms.clamp(0, maxLeadMs) / leadStepMs).round() * leadStepMs;

  factory ControlCenterLyricsSettings.fromJson(Map<String, dynamic> json) {
    final lead = json['leadMs'];
    return ControlCenterLyricsSettings(
      enabled: json['enabled'] == true,
      useSubtitle: json['useSubtitle'] == true,
      leadMs: lead is int ? _normalizeLead(lead) : 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'useSubtitle': useSubtitle,
    'leadMs': leadMs,
  };
}

final controlCenterLyricsSettingsProvider =
    StateNotifierProvider<
      ControlCenterLyricsSettingsNotifier,
      ControlCenterLyricsSettings
    >((ref) => ControlCenterLyricsSettingsNotifier());

class ControlCenterLyricsSettingsNotifier
    extends StateNotifier<ControlCenterLyricsSettings> {
  ControlCenterLyricsSettingsNotifier()
    : super(const ControlCenterLyricsSettings()) {
    ready = _load();
  }

  static const _key = 'control_center_lyrics_settings';
  late final Future<void> ready;
  Future<void> _pendingWrite = Future<void>.value();

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null && mounted) {
        state = ControlCenterLyricsSettings.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (error) {
      Logger.warn('Failed to load control center lyrics settings', error);
    }
  }

  Future<void> update({bool? enabled, bool? useSubtitle, int? leadMs}) async {
    await ready;
    if (!mounted) return;
    final next = ControlCenterLyricsSettings(
      enabled: enabled ?? state.enabled,
      useSubtitle: useSubtitle ?? state.useSubtitle,
      leadMs: ControlCenterLyricsSettings._normalizeLead(
        leadMs ?? state.leadMs,
      ),
    );
    if (state.enabled == next.enabled &&
        state.useSubtitle == next.useSubtitle &&
        state.leadMs == next.leadMs) {
      return;
    }
    state = next;
    _pendingWrite = _pendingWrite
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          if (!await prefs.setString(_key, jsonEncode(next.toJson()))) {
            throw StateError('Control center lyrics settings were not saved');
          }
        })
        .catchError((Object error) {
          Logger.warn('Failed to save control center lyrics settings', error);
        });
    await _pendingWrite;
  }
}
