import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/logger.dart';
import '../data/models/structured_lyrics.dart';
import 'auth_provider.dart';
import 'lyrics_cover_provider.dart';
import 'player_provider.dart';

/// Only a changed timeline invalidates calibration, not a cache refresh or
/// a new translation with identical timestamps. No lyric text is persisted.
String? lyricCalibrationKey(
  String libraryId,
  String songId,
  StructuredLyrics? lyrics,
) {
  if (libraryId.isEmpty ||
      songId.isEmpty ||
      lyrics == null ||
      !lyrics.synced ||
      !lyrics.lines.any((line) => line.startMs != null)) {
    return null;
  }
  final fingerprint = sha256.convert(
    utf8.encode(
      jsonEncode([
        libraryId,
        songId,
        lyrics.offsetMs,
        for (final line in lyrics.lines) line.startMs,
      ]),
    ),
  );
  return 'lyrics_timing_v1_$fingerprint';
}

final currentLyricCalibrationKeyProvider = Provider.autoDispose<String?>((ref) {
  final lyrics = ref.watch(currentLyricsProvider).asData?.value?.getBest();
  if (lyrics == null || !lyrics.synced) return null;
  final songId = ref.watch(playerProvider.select((s) => s.currentSong?.id));
  final libraryId = ref.watch(
    authStateProvider.select((s) => s.currentLibrary?.id),
  );
  return lyricCalibrationKey(libraryId ?? '', songId ?? '', lyrics);
});

final lyricCalibrationProvider = AsyncNotifierProvider.autoDispose
    .family<LyricCalibration, int, String>(LyricCalibration.new);

final currentLyricCalibrationMsProvider = Provider.autoDispose<int>((ref) {
  final key = ref.watch(currentLyricCalibrationKeyProvider);
  return key == null
      ? 0
      : ref.watch(lyricCalibrationProvider(key)).valueOrNull ?? 0;
});

class LyricCalibration extends AutoDisposeFamilyAsyncNotifier<int, String> {
  late SharedPreferences _preferences;
  Future<void> _writes = Future.value();
  int _saved = 0;
  int _revision = 0;

  @override
  Future<int> build(String key) async {
    _preferences = await SharedPreferences.getInstance();
    return _saved = _preferences.getInt(key) ?? 0;
  }

  /// Positive offsets delay the text, just like the player's native offset.
  Future<bool> adjust({int? deltaMs}) async {
    final current = state.asData?.value;
    if (current == null) return false;
    final next = deltaMs == null ? 0 : current + deltaMs;
    if (next == current) return true;
    final keepAlive = ref.keepAlive();
    final revision = ++_revision;
    state = AsyncData(next);
    var saved = false;
    _writes = _writes.then((_) async {
      try {
        saved = next == 0
            ? await _preferences.remove(arg)
            : await _preferences.setInt(arg, next);
        if (saved) _saved = next;
      } catch (e) {
        Logger.warn('Could not save lyric timing', e);
      }
      if (!saved && revision == _revision) state = AsyncData(_saved);
    });
    await _writes;
    keepAlive.close();
    return saved;
  }
}
