import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/core/services/audio_cache_service.dart';
import 'package:echoes/core/services/download_service.dart';
import 'package:echoes/data/models/audio_quality.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/repositories/library_repository.dart';
import 'package:echoes/data/repositories/music_repository.dart';
import 'package:echoes/data/sources/subsonic_api_client.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/audio_cache_provider.dart';
import 'package:echoes/providers/audio_quality_provider.dart';
import 'package:echoes/providers/auth_provider.dart';
import 'package:echoes/providers/download_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/listening_time_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Libraries extends Mock implements LibraryRepository {}

class _Music extends Mock implements MusicRepository {}

class _Downloads extends Mock implements DownloadService {}

class _Cache extends Mock implements AudioCacheService {}

class _Connectivity extends Mock implements ConnectivityMonitor {}

class _Client extends SubsonicApiClient {
  _Client(Dio dio) : super(dio: dio);
  final urls = <Uri>[];

  @override
  String getStreamUrl(
    String id, {
    String? baseUrl,
    int? maxBitRate,
    String? format,
    int? timeOffset,
  }) {
    final url = super.getStreamUrl(
      id,
      baseUrl: baseUrl,
      maxBitRate: maxBitRate,
      format: format,
      timeOffset: timeOffset,
    );
    urls.add(Uri.parse(url));
    return url;
  }
}

// Keep both just_audio and its cache proxy in the path. Only the native
// decoder is replaced, at the channel where ExoPlayer reports a source error.
void _installDecoder(
  FutureOr<void> Function(Uri source) load, {
  void Function(MockStreamHandlerEventSink)? onListen,
  void Function(String)? onCommand,
  void Function(Duration)? onSeek,
}) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const prefix = 'com.ryanheise.just_audio';
  messenger.setMockMethodCallHandler(const MethodChannel('$prefix.methods'), (
    call,
  ) async {
    if (call.method == 'init') {
      final id = call.arguments['id'];
      MockStreamHandlerEventSink? events;
      messenger.setMockStreamHandler(
        EventChannel('$prefix.events.$id'),
        MockStreamHandler.inline(
          onListen: (_, sink) {
            events = sink;
            onListen?.call(sink);
          },
        ),
      );
      messenger.setMockStreamHandler(
        EventChannel('$prefix.data.$id'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      messenger.setMockMethodCallHandler(MethodChannel('$prefix.methods.$id'), (
        method,
      ) async {
        onCommand?.call(method.method);
        if (method.method == 'seek') {
          onSeek?.call(
            Duration(microseconds: method.arguments['position'] as int),
          );
        }
        if (method.method == 'load') {
          await load(
            Uri.parse(method.arguments['audioSource']['uri'] as String),
          );
          events!.success({
            'processingState': 3,
            'updateTime': DateTime.now().millisecondsSinceEpoch,
            'updatePosition': 0,
            'bufferedPosition': 0,
            'duration': 180000000,
            'currentIndex': 0,
          });
          return {'duration': 180000000};
        }
        return {};
      });
    }
    return {};
  });
}

Future<ProviderContainer> _openPlayerContainer({
  required MusicLibrary library,
  required _Connectivity connectivity,
  required AddressPool pool,
  required _Client client,
  required _Cache cache,
  required AudioQualityLevel quality,
}) async {
  final libraries = _Libraries();
  when(libraries.watchLibraries).thenAnswer((_) => Stream.value([library]));
  final downloads = _Downloads();
  when(
    () => downloads.getDownloadedPath(any(), library.id),
  ).thenAnswer((_) async => null);
  when(
    () => cache.getCachedPath(
      songId: any(named: 'songId'),
      libraryId: library.id,
      quality: quality,
    ),
  ).thenAnswer((_) async => null);
  final music = _Music();
  when(() => music.getSong(any())).thenAnswer((_) async => null);
  final container = ProviderContainer(
    overrides: [
      libraryRepositoryProvider.overrideWithValue(libraries),
      connectivityMonitorProvider.overrideWithValue(connectivity),
      addressPoolProvider.overrideWithValue(pool),
      subsonicApiClientProvider.overrideWithValue(client),
      musicRepositoryProvider.overrideWithValue(music),
      downloadServiceProvider.overrideWithValue(downloads),
      audioCacheServiceProvider.overrideWithValue(cache),
      effectiveQualityProvider.overrideWithValue(quality),
      listeningTimeRecorderProvider.overrideWithValue(
        ListeningTimeRecorder((_) {}),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(librariesProvider.future);
  return container;
}

Future<({ProviderContainer container, _Client client})> _openStreamingPlayer(
  NetworkType Function() networkType, {
  AudioQualityLevel quality = AudioQualityLevel.standard,
}) async {
  const route = ServerAddress(
    id: 'a',
    libraryId: 'home',
    url: 'https://lan.test',
    label: 'LAN',
    priority: 0,
  );
  final library = MusicLibrary(
    id: 'home',
    name: 'Music',
    isActive: true,
    addresses: [route],
    createdAt: DateTime(2025),
    updatedAt: DateTime(2025),
  );
  final dio = Dio();
  addTearDown(dio.close);
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        handler.resolve(
          Response(
            requestOptions: request,
            statusCode: 200,
            data: {
              'subsonic-response': {'status': 'ok'},
            },
          ),
        );
      },
    ),
  );
  final pool = AddressPool(dio)..setAddresses([route]);
  await pool.probeAll();
  final connectivity = _Connectivity();
  when(() => connectivity.currentNetworkType).thenAnswer((_) => networkType());
  when(() => connectivity.observedNetworkType).thenAnswer((_) => networkType());
  when(
    () => connectivity.networkTypeStream,
  ).thenAnswer((_) => const Stream.empty());
  final client = _Client(dio)..setLibrary(library);
  final cache = _Cache();
  if (quality == AudioQualityLevel.original) {
    final temp = await Directory.systemTemp.createTemp('echo-stream-test-');
    addTearDown(() => temp.delete(recursive: true));
    when(
      () => cache.getCacheFilePath(
        songId: any(named: 'songId'),
        libraryId: library.id,
        quality: quality,
      ),
    ).thenAnswer((_) async => '${temp.path}/track');
  }
  final container = await _openPlayerContainer(
    library: library,
    connectivity: connectivity,
    pool: pool,
    client: client,
    cache: cache,
    quality: quality,
  );
  return (container: container, client: client);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final scenario in [
    (suffix: 'flac', quality: AudioQualityLevel.original, offline: false),
    (suffix: 'ape', quality: AudioQualityLevel.standard, offline: false),
    (suffix: 'ape', quality: AudioQualityLevel.standard, offline: true),
  ]) {
    test(
      'playSong recovers Android source errors for ${scenario.suffix}, offline=${scenario.offline}',
      () async {
        SharedPreferences.setMockInitialValues({});
        // Construct the player without the OS notification service. The source
        // loader and error recovery below then run with Android semantics.
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        const primary = ServerAddress(
          id: 'a',
          libraryId: 'home',
          label: 'LAN',
          url: 'https://lan.test',
          priority: 0,
        );
        final backup = primary.copyWith(
          id: 'b',
          url: 'https://public.test',
          priority: 1,
        );
        final library = MusicLibrary(
          id: 'home',
          name: 'Music',
          isActive: true,
          createdAt: DateTime(2025),
          updatedAt: DateTime(2025),
          addresses: [primary, backup],
        );
        final probe = Dio();
        addTearDown(probe.close);
        final requests = <Uri>[];
        final loads = <Uri>[];
        probe.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request.uri);
              final down = loads.isNotEmpty && request.uri.host == 'lan.test';
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: down ? 503 : 200,
                  data: {
                    'subsonic-response': {'status': 'ok'},
                  },
                ),
              );
            },
          ),
        );
        final pool = AddressPool(probe)..setAddresses(library.addresses);
        await pool.probeAll();
        expect(pool.readyAddress?.id, primary.id);
        requests.clear();
        final interfaces = StreamController<NetworkType>.broadcast(sync: true);
        addTearDown(interfaces.close);
        var network = NetworkType.wifi;
        _installDecoder((uri) {
          loads.add(uri);
          if (loads.length == 1) {
            if (scenario.offline) {
              network = NetworkType.none;
              interfaces.add(network);
            }
            throw PlatformException(code: '0', message: 'Source error');
          }
        });
        final quality = scenario.quality;
        final song = Song(
          id: 's',
          title: 'Track',
          suffix: scenario.suffix,
          duration: 180,
          bitRate: 1000,
        );
        final connectivity = _Connectivity();
        when(
          () => connectivity.currentNetworkType,
        ).thenReturn(NetworkType.wifi);
        when(() => connectivity.observedNetworkType).thenAnswer((_) => network);
        when(
          () => connectivity.networkTypeStream,
        ).thenAnswer((_) => interfaces.stream);
        final cache = _Cache();
        final temp = await Directory.systemTemp.createTemp('echo-route-test-');
        addTearDown(() => temp.delete(recursive: true));
        when(
          () => cache.getCacheFilePath(
            songId: song.id,
            libraryId: library.id,
            quality: quality,
          ),
        ).thenAnswer((_) async => '${temp.path}/track');
        final client = _Client(Dio())..setLibrary(library);
        addTearDown(client.dio.close);
        final container = await _openPlayerContainer(
          library: library,
          connectivity: connectivity,
          pool: pool,
          client: client,
          cache: cache,
          quality: quality,
        );
        final player = container.read(playerProvider.notifier);
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        await container.pump();
        expect(
          container.read(authStateProvider).currentLibrary?.id,
          library.id,
        );
        final failures = <String>[];
        await player.playSong(
          song,
          autoPlay: false,
          onNetworkFailure: failures.add,
        );
        expect(
          client.urls.map((url) => url.host),
          scenario.offline ? ['lan.test'] : ['lan.test', 'public.test'],
        );
        expect(loads.length, client.urls.length);
        final cached = scenario.suffix == 'flac';
        for (final url in client.urls) {
          expect(url.queryParameters['format'], cached ? isNull : 'mp3');
          expect(url.queryParameters['maxBitRate'], cached ? isNull : '192');
        }
        if (cached) {
          expect(loads.first.host, '127.0.0.1');
          expect(loads.last, client.urls.last);
          verify(
            () => cache.getCacheFilePath(
              songId: song.id,
              libraryId: library.id,
              quality: quality,
            ),
          ).called(1);
        } else {
          expect(loads, client.urls);
        }
        if (scenario.offline) {
          expect(requests, isEmpty);
          expect(failures, hasLength(1));
          final loaded = Completer<void>();
          container.listen(playerProvider.select((s) => s.currentBitRateKbps), (
            _,
            rate,
          ) {
            if (rate == 192 && !loaded.isCompleted) loaded.complete();
          });
          network = NetworkType.wifi;
          final probe = pool.probeAll(networkChanged: true);
          interfaces.add(network);
          await probe;
          await loaded.future.timeout(const Duration(seconds: 3));
          expect(client.urls.map((url) => url.host), [
            'lan.test',
            'public.test',
          ]);
          expect(loads, client.urls);
          expect(client.urls.last.queryParameters['format'], 'mp3');
          expect(client.urls.last.queryParameters['maxBitRate'], '192');
          expect(container.read(playerProvider).currentSong?.id, song.id);
          expect(container.read(playerProvider).isPlaying, isFalse);
        } else {
          expect(failures, isEmpty);
          expect(container.read(playerProvider).currentQuality, quality);
          expect(
            container.read(playerProvider).currentBitRateKbps,
            cached ? 1000 : 192,
          );
        }
      },
    );
  }

  test(
    'a broken stream retries on unchanged Wi-Fi and an offline song ignores the old playhead',
    () async {
      SharedPreferences.setMockInitialValues({});
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      var network = NetworkType.wifi;
      final commands = <String>[];
      late MockStreamHandlerEventSink events;
      _installDecoder(
        (_) {},
        onListen: (sink) => events = sink,
        onCommand: commands.add,
      );
      final (:container, :client) = await _openStreamingPlayer(() => network);
      final player = container.read(playerProvider.notifier);
      await container.pump();
      final first = Song(
        id: 'first',
        title: 'First',
        duration: 180,
        suffix: 'mp3',
        bitRate: 160,
      );
      await player.playSong(first);
      events.success({
        'processingState': 3,
        'updateTime': DateTime.now().millisecondsSinceEpoch,
        'updatePosition': 45000000,
        'bufferedPosition': 45000000,
        'duration': 180000000,
        'currentIndex': 0,
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(playerProvider).position.inSeconds, 45);

      events.error(code: 'networkError', message: '网络连接已断开');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(playerProvider).isPlaying, isFalse);
      expect(container.read(playerProvider).position.inSeconds, 45);
      final resumed = Completer<void>();
      container.listen(playerProvider.select((s) => s.isPlaying), (_, playing) {
        if (playing && !resumed.isCompleted) resumed.complete();
      });
      await resumed.future.timeout(const Duration(seconds: 7));
      expect(client.urls.length, 2);
      expect(commands, contains('seek'));

      network = NetworkType.none;
      final next = Song(id: 'next', title: 'Next', duration: 99);
      final failures = <String>[];
      await player.playSong(next, onNetworkFailure: failures.add);
      await Future<void>.delayed(const Duration(milliseconds: 550));
      expect(commands, contains('pause'));
      expect(failures, hasLength(1));
      final state = container.read(playerProvider);
      expect(state.currentSong?.id, next.id);
      expect(state.isPlaying, isFalse);
      expect(state.position, Duration.zero);
      expect(state.duration, const Duration(seconds: 99));
    },
  );

  test(
    'stopping while a song is being resolved cancels its pending play',
    () async {
      SharedPreferences.setMockInitialValues({});
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final loads = <Uri>[];
      _installDecoder(loads.add);
      final (:container, :client) = await _openStreamingPlayer(
        () => NetworkType.wifi,
      );
      final player = container.read(playerProvider.notifier);
      await container.pump();
      final song = Song(id: 'next', title: 'Next', duration: 90);
      final searching = Completer<void>();
      final result = Completer<String?>();
      final downloads = container.read(downloadServiceProvider);
      when(() => downloads.getDownloadedPath(song.id, 'home')).thenAnswer((_) {
        if (!searching.isCompleted) searching.complete();
        return result.future;
      });
      final pending = player.playSong(song);
      await searching.future.timeout(const Duration(seconds: 3));
      await player.stop();
      result.complete(null);
      await pending;
      expect(loads, isEmpty);
      expect(client.urls, isEmpty);
      expect(container.read(playerProvider).isPlaying, isFalse);

      await player.play();
      expect(loads, hasLength(1));
      expect(container.read(playerProvider).isPlaying, isTrue);
    },
  );

  for (final autoPlay in [true, false]) {
    test(
      'changing play intent during source preparation, autoPlay=$autoPlay',
      () async {
        SharedPreferences.setMockInitialValues({});
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final loads = <Uri>[];
        final commands = <String>[];
        _installDecoder(loads.add, onCommand: commands.add);
        final (:container, :client) = await _openStreamingPlayer(
          () => NetworkType.wifi,
        );
        final player = container.read(playerProvider.notifier);
        await container.pump();
        await player.playSong(Song(id: 'first', title: 'First', duration: 180));

        final next = Song(id: 'next', title: 'Next', duration: 90);
        final lookup = Completer<void>();
        final path = Completer<String?>();
        final downloads = container.read(downloadServiceProvider);
        when(() => downloads.getDownloadedPath(next.id, 'home')).thenAnswer((
          _,
        ) {
          if (!lookup.isCompleted) lookup.complete();
          return path.future;
        });
        final loading = player.playSong(next, autoPlay: autoPlay);
        await lookup.future.timeout(const Duration(seconds: 3));
        commands.clear();
        loads.clear();
        client.urls.clear();
        expect(container.read(playerProvider).isPlaying, isFalse);
        expect(container.read(playerProvider).pauseControlVisible, autoPlay);

        final intents = autoPlay ? [false, true, false] : [true];
        for (final intent in intents) {
          await player.togglePlayPause().timeout(const Duration(seconds: 3));
          expect(container.read(playerProvider).pendingPlayIntent, intent);
          expect(container.read(playerProvider).pauseControlVisible, intent);
        }
        expect(commands, isNot(contains('play')));
        path.complete(null);
        await loading;
        final ready = container.read(playerProvider);
        expect(ready.pendingPlayIntent, isNull);
        expect(ready.isPlaying, intents.last);
        expect(ready.pauseControlVisible, intents.last);
        expect(loads, hasLength(1));
        expect(client.urls, hasLength(1));
        verify(() => downloads.getDownloadedPath(next.id, 'home')).called(1);
      },
    );
  }

  group('queue playback', () {
    late ProviderContainer container;
    late PlayerNotifier player;
    late MockStreamHandlerEventSink events;
    final seeks = <Duration>[];
    final album = List.generate(
      8,
      (index) => Song(
        id: 'track-$index',
        title: 'Track $index',
        duration: 180,
        album: 'Test',
        albumId: 'album',
        track: index + 1,
      ),
    );
    PlayerState current() => container.read(playerProvider);
    Song preview(String id) => Song(
      id: id,
      title: id,
      isPreview: true,
      previewSource: 'test',
      previewTrackId: id,
      previewStreamUrl: 'https://preview.test/$id.mp3',
    );
    void completeTrack() {
      events.success({
        'processingState': 4,
        'updateTime': DateTime.now().millisecondsSinceEpoch,
        'updatePosition': 180000000,
        'bufferedPosition': 180000000,
        'duration': 180000000,
        'currentIndex': 0,
      });
    }

    Future<void> until(bool Function() condition) async {
      for (var i = 0; i < 100; i++) {
        if (condition()) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      fail('expected queue transition, got ${current().currentSong?.id}');
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      seeks.clear();
      _installDecoder(
        (_) {},
        onListen: (sink) => events = sink,
        onSeek: seeks.add,
      );
      container = (await _openStreamingPlayer(
        () => NetworkType.wifi,
      )).container;
      player = container.read(playerProvider.notifier);
      await container.pump();
      await player.playQueue(album, startIndex: 4, albumQueue: true);
    });

    test(
      'two previews auto-return to the original album, playhead and next row',
      () async {
        const mark = Duration(minutes: 2, seconds: 13);
        await player.seek(mark);
        await player.playPreviewSong(preview('first'));
        expect(current().isPreviewSession, isTrue);
        await player.playPreviewSong(preview('second'));
        expect(current().currentSong?.id, 'second');
        expect(current().restoreLabel, '专辑 · Test');
        seeks.clear();
        completeTrack();
        await until(
          () => current().currentSong == album[4] && current().isPlaying,
        );
        expect(current().queue, album);
        expect(current().albumQueue, isTrue);
        expect(current().restoreLabel, isNull);
        expect(seeks.single.inSeconds, 133);
        await player.next();
        expect(current().currentSong, album[5]);
      },
    );

    test(
      'restoration respects pauses both before and during interruption',
      () async {
        await player.pause();
        await player.playQueue([album.last], sourceLabel: '搜索');
        expect(current().sourceLabel, '搜索');
        expect(current().restoreLabel, '专辑 · Test');
        await player.restorePreviousQueue();
        expect(current().isPlaying, isFalse);
        expect(current().currentSong, album[4]);
        await player.play();
        await player.playPreviewSong(preview('single'));
        await player.pause();
        await player.restorePreviousQueue();
        expect(current().isPlaying, isFalse);
        expect(current().currentSong, album[4]);
        expect(current().queue, album);
      },
    );

    test(
      'first library insertion during preview creates a durable follow-up queue',
      () async {
        await player.pause();
        while (current().queue.isNotEmpty) {
          player.removeFromQueue(current().queue.length - 1);
        }
        await player.playPreviewSong(preview('first'));
        await player.playNext(album.first);
        player.addToQueue(album.last);
        expect(current().queue.single.isPreview, isTrue);
        completeTrack();
        await until(
          () => current().currentSong == album.first && current().isPlaying,
        );
        expect(current().queue, [album.first, album.last]);
        expect(current().isPreviewSession, isFalse);
        await player.setPlaybackMode(PlaybackMode.repeatOne);
        await player.playNext(album[2]);
        completeTrack();
        await until(
          () => current().currentSong == album[2] && current().isPlaying,
        );
        expect(player.playbackMode, PlaybackMode.repeatOne);
      },
    );

    test(
      'shuffle runs once per row, follows history, and restores album order',
      () async {
        await player.setShuffleEnabled(true);
        final round = current().queue;
        expect(round.first, album[4]);
        expect(round.toSet(), album.toSet());
        for (final song in round.skip(1)) {
          await player.next();
          expect(current().currentSong, song);
        }
        await player.next();
        final first = current().currentSong;
        expect(first, isNot(round.last));
        await player.previous();
        expect(current().currentSong, round.last);
        await player.next();
        expect(current().currentSong, first);
        await player.setShuffleEnabled(false);
        expect(current().currentSong, first);
        expect(current().queue, album);
        expect(current().currentIndex, album.indexOf(first!));
        expect(current().prefersAlbumGain, isTrue);
      },
    );

    test(
      'FIFO insertion and undo preserve actual ordering and sleep deadline',
      () async {
        await player.setShuffleEnabled(true);
        final round = current().queue;
        player.setSleepTimer(const Duration(minutes: 30));
        final deadline = current().sleepTimer.deadlineAt;
        await player.playNext(album.first);
        await player.playNext(album.last);
        player.addToQueue(album[3]);
        final undo = player.removeQueueItemWithUndo(1);
        expect(current().queue[1], album.last);
        undo!();
        expect(current().queue.last, album[3]);
        for (final song in [album.first, album.last, round[1]]) {
          await player.next();
          expect(current().currentSong, song);
        }
        await player.clearQueue();
        expect(current().queue, [
          round.first,
          album.first,
          album.last,
          round[1],
        ]);
        expect(current().sleepTimer.deadlineAt, deadline);
        player.setStopAfterQueue(true);
        completeTrack();
        await until(() => !current().isPlaying);
        expect(current().currentIndex, 3);
        expect(current().currentSong, round[1]);
      },
    );
  });

  for (final skip in [false, true]) {
    test(
      skip
          ? 'a late mobile load timeout cannot interrupt the next song'
          : 'a stalled mobile cache load releases the decoder and streams directly',
      () async {
        SharedPreferences.setMockInitialValues({});
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final loads = <Uri>[];
        final stalled = Completer<void>();
        _installDecoder((uri) async {
          loads.add(uri);
          if (loads.length == (skip ? 2 : 1)) {
            stalled.complete();
            // A stuck native load may never resolve, even after disposal.
            await Completer<void>().future;
          }
        });
        final (:container, :client) = await _openStreamingPlayer(
          () => NetworkType.mobile,
          quality: AudioQualityLevel.original,
        );
        final player = container.read(playerProvider.notifier);
        debugDefaultTargetPlatformOverride = skip
            ? TargetPlatform.iOS
            : TargetPlatform.android;
        await container.pump();
        Song track(String id) => Song(
          id: id,
          title: id,
          duration: 180,
          suffix: 'flac',
          bitRate: 1000,
        );
        // Exercise both a hung first activation and a replacement on an
        // already active decoder (where the user can skip immediately).
        if (skip) await player.playSong(track('previous'), autoPlay: false);
        final time = FakeAsync();
        final clockZone = time.run((_) => Zone.current);
        final pending = runZoned(
          () => player.playSong(track('stalled')),
          zoneSpecification: ZoneSpecification(
            createTimer: (_, parent, zone, delay, callback) =>
                delay == const Duration(seconds: 12)
                ? clockZone.createTimer(delay, zone.bindCallback(callback))
                : parent.createTimer(zone, delay, callback),
          ),
        );
        await stalled.future.timeout(const Duration(seconds: 3));
        expect(loads.last.host, '127.0.0.1');
        if (skip) await player.playSong(track('next'));
        time.elapse(const Duration(seconds: 12));
        await pending.timeout(const Duration(seconds: 3));

        expect(
          client.urls.map((uri) => uri.queryParameters['id']),
          skip ? ['previous', 'stalled', 'next'] : ['stalled', 'stalled'],
        );
        if (!skip) {
          expect(loads.last, client.urls.last);
          expect(loads.last.queryParameters['format'], isNull);
        }
        final state = container.read(playerProvider);
        expect(state.currentSong?.id, skip ? 'next' : 'stalled');
        expect(state.currentQuality, AudioQualityLevel.original);
        expect(state.isPlaying, isTrue);
      },
    );
  }

  test('stalled network buffering resumes the song at its playhead', () async {
    SharedPreferences.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    late MockStreamHandlerEventSink events;
    final seeks = <Duration>[];
    final loads = <Uri>[];
    _installDecoder(
      loads.add,
      onListen: (sink) => events = sink,
      onSeek: seeks.add,
    );
    final (:container, :client) = await _openStreamingPlayer(
      () => NetworkType.wifi,
      quality: AudioQualityLevel.original,
    );
    // Drive the polling clock explicitly while the native-channel fixture and
    // the asynchronous source load continue to run on the normal event loop.
    final time = FakeAsync();
    final clockZone = time.run((_) => Zone.current);
    final player = runZoned(
      () => container.read(playerProvider.notifier),
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (_, _, zone, period, callback) => clockZone
            .createPeriodicTimer(period, zone.bindUnaryCallback(callback)),
      ),
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await container.pump();
    final song = Song(
      id: 'stream',
      title: 'Track',
      duration: 180,
      suffix: 'flac',
      bitRate: 1000,
    );
    await player.playSong(song);
    expect(container.read(playerProvider).isPlaying, isTrue);

    const playhead = Duration(seconds: 45);
    Future<void> buffering(Duration buffered) async {
      events.success({
        'processingState': 2,
        'updateTime': DateTime.now().millisecondsSinceEpoch,
        'updatePosition': playhead.inMicroseconds,
        'bufferedPosition': buffered.inMicroseconds,
        'duration': 180000000,
        'currentIndex': 0,
      });
      await Future<void>.delayed(Duration.zero);
    }

    await buffering(playhead);
    time.elapse(const Duration(seconds: 10));
    await buffering(playhead + const Duration(seconds: 1));
    time.elapse(const Duration(seconds: 10));
    expect(client.urls, hasLength(1));
    expect(container.read(playerProvider).isPlaying, isTrue);

    await player.pause();
    time.elapse(const Duration(seconds: 40));
    expect(client.urls, hasLength(1));
    expect(container.read(playerProvider).isPlaying, isFalse);

    await player.play();
    final resumed = Completer<void>();
    container.listen(playerProvider.select((s) => s.isPlaying), (_, playing) {
      if (playing && client.urls.length == 2 && !resumed.isCompleted) {
        resumed.complete();
      }
    });
    time.elapse(const Duration(seconds: 40));
    await resumed.future.timeout(const Duration(seconds: 7));
    expect(client.urls, hasLength(2));
    expect(loads.first.host, '127.0.0.1');
    expect(loads.last, client.urls.last);
    expect(seeks, contains(playhead));
    expect(container.read(playerProvider).currentSong?.id, song.id);
    expect(container.read(playerProvider).isPlaying, isTrue);
  });
}
