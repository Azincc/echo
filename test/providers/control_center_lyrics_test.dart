import 'dart:async';

import 'package:echoes/core/services/audio_handler_service.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/lyrics.dart';
import 'package:echoes/data/models/lyrics_line.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/models/structured_lyrics.dart';
import 'package:echoes/features/settings/widgets/control_center_lyrics_sheet.dart';
import 'package:echoes/providers/control_center_lyrics_provider.dart';
import 'package:echoes/providers/control_center_lyrics_settings_provider.dart';
import 'package:echoes/providers/lyric_calibration_provider.dart';
import 'package:echoes/providers/lyrics_cover_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:shared_preferences/shared_preferences.dart';

import '../features/player/test_player_notifier.dart';

class _Player extends TestPlayerNotifier {
  _Player(super.initialState);

  ControlCenterLyric? displayed;

  @override
  void setControlCenterLyric(ControlCenterLyric? lyric) => displayed = lyric;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('control center preferences are opt-in and persist', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: ControlCenterLyricsSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('歌词提前量'), findsNothing);
    await tester.tap(find.text('显示同步歌词'));
    await tester.pumpAndSettle();
    expect(find.text('仅原文'), findsOneWidget);
    await tester.tap(find.text('在副标题显示歌词'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('歌词语言'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('双语 · 译文优先'));
    await tester.pumpAndSettle();
    expect(find.text('在副标题显示歌词'), findsNothing);
    expect(find.text('双语 · 译文优先'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('增加 0.5 秒'));
    await tester.pumpAndSettle();
    expect(find.text('0.5 秒'), findsOneWidget);

    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    await restored.read(controlCenterLyricsSettingsProvider.notifier).ready;
    final settings = restored.read(controlCenterLyricsSettingsProvider);
    expect(settings.enabled, isTrue);
    expect(settings.language, ControlCenterLyricsLanguage.translationFirst);
    expect(settings.useSubtitle, isTrue);
    expect(settings.leadMs, 500);
  });

  test('existing preferences default to the original language', () {
    final settings = ControlCenterLyricsSettings.fromJson({
      'enabled': true,
      'useSubtitle': true,
      'leadMs': 1500,
    });
    expect(settings.language, ControlCenterLyricsLanguage.original);
    expect(settings.useSubtitle, isTrue);
    expect(settings.leadMs, 1500);
  });

  testWidgets('lyrics follow playback and track changes without UI frames', (
    tester,
  ) async {
    final player = _Player(
      PlayerState(
        currentSong: Song(id: 'a', title: 'First'),
        isPlaying: true,
        processingState: ProcessingState.ready,
      ),
    );
    final next = Completer<Lyrics?>();
    final lyrics = Lyrics(
      sourceId: 'test',
      entries: [
        StructuredLyrics(
          synced: true,
          offsetMs: 500,
          lines: [
            LyricsLine(startMs: 1000, value: 'First line\nTranslation'),
            LyricsLine(startMs: 2000, value: 'Second line'),
            LyricsLine(startMs: 3000, value: ' \u200b '),
          ],
        ),
      ],
    );
    var loads = 0;
    final container = ProviderContainer(
      overrides: [
        playerProvider.overrideWith((ref) => player),
        currentLyricCalibrationKeyProvider.overrideWith(
          (ref) => ref.watch(playerProvider.select((s) => s.currentSong?.id)),
        ),
        currentLyricsProvider.overrideWith((ref) async {
          final id = ref.watch(playerProvider.select((s) => s.currentSong?.id));
          loads++;
          if (id == 'b') return next.future;
          return lyrics;
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (_, ref, _) {
            ref.watch(controlCenterLyricsSyncProvider);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    final settings = container.read(
      controlCenterLyricsSettingsProvider.notifier,
    );
    await settings.ready;
    expect(loads, 0);
    await settings.update(enabled: true);
    await tester.pumpAndSettle();
    expect(player.displayed, isNull);

    // Flush async work, but deliberately do not render any more frames.
    await player.seek(const Duration(milliseconds: 1500));
    await tester.idle();
    expect(player.displayed?.title, 'First line');
    await settings.update(language: ControlCenterLyricsLanguage.translation);
    await tester.idle();
    expect(player.displayed?.title, 'Translation');
    await settings.update(language: ControlCenterLyricsLanguage.originalFirst);
    await tester.idle();
    expect(player.displayed, (
      songId: 'a',
      title: 'First line',
      subtitle: 'Translation',
    ));
    await settings.update(
      language: ControlCenterLyricsLanguage.translationFirst,
    );
    await tester.idle();
    expect(player.displayed, (
      songId: 'a',
      title: 'Translation',
      subtitle: 'First line',
    ));
    await player.seek(const Duration(seconds: 2));
    await tester.idle();
    expect(player.displayed?.title, 'Translation');
    await settings.update(leadMs: 500, useSubtitle: true);
    await tester.idle();
    expect(player.displayed, (
      songId: 'a',
      title: 'Second line',
      subtitle: null,
    ));
    await settings.update(language: ControlCenterLyricsLanguage.translation);
    await tester.idle();
    expect(player.displayed, (
      songId: 'a',
      title: null,
      subtitle: 'Second line',
    ));
    final timing = container.read(lyricCalibrationProvider('a').notifier);
    await timing.adjust(deltaMs: 500);
    await player.seek(const Duration(milliseconds: 2100));
    await tester.idle();
    expect(player.displayed?.subtitle, 'Translation');
    await player.seek(const Duration(milliseconds: 2500));
    await tester.idle();
    expect(player.displayed?.subtitle, 'Second line');
    await player.togglePlayPause();
    await tester.idle();
    expect(player.displayed, isNull);
    await player.togglePlayPause();
    await tester.idle();
    expect(player.displayed?.subtitle, 'Second line');
    await player.seek(const Duration(milliseconds: 3500));
    await tester.idle();
    expect(player.displayed, isNull);
    await player.seek(const Duration(milliseconds: 1500));
    await tester.idle();
    expect(player.displayed?.subtitle, 'Translation');
    expect(loads, 1);

    player.emit(
      PlayerState(
        currentSong: Song(id: 'b', title: 'Next'),
        position: const Duration(seconds: 1),
        isPlaying: true,
        processingState: ProcessingState.ready,
      ),
    );
    await tester.idle();
    expect(player.displayed, isNull);
    expect(loads, 2);
    next.complete(lyrics);
    await tester.idle();
    expect(player.displayed?.songId, 'b');
    await settings.update(enabled: false);
    await tester.idle();
    expect(player.displayed, isNull);
  });
}
