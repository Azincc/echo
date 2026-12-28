import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:echoes/core/services/audio_handler_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:mocktail/mocktail.dart';

class _MockAudioPlayer extends Mock implements AudioPlayer {}

void main() {
  late _MockAudioPlayer player;
  late EchoAudioHandler handler;
  late StreamController<bool> playingEvents;
  late StreamController<ProcessingState> processingEvents;

  void emitProcessingState(ProcessingState state) {
    when(() => player.processingState).thenReturn(state);
    processingEvents.add(state);
  }

  setUp(() {
    player = _MockAudioPlayer();
    playingEvents = StreamController<bool>(sync: true);
    processingEvents = StreamController<ProcessingState>(sync: true);
    addTearDown(playingEvents.close);
    addTearDown(processingEvents.close);
    when(() => player.playingStream).thenAnswer((_) => playingEvents.stream);
    when(() => player.positionStream).thenAnswer((_) => const Stream.empty());
    when(
      () => player.processingStateStream,
    ).thenAnswer((_) => processingEvents.stream);
    when(() => player.playing).thenReturn(true);
    when(() => player.processingState).thenReturn(ProcessingState.ready);
    when(() => player.position).thenReturn(const Duration(seconds: 2));
    when(() => player.bufferedPosition).thenReturn(const Duration(seconds: 3));
    when(() => player.speed).thenReturn(1.0);
    handler = EchoAudioHandler(player);
  });

  test('media session advertises seek support for notification progress', () {
    expect(echoPlaybackSystemActions, contains(MediaAction.seek));
  });

  test('lyrics preserve the playback clock and merge late artwork', () async {
    const song = MediaItem(
      id: 'a',
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
    );
    const line = (songId: 'a', title: 'Line 1', subtitle: null);
    await handler.updateMediaItem(song, position: const Duration(seconds: 14));
    final clock = handler.playbackState.value;
    handler.setControlCenterLyric(line);
    final displayed = handler.mediaItem.value!;
    expect(displayed.title, 'Line 1');
    expect(displayed.artist, 'Song - Artist');
    expect(displayed.album, song.album);
    expect(displayed.id, song.id);
    handler.setControlCenterLyric(line);
    expect(handler.mediaItem.value, same(displayed));

    handler.setControlCenterLyric((
      songId: 'a',
      title: 'Line 1',
      subtitle: '译文',
    ));
    final cover = Uri.file('/cover.jpg');
    handler.updateArtwork(song, cover);
    expect(handler.mediaItem.value!.title, 'Line 1');
    expect(handler.mediaItem.value!.artist, '译文');
    expect(handler.mediaItem.value!.artUri, cover);
    handler.setControlCenterLyric((
      songId: 'a',
      title: null,
      subtitle: 'Line 2',
    ));
    expect(handler.mediaItem.value!.title, 'Song');
    expect(handler.mediaItem.value!.artist, 'Line 2');
    handler.setControlCenterLyric(null);
    expect(handler.mediaItem.value!.artist, 'Artist');
    expect(handler.mediaItem.value!.artUri, cover);
    expect(handler.playbackState.value, same(clock));

    handler.setControlCenterLyric(line);
    const next = MediaItem(id: 'b', title: 'Next');
    await handler.updateMediaItem(next);
    handler.updateArtwork(song, cover);
    handler.setControlCenterLyric(line);
    expect(handler.mediaItem.value, same(next));
  });

  test('publishes song details without changing the playback state', () async {
    const song = MediaItem(id: 'song', title: 'Current song', artist: 'Artist');
    await handler.updateMediaItem(song);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );

    emitProcessingState(ProcessingState.buffering);
    await handler.updateMediaItem(song, position: const Duration(seconds: 2));
    expect(handler.mediaItem.value, song);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.buffering,
    );
    expect(handler.playbackState.value.playing, isTrue);
    expect(
      handler.playbackState.value.bufferedPosition,
      const Duration(seconds: 3),
    );
  });

  test('notification can pause playback after replacing the source', () async {
    emitProcessingState(ProcessingState.ready);
    await handler.loadSource((_) async {
      emitProcessingState(ProcessingState.idle);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.loading,
      );
      emitProcessingState(ProcessingState.ready);
    });
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.ready,
    );
    expect(handler.playbackState.value.controls, contains(MediaControl.pause));

    var pauseRequests = 0;
    handler.onPause = () async {
      pauseRequests++;
      await player.pause();
    };
    when(player.pause).thenAnswer((_) async {
      when(() => player.playing).thenReturn(false);
      playingEvents.add(false);
    });
    await handler.pause();

    expect(pauseRequests, 1);
    verify(player.pause).called(1);
    expect(handler.playbackState.value.playing, isFalse);
    expect(handler.playbackState.value.controls, contains(MediaControl.play));
    expect(
      handler.playbackState.value.updatePosition,
      const Duration(seconds: 2),
    );
  });

  test('stopping during overlapping source loads ends the session', () async {
    final first = Completer<void>();
    final second = Completer<void>();
    final firstLoad = handler.loadSource((_) => first.future);
    final secondLoad = handler.loadSource((_) => second.future);

    first.complete();
    await firstLoad;
    emitProcessingState(ProcessingState.idle);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.loading,
    );
    when(player.stop).thenAnswer((_) async {
      emitProcessingState(ProcessingState.idle);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    });
    var stopRequests = 0;
    handler.onStop = () {
      stopRequests++;
      return handler.stopSession();
    };
    await handler.stop();
    second.complete();
    await secondLoad;
    verify(player.stop).called(1);
    expect(stopRequests, 1);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
  });

  test(
    'media controls follow the pending play intent until preparation ends',
    () {
      when(() => player.playing).thenReturn(false);
      emitProcessingState(ProcessingState.loading);
      handler.setPendingPlayIntent(true);
      playingEvents.add(false);
      expect(handler.playbackState.value.playing, isTrue);
      expect(
        handler.playbackState.value.controls,
        contains(MediaControl.pause),
      );

      handler.setPendingPlayIntent(false);
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.playbackState.value.controls, contains(MediaControl.play));

      handler.setPendingPlayIntent(true);
      emitProcessingState(ProcessingState.ready);
      handler.setPendingPlayIntent(null);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.ready,
      );
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.playbackState.value.controls, contains(MediaControl.play));
    },
  );

  test(
    'delegates media-session seeks to the player notifier callback',
    () async {
      Duration? received;
      handler.onSeek = (position) async {
        received = position;
      };

      await handler.seek(const Duration(seconds: 45));

      expect(received, const Duration(seconds: 45));
      verifyNever(() => player.seek(any()));
    },
  );

  test('adds the server timeOffset to media-session progress', () {
    handler.setPositionOffset(const Duration(seconds: 45));

    expect(
      handler.playbackState.value.updatePosition,
      const Duration(seconds: 47),
    );
    expect(
      handler.playbackState.value.bufferedPosition,
      const Duration(seconds: 48),
    );
  });
}
