import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;

import '../core/services/audio_handler_service.dart';
import '../data/models/lyrics_line.dart';
import '../data/models/structured_lyrics.dart';
import 'control_center_lyrics_settings_provider.dart';
import 'lyric_calibration_provider.dart';
import 'lyrics_cover_provider.dart';
import 'player_provider.dart';

final _timeline = currentLyricsProvider.select((result) {
  // A reloading FutureProvider can still contain the previous song's lyrics.
  final lyrics = result.unwrapPrevious().asData?.value?.getBest();
  return lyrics != null && lyrics.synced ? lyrics : null;
});

final _lineBreak = RegExp(r'[\r\n]+');

ControlCenterLyric? _lineAt(
  String songId,
  Duration position,
  StructuredLyrics? lyrics,
  int calibrationMs,
  ControlCenterLyricsSettings settings,
) {
  if (lyrics == null) return null;
  final index = lyrics.lineIndexAt(
    position,
    calibrationMs: calibrationMs,
    leadMs: settings.leadMs,
  );
  if (index < 0) return null;
  final line = lyrics.lines[index];
  if (line.startMs == null) return null;
  final text = line.value.trim().split(_lineBreak).first;
  if (!LyricsLine.hasVisibleText(text)) return null;
  return (songId: songId, text: text, useSubtitle: settings.useSubtitle);
}

String? _playingSongId(PlayerState state) {
  if (!state.isPlaying || state.pendingPlayIntent != null) return null;
  return switch (state.processingState) {
    ProcessingState.ready || ProcessingState.buffering => state.currentSong?.id,
    _ => null,
  };
}

/// Keep the media session in sync even when the player page is closed.
final controlCenterLyricsSyncProvider = Provider<void>((ref) {
  if (!supportsControlCenterLyrics ||
      !ref.watch(
        controlCenterLyricsSettingsProvider.select((s) => s.enabled),
      )) {
    return;
  }
  final player = ref.watch(playerProvider.notifier);
  ProviderSubscription<StructuredLyrics?>? timeline;
  ProviderSubscription<int>? calibration;
  var disposed = false;
  var scheduled = false;

  // Track and position can change together. Read the latest timeline after
  // invalidation, without waiting for a Flutter frame while the screen is off.
  void scheduleSync() {
    if (scheduled || disposed) return;
    scheduled = true;
    scheduleMicrotask(() {
      if (disposed) return;
      scheduled = false;
      final state = ref.read(playerProvider);
      final id = _playingSongId(state);
      if (id == null) {
        timeline?.close();
        timeline = null;
        calibration?.close();
        calibration = null;
        player.setControlCenterLyric(null);
        return;
      }
      timeline ??= ref.listen(_timeline, (_, _) => scheduleSync());
      calibration ??= ref.listen(
        currentLyricCalibrationMsProvider,
        (_, _) => scheduleSync(),
      );
      player.setControlCenterLyric(
        _lineAt(
          id,
          state.position,
          timeline!.read(),
          calibration!.read(),
          ref.read(controlCenterLyricsSettingsProvider),
        ),
      );
    });
  }

  ref.listen(
    playerProvider.select((s) => (_playingSongId(s), s.position)),
    (_, _) => scheduleSync(),
  );
  ref.listen(controlCenterLyricsSettingsProvider, (_, _) => scheduleSync());
  ref.onDispose(() {
    disposed = true;
    player.setControlCenterLyric(null);
  });
  scheduleSync();
});
