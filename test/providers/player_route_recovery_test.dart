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
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/player_provider.dart';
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
void _installDecoder(void Function(Uri source) load) {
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
        MockStreamHandler.inline(onListen: (_, sink) => events = sink),
      );
      messenger.setMockStreamHandler(
        EventChannel('$prefix.data.$id'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      messenger.setMockMethodCallHandler(MethodChannel('$prefix.methods.$id'), (
        method,
      ) async {
        if (method.method == 'load') {
          load(Uri.parse(method.arguments['audioSource']['uri'] as String));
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
        final libraries = _Libraries();
        when(
          libraries.watchLibraries,
        ).thenAnswer((_) => Stream.value([library]));
        final connectivity = _Connectivity();
        when(
          () => connectivity.currentNetworkType,
        ).thenReturn(NetworkType.wifi);
        when(() => connectivity.observedNetworkType).thenAnswer((_) => network);
        when(
          () => connectivity.networkTypeStream,
        ).thenAnswer((_) => interfaces.stream);
        final downloads = _Downloads();
        when(
          () => downloads.getDownloadedPath(song.id, library.id),
        ).thenAnswer((_) async => null);
        final cache = _Cache();
        when(
          () => cache.getCachedPath(
            songId: song.id,
            libraryId: library.id,
            quality: quality,
          ),
        ).thenAnswer((_) async => null);
        final temp = await Directory.systemTemp.createTemp('echo-route-test-');
        addTearDown(() => temp.delete(recursive: true));
        when(
          () => cache.getCacheFilePath(
            songId: song.id,
            libraryId: library.id,
            quality: quality,
          ),
        ).thenAnswer((_) async => '${temp.path}/track');
        final music = _Music();
        when(() => music.getSong(song.id)).thenAnswer((_) async => null);
        final client = _Client(Dio())..setLibrary(library);
        addTearDown(client.dio.close);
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
          ],
        );
        addTearDown(container.dispose);
        await container.read(librariesProvider.future);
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
          expect(loads.map((uri) => uri.host), ['127.0.0.1', '127.0.0.1']);
          verify(
            () => cache.getCacheFilePath(
              songId: song.id,
              libraryId: library.id,
              quality: quality,
            ),
          ).called(2);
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
}
