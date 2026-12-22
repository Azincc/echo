import 'dart:convert';

import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/repositories/library_repository.dart';
import 'package:echoes/data/repositories/music_repository.dart';
import 'package:echoes/data/sources/local_storage.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/auth_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Libraries extends Mock implements LibraryRepository {}

class _Music extends Mock implements MusicRepository {}

class _Connectivity extends Mock implements ConnectivityMonitor {}

Map<String, dynamic> session(String title, int seconds) => {
  'queue': [
    {'id': 'intro', 'title': 'Intro', 'duration': 60},
    {
      'id': 'same-song-id',
      'title': title,
      'duration': 180,
      'coverArt': 'al-old_0',
    },
  ],
  'currentIndex': 1,
  'currentSongId': 'same-song-id',
  'positionMs': seconds * 1000,
  'isPlaying': true,
  'updatedAt': DateTime(2025).millisecondsSinceEpoch,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'switching and restarting restore each library paused, even for matching IDs',
    () async {
      SharedPreferences.setMockInitialValues({});
      await LocalStorage.savePlaybackSession('a', {
        ...session('Song A', 35),
        'albumQueue': true,
        'sourceLabel': '最近播放 · 清晨',
        'previous': {...session('Earlier', 88), 'sourceLabel': 'My album'},
      });
      await LocalStorage.savePlaybackSession('b', session('Song B', 58));
      final a = MusicLibrary(
        id: 'a',
        name: 'A',
        isActive: true,
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
      );
      final b = a.copyWith(id: 'b', name: 'B', isActive: false);
      final libraries = _Libraries();
      when(libraries.watchLibraries).thenAnswer((_) => Stream.value([a, b]));
      final connectivity = _Connectivity();
      final music = _Music();
      when(() => music.getSong('same-song-id')).thenAnswer(
        (_) async =>
            Song(id: 'same-song-id', title: 'Song A', coverArt: 'mf-track_1'),
      );
      when(() => connectivity.currentNetworkType).thenReturn(NetworkType.none);
      when(
        () => connectivity.networkTypeStream,
      ).thenAnswer((_) => const Stream.empty());
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      ProviderContainer open() => ProviderContainer(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(libraries),
          musicRepositoryProvider.overrideWithValue(music),
          connectivityMonitorProvider.overrideWithValue(connectivity),
        ],
      );

      Future<PlayerState> waitFor(
        ProviderContainer container,
        String title,
      ) async {
        for (var i = 0; i < 100; i++) {
          final state = container.read(playerProvider);
          if (state.currentSong?.title == title) return state;
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        fail('expected restored queue for $title');
      }

      final container = open();
      final first = await waitFor(container, 'Song A');
      expect(first.currentIndex, 1);
      expect(first.sourceLabel, '最近播放 · 清晨');
      expect(first.restoreLabel, 'My album');
      expect(first.isPlaying, isFalse);
      expect(first.albumQueue, isTrue);
      expect(first.position.inSeconds, 35);
      await container
          .read(playerProvider.notifier)
          .seek(const Duration(seconds: 44));
      final auth = container.read(authStateProvider.notifier);
      container.read(playerProvider.notifier).setSleepTimerEndOfTrack();
      expect(container.read(sleepTimerProvider).endOfTrack, isTrue);
      auth.switchLibrary(b);
      expect(container.read(sleepTimerProvider).isActive, isFalse);
      final second = await waitFor(container, 'Song B');
      expect(second.position.inSeconds, 58);
      expect(second.sourceLabel, isEmpty);
      expect(second.albumQueue, isFalse);
      expect(second.restoreLabel, isNull);
      await container
          .read(playerProvider.notifier)
          .seek(const Duration(seconds: 67));
      auth.switchLibrary(a);
      auth.switchLibrary(b);
      expect((await waitFor(container, 'Song B')).position.inSeconds, 67);
      auth.switchLibrary(a);
      final restoredAlbum = await waitFor(container, 'Song A');
      expect(restoredAlbum.position.inSeconds, 44);
      expect(restoredAlbum.albumQueue, isTrue);
      final player = container.read(playerProvider.notifier);
      final playing = container.read(playerProvider).currentSong!;
      player.addToQueue(playing);
      player.moveQueueItem(2, 0);
      expect(container.read(playerProvider).currentIndex, 2);
      expect(container.read(playerProvider).position.inSeconds, 44);
      container.dispose();
      final restarted = open();
      addTearDown(restarted.dispose);
      final afterReorder = await waitFor(restarted, 'Song A');
      expect(afterReorder.albumQueue, isFalse);
      expect(afterReorder.sourceLabel, '最近播放 · 清晨');
      expect(afterReorder.restoreLabel, 'My album');
      expect(afterReorder.position.inSeconds, 44);
      expect(afterReorder.currentIndex, 2);
      expect(afterReorder.queue.map((song) => song.title), [
        'Song A',
        'Intro',
        'Song A',
      ]);
      expect(afterReorder.currentSong?.coverArt, 'al-old_0');
      restarted
          .read(activeAddressProvider.notifier)
          .state = const ServerAddress(
        id: 'lan',
        libraryId: 'a',
        label: 'LAN',
        url: 'https://home.test',
        priority: 0,
        status: ServerAddressStatus.ok,
      );
      await Future<void>.delayed(Duration.zero);
      final online = restarted.read(playerProvider);
      expect(online.currentSong?.coverArt, 'mf-track_1');
      expect(
        online.queue
            .where((s) => s.id == 'same-song-id')
            .map((s) => s.coverArt),
        ['mf-track_1', 'mf-track_1'],
      );
      expect(online.isPlaying, isFalse);
      expect(online.position.inSeconds, 44);
      final restoredPlayer = restarted.read(playerProvider.notifier);
      restoredPlayer.setSleepTimer(const Duration(minutes: 15));
      restoredPlayer.removeFromQueue(0);
      expect(restarted.read(playerProvider).currentIndex, 1);
      expect(restarted.read(playerProvider).position.inSeconds, 44);
      restoredPlayer.removeFromQueue(1);
      expect(restarted.read(playerProvider).currentSong?.title, 'Intro');
      expect(restarted.read(sleepTimerProvider).isActive, isTrue);
      expect(restarted.read(playerProvider).position, Duration.zero);
      expect(restarted.read(playerProvider).isPlaying, isFalse);
      restoredPlayer.removeFromQueue(0);
      expect(restarted.read(sleepTimerProvider).isActive, isFalse);
      expect(restarted.read(playerProvider).queue, isEmpty);
      expect(restarted.read(playerProvider).currentSong, isNull);
      restarted.read(authStateProvider.notifier).switchLibrary(b);
      final restored = await waitFor(restarted, 'Song B');
      expect(restored.position.inSeconds, 67);
      expect(restored.isPlaying, isFalse);
    },
  );

  test('progress updates never attach to another queue revision', () async {
    SharedPreferences.setMockInitialValues({});
    await LocalStorage.savePlaybackSession('a', {
      ...session('A', 3),
      'revision': 2,
    });
    await LocalStorage.savePlaybackProgress(
      'a',
      revision: 2,
      positionMs: 9000,
      playing: false,
    );
    expect((await LocalStorage.getPlaybackSession('a'))?['positionMs'], 9000);
    await LocalStorage.savePlaybackSession('a', {
      ...session('B', 6),
      'revision': 3,
    });
    expect((await LocalStorage.getPlaybackSession('a'))?['positionMs'], 6000);
  });

  test(
    'upgrade preserves unassigned data and migrates only a library-tagged session',
    () async {
      final legacy = session('Legacy song', 12);
      final unassigned = jsonEncode(legacy);
      SharedPreferences.setMockInitialValues({
        'playback_session_v1': unassigned,
      });
      expect(await LocalStorage.getPlaybackSession('a'), isNull);
      expect(await LocalStorage.getPlaybackSession('b'), isNull);
      expect(
        (await SharedPreferences.getInstance()).getString(
          'playback_session_v1_unassigned',
        ),
        unassigned,
      );
      SharedPreferences.setMockInitialValues({
        'playback_session_v1': jsonEncode({...legacy, 'libraryId': 'owner'}),
      });
      expect(await LocalStorage.getPlaybackSession('other'), isNull);
      expect(
        (await LocalStorage.getPlaybackSession('owner'))?['positionMs'],
        12000,
      );
    },
  );
}
