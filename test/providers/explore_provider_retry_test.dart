import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';
import 'package:echoes/data/models/embed_service_config.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:echoes/data/sources/remote/gd_music_api_client.dart';
import 'package:echoes/providers/explore_provider.dart';
import 'package:echoes/providers/gd_music_provider.dart';
import 'package:echoes/providers/offline_download_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockGdMusicApiClient extends Mock implements GdMusicApiClient {}

void main() {
  const embedConfig = EmbedServiceConfig(
    enabled: true,
    baseUrl: 'http://test.local:5434',
    apiKey: 'library-key',
  );
  test(
    'NetEase track pages use the active Embed, including empty results',
    () async {
      final pages = <int>[];
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(request.uri.path, '/v1/external-tracks');
            expect(request.uri.host, 'test.local');
            expect(request.headers['X-API-Key'], embedConfig.apiKey);
            final page = request.queryParameters['page'] as int;
            pages.add(page);
            expect(request.queryParameters, {
              'query': '原神',
              'source': 'netease',
              'page': page,
              'limit': 30,
            });
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: {
                  'provider': 'netease_enhanced',
                  'tracks': [
                    if (page == 1)
                      for (var i = 0; i < 30; i++)
                        {
                          'id': i,
                          'name': '歌曲$i',
                          'artist': ['甲', '乙'],
                          'cover_url': 'https://p1.music.126.net/cover.jpg',
                        },
                  ],
                },
              ),
            );
          },
        ),
      );
      final gd = _MockGdMusicApiClient();
      final container = _container(
        client: gd,
        embedConfig: embedConfig,
        embed: EmbedServiceClient(dio),
      );
      addTearDown(container.dispose);
      final notifier = container.read(exploreRemoteSearchProvider.notifier);
      await notifier.search(
        keyword: '原神',
        source: 'netease',
        type: ExploreSearchType.song,
      );
      expect(
        container
            .read(exploreRemoteSearchProvider)
            .songs
            .first
            .artworkReference,
        'trusted-url:https://p1.music.126.net/cover.jpg',
      );
      await notifier.loadNextPage();
      final state = container.read(exploreRemoteSearchProvider);
      expect(state.songs.first.artist, '甲 / 乙');
      expect(state.songs, hasLength(30));
      expect(state.error, isNull);
      expect(state.hasMore, isFalse);
      expect(pages, [1, 2]);
      verifyZeroInteractions(gd);
    },
  );

  test(
    'Embed album search keeps track order and uses album pagination',
    () async {
      final pages = <int>[];
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(request.uri.path, '/v1/external-tracks');
            expect(request.headers['X-API-Key'], embedConfig.apiKey);
            expect(request.queryParameters['type'], 'album');
            expect(request.queryParameters['query'], 'Genshin');
            final page = request.queryParameters['page'] as int;
            pages.add(page);
            final ids = page == 1 ? [17, 4] : [9];
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: {
                  'type': 'album',
                  'has_more': page == 1,
                  'tracks': [
                    for (final id in ids)
                      {'id': id, 'name': '曲目$id', 'album': '原神-皎月云间之梦'},
                  ],
                },
              ),
            );
          },
        ),
      );
      final gd = _MockGdMusicApiClient();
      final container = _container(
        client: gd,
        embedConfig: embedConfig,
        embed: EmbedServiceClient(dio),
      );
      addTearDown(container.dispose);
      final notifier = container.read(exploreRemoteSearchProvider.notifier);
      await notifier.search(
        keyword: 'Genshin',
        source: 'netease',
        type: ExploreSearchType.album,
      );
      await notifier.loadNextPage();
      await notifier.loadNextPage();
      final state = container.read(exploreRemoteSearchProvider);
      expect(pages, [1, 2]);
      expect(state.songs.map((song) => song.previewTrackId), ['17', '4', '9']);
      expect(state.hasMore, isFalse);
      expect(state.error, isNull);
      verifyZeroInteractions(gd);
    },
  );

  test('a song-only Embed cannot return song matches as an album', () async {
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: {
                'provider': 'netease_enhanced',
                'tracks': [
                  {'id': 88, 'name': 'Wrong song', 'album': '19'},
                ],
              },
            ),
          );
        },
      ),
    );
    final gd = _MockGdMusicApiClient();
    when(
      () => gd.searchSongs(
        keyword: '19',
        source: 'netease_album',
        count: 30,
        page: 1,
      ),
    ).thenAnswer(
      (_) async => [
        Song(
          id: 'native',
          title: 'Album track',
          album: '19',
          previewSource: 'netease',
        ),
      ],
    );
    final container = _container(
      client: gd,
      embedConfig: embedConfig,
      embed: EmbedServiceClient(dio),
    );
    addTearDown(container.dispose);
    await container
        .read(exploreRemoteSearchProvider.notifier)
        .search(
          keyword: '19',
          source: 'netease',
          type: ExploreSearchType.album,
        );
    expect(
      container.read(exploreRemoteSearchProvider).songs.single.id,
      'native',
    );
  });

  for (final code in [404, 502]) {
    test(
      'HTTP $code from Embed only uses direct search for a legacy server',
      () async {
        var calls = 0;
        final dio = Dio();
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              calls++;
              handler.reject(
                DioException.badResponse(
                  statusCode: code,
                  requestOptions: request,
                  response: Response(requestOptions: request, statusCode: code),
                ),
              );
            },
          ),
        );
        final gd = _SequencedGdMusicApiClient([
          [_previewSong()],
        ]);
        final container = _container(
          client: gd,
          embedConfig: embedConfig,
          embed: EmbedServiceClient(dio),
        );
        addTearDown(container.dispose);
        await container
            .read(exploreRemoteSearchProvider.notifier)
            .search(
              keyword: '原神',
              source: 'netease',
              type: ExploreSearchType.song,
            );
        expect(calls, 1);
        expect(gd.searchCalls, code == 404 ? 1 : 0);
        expect(
          container.read(exploreRemoteSearchProvider).error,
          code == 404 ? isNull : isNotNull,
        );
      },
    );
  }

  test(
    'artist search filters credits and paginates using the raw page',
    () async {
      final client = _MockGdMusicApiClient();
      when(
        () => client.searchSongs(
          keyword: 'Adele',
          source: 'joox',
          count: 30,
          page: 1,
        ),
      ).thenAnswer(
        (_) async => [
          for (var i = 0; i < exploreRemotePageSize; i++)
            Song(
              id: '$i',
              title: 'Adele',
              artist: 'Other',
              previewSource: 'joox',
            ),
        ],
      );
      when(
        () => client.searchSongs(
          keyword: 'Adele',
          source: 'joox',
          count: 30,
          page: 2,
        ),
      ).thenAnswer(
        (_) async => [
          Song(
            id: 'duet',
            title: 'Duet',
            artist: 'Guest / ADELE',
            previewSource: 'joox',
          ),
          Song(
            id: 'foreign',
            title: 'Track',
            artist: 'Adele',
            previewSource: 'netease',
          ),
        ],
      );
      final container = _container(client: client);
      addTearDown(container.dispose);
      final notifier = container.read(exploreRemoteSearchProvider.notifier);

      await notifier.search(
        keyword: ' Adele ',
        source: 'joox',
        type: ExploreSearchType.artist,
      );
      expect(container.read(exploreRemoteSearchProvider).songs, isEmpty);
      expect(container.read(exploreRemoteSearchProvider).hasMore, isTrue);
      expect(container.read(exploreRemoteSearchProvider).error, isNull);
      await notifier.loadNextPage();
      final state = container.read(exploreRemoteSearchProvider);
      expect(state.songs.single.id, 'duet');
      expect(state.hasMore, isFalse);
    },
  );

  test(
    'native album lookup returns its complete tracklist in the selected source',
    () async {
      final client = _MockGdMusicApiClient();
      when(
        () => client.searchSongs(
          keyword: '19',
          source: 'netease_album',
          count: 30,
          page: 1,
        ),
      ).thenAnswer(
        (_) async => [
          for (var i = 0; i <= exploreRemotePageSize; i++)
            Song(
              id: '$i',
              title: 'Track $i',
              album: '19',
              previewSource: 'netease',
            ),
        ],
      );
      final container = _container(client: client);
      addTearDown(container.dispose);
      await container
          .read(exploreRemoteSearchProvider.notifier)
          .search(
            keyword: '19',
            source: 'netease',
            type: ExploreSearchType.album,
          );
      final state = container.read(exploreRemoteSearchProvider);
      expect(state.songs.length, exploreRemotePageSize + 1);
      expect(state.source, 'netease');
      expect(state.hasMore, isFalse);
    },
  );

  test(
    'album lookup falls back to matching catalog metadata on the same source',
    () async {
      final client = _MockGdMusicApiClient();
      when(
        () => client.searchSongs(
          keyword: 'Blue',
          source: 'kuwo_album',
          count: 30,
          page: 1,
        ),
      ).thenAnswer(
        (_) async => [
          Song(
            id: 'wrong',
            title: 'Blue',
            album: 'Blue',
            previewSource: 'netease',
          ),
        ],
      );
      when(
        () => client.searchSongs(
          keyword: 'Blue',
          source: 'kuwo',
          count: 30,
          page: 1,
        ),
      ).thenAnswer(
        (_) async => [
          Song(
            id: 'album',
            title: 'A Case of You',
            album: 'Blue',
            previewSource: 'kuwo',
          ),
          Song(
            id: 'name',
            title: 'Blue',
            album: 'Other',
            previewSource: 'kuwo',
          ),
        ],
      );
      final container = _container(client: client);
      addTearDown(container.dispose);
      await container
          .read(exploreRemoteSearchProvider.notifier)
          .search(
            keyword: 'Blue',
            source: 'kuwo',
            type: ExploreSearchType.album,
          );
      final state = container.read(exploreRemoteSearchProvider);
      expect(state.songs.single.id, 'album');
      expect(state.hasMore, isFalse);
    },
  );

  test('late external responses cannot replace a newer query', () async {
    final client = _MockGdMusicApiClient();
    final previous = Completer<List<Song>>();
    when(
      () => client.searchSongs(
        keyword: '旧查询',
        source: 'netease',
        count: 30,
        page: 1,
      ),
    ).thenAnswer((_) => previous.future);
    when(
      () => client.searchSongs(
        keyword: '新查询',
        source: 'kuwo',
        count: 30,
        page: 1,
      ),
    ).thenAnswer((_) async => [Song(id: 'new', title: '当前结果')]);
    final container = _container(
      client: client,
      retryTimeout: const Duration(seconds: 1),
      retryDelay: Duration.zero,
    );
    addTearDown(container.dispose);
    final notifier = container.read(exploreRemoteSearchProvider.notifier);
    final oldRequest = notifier.search(
      keyword: '旧查询',
      source: 'netease',
      type: ExploreSearchType.song,
    );
    await notifier.search(
      keyword: '新查询',
      source: 'kuwo',
      type: ExploreSearchType.song,
    );
    previous.complete([Song(id: 'old', title: '过期结果')]);
    await oldRequest;
    final state = container.read(exploreRemoteSearchProvider);
    expect(state.songs.single.id, 'new');
    expect(state.query, '新查询');
    expect(state.source, 'kuwo');
  });

  test(
    'empty GD Studio results are retried until a non-empty page arrives',
    () async {
      final client = _SequencedGdMusicApiClient(<List<Song>>[
        const <Song>[],
        const <Song>[],
        <Song>[_previewSong()],
      ]);
      final container = _container(
        client: client,
        retryTimeout: const Duration(milliseconds: 200),
        retryDelay: const Duration(milliseconds: 1),
      );
      addTearDown(container.dispose);

      final errors = <String>[];
      container.listen(exploreRemoteSearchProvider, (_, state) {
        if (state.error case final message?) errors.add(message);
      });
      await container
          .read(exploreRemoteSearchProvider.notifier)
          .search(
            keyword: '空结果重试',
            source: 'netease',
            type: ExploreSearchType.song,
          );

      final state = container.read(exploreRemoteSearchProvider);
      expect(client.searchCalls, 3);
      expect(errors, isEmpty);
      expect(state.songs, hasLength(1));
      expect(state.error, isNull);
      expect(state.isLoading, isFalse);
    },
  );

  test(
    'persistent empty GD Studio results fail only after the retry timeout',
    () async {
      final client = _SequencedGdMusicApiClient(const <List<Song>>[]);
      final container = _container(
        client: client,
        retryTimeout: const Duration(milliseconds: 35),
        retryDelay: const Duration(milliseconds: 5),
      );
      addTearDown(container.dispose);

      final stopwatch = Stopwatch()..start();
      await container
          .read(exploreRemoteSearchProvider.notifier)
          .search(
            keyword: '持续空结果',
            source: 'netease',
            type: ExploreSearchType.song,
          );
      stopwatch.stop();

      final state = container.read(exploreRemoteSearchProvider);
      expect(client.searchCalls, greaterThan(1));
      expect(
        stopwatch.elapsed,
        greaterThanOrEqualTo(const Duration(milliseconds: 30)),
      );
      expect(state.songs, isEmpty);
      expect(state.isLoading, isFalse);
      expect(state.error, contains('持续返回空结果'));
    },
  );
}

ProviderContainer _container({
  required GdMusicApiClient client,
  EmbedServiceConfig embedConfig = const EmbedServiceConfig(),
  EmbedServiceClient? embed,
  Duration retryTimeout = const Duration(seconds: 1),
  Duration retryDelay = const Duration(milliseconds: 5),
}) {
  final container = ProviderContainer(
    overrides: <Override>[
      activeEmbedServiceConfigProvider.overrideWithValue(embedConfig),
      if (embed != null) embedServiceClientProvider.overrideWithValue(embed),
      gdMusicApiClientProvider.overrideWithValue(client),
      exploreRemoteSearchProvider.overrideWith(
        (ref) => ExploreRemoteSearchNotifier(
          ref,
          retryTimeout: retryTimeout,
          initialRetryDelay: retryDelay,
        ),
      ),
    ],
  );
  container.listen<ExploreRemoteState>(
    exploreRemoteSearchProvider,
    (_, _) {},
    fireImmediately: true,
  );
  return container;
}

class _SequencedGdMusicApiClient extends GdMusicApiClient {
  _SequencedGdMusicApiClient(List<List<Song>> responses)
    : _responses = Queue<List<Song>>.of(responses);

  final Queue<List<Song>> _responses;
  int searchCalls = 0;

  @override
  Future<List<Song>> searchSongs({
    required String keyword,
    String source = 'netease',
    int count = 20,
    int page = 1,
  }) async {
    searchCalls += 1;
    return _responses.isEmpty ? const <Song>[] : _responses.removeFirst();
  }
}

Song _previewSong() {
  return Song(
    id: 'gd_netease_track-1',
    title: '重试成功',
    artist: '测试歌手',
    isPreview: true,
    previewSource: 'netease',
    previewTrackId: 'track-1',
  );
}
