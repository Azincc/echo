import 'dart:async';

import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/album.dart';
import 'package:echoes/data/models/artist.dart';
import 'package:echoes/data/models/embed_service_config.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/playlist.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/repositories/music_repository.dart';
import 'package:echoes/data/sources/remote/gd_music_api_client.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:echoes/features/discover/pages/search_page.dart';
import 'package:echoes/features/library/pages/album_detail_page.dart';
import 'package:echoes/features/library/pages/artist_detail_page.dart';
import 'package:echoes/features/library/widgets/library_collection_components.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/gd_music_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/offline_download_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:echoes/providers/playlist_provider.dart';
import 'package:echoes/widgets/song_list_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mocks.dart';
import '../player/test_player_notifier.dart';

typedef _SearchHandler = Future<SearchResult> Function(Ref ref, String query);

// The netease provider first asks Embed. Route this fixture through the GD
// fallback, rather than leaking a real HTTP call into a widget test.
class _NoExternalTracks extends Fake implements EmbedServiceClient {
  @override
  Future<({List<Song> songs, bool hasMore})?> searchExternalTracks({
    required EmbedServiceConfig config,
    required String query,
    required String source,
    required int page,
    required int limit,
    bool album = false,
  }) async => null;
}

class _MockExternalMusicClient extends Mock implements GdMusicApiClient {}

const _configuredEmbed = EmbedServiceConfig(
  enabled: true,
  baseUrl: 'https://embed.example.test',
  apiKey: 'test-key',
);

void main() {
  // At large text sizes the pinned filters also scroll horizontally.
  final resultsScrollable = find.descendant(
    of: find.byKey(const ValueKey<String>('search_results_list')),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  final songs = <Song>[
    Song(
      id: 'song-1',
      title: '晨光序曲',
      artist: '远山乐队',
      album: '清晨航线',
      duration: 204,
    ),
    Song(
      id: 'song-2',
      title: '第二首有很长标题用于验证移动端大字体布局',
      artist: '歌手乙与城市室内乐团',
      album: '夜航',
      duration: 201,
    ),
  ];
  final album = Album(
    id: 'album-1',
    name: '夜航与一张标题很长的现场专辑',
    artist: '歌手乙与城市室内乐团',
    songCount: 12,
    duration: 2840,
  );
  final artist = Artist(id: 'artist-1', name: '歌手乙与城市室内乐团', albumCount: 2);

  SearchResult result({
    List<Song> resultSongs = const <Song>[],
    List<Album> albums = const <Album>[],
    List<Artist> artists = const <Artist>[],
  }) => SearchResult(songs: resultSongs, albums: albums, artists: artists);

  testWidgets(
    'playlist-only results are searchable and completed queries can be removed',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _pumpSearchPage(
        tester,
        player: _RecordingPlayerNotifier(PlayerState()),
        library: MusicLibrary(
          id: 'lib-a',
          name: '库 A',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
        onSearch: (_, query) async => result(),
        extraOverrides: [
          playlistsProvider.overrideWith(
            (ref) async => [
              Playlist(id: 'p1', name: '晨光', songCount: 2, duration: 220),
            ],
          ),
        ],
      );
      await tester.enterText(find.byType(TextField), '晨');
      await tester.pump(const Duration(milliseconds: 500));
      await _submitQuery(tester, '晨光');
      await tester.pumpAndSettle();
      expect(find.text('最佳匹配'), findsOneWidget);
      expect(find.text('歌单 · 2 首'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('清空搜索'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('搜索 晨光'), findsOneWidget);
      expect(find.bySemanticsLabel('搜索 晨'), findsNothing);
      await tester.tap(find.bySemanticsLabel('删除搜索记录 晨光'));
      await tester.pumpAndSettle();
      expect(find.text('搜索你的音乐库'), findsOneWidget);
    },
  );

  testWidgets('focuses initially, ignores blank and duplicate submissions', (
    tester,
  ) async {
    final queries = <String>[];
    final player = _RecordingPlayerNotifier(PlayerState());
    await _pumpSearchPage(
      tester,
      player: player,
      onSearch: (ref, query) async {
        queries.add(query);
        return result();
      },
    );

    final textField = find.byType(TextField);
    expect(find.text('搜索你的音乐库'), findsOneWidget);
    expect(tester.widget<TextField>(textField).focusNode!.hasFocus, isTrue);

    await tester.enterText(textField, '   ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();

    expect(queries, isEmpty);
    expect(tester.widget<TextField>(textField).focusNode!.hasFocus, isFalse);
    expect(find.text('搜索你的音乐库'), findsOneWidget);

    await tester.tap(textField);
    await tester.pump();
    await tester.enterText(textField, '晨光');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump();

    expect(queries, <String>['晨光']);
    expect(find.text('没有找到相关结果'), findsOneWidget);
    expect(tester.widget<TextField>(textField).focusNode!.hasFocus, isFalse);

    await tester.tap(textField);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump(const Duration(milliseconds: 600));
    expect(queries, <String>['晨光']);

    await tester.tap(find.bySemanticsLabel('清空搜索'));
    await tester.pump();

    expect(find.text('搜索你的音乐库'), findsOneWidget);
    expect(tester.widget<TextField>(textField).controller!.text, isEmpty);
    expect(tester.widget<TextField>(textField).focusNode!.hasFocus, isTrue);
  });

  testWidgets('debounces typing while the search action submits immediately', (
    tester,
  ) async {
    final queries = <String>[];
    await _pumpSearchPage(
      tester,
      player: _RecordingPlayerNotifier(PlayerState()),
      onSearch: (ref, query) async {
        queries.add(query);
        return result();
      },
    );

    final textField = find.byType(TextField);
    await tester.enterText(textField, '晨');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(textField, '晨光');
    await tester.pump(const Duration(milliseconds: 499));
    expect(queries, isEmpty);

    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(queries, <String>['晨光']);

    await tester.enterText(textField, '晨光现场');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(queries, <String>['晨光', '晨光现场']);
    expect(tester.widget<TextField>(textField).focusNode!.hasFocus, isFalse);

    await tester.pump(const Duration(milliseconds: 600));
    expect(queries, <String>['晨光', '晨光现场']);
  });

  testWidgets(
    'a direct exploration link uses library search when Embed is disabled',
    (tester) async {
      final external = _MockExternalMusicClient();
      await _pumpSearchPage(
        tester,
        explore: true,
        player: _RecordingPlayerNotifier(PlayerState()),
        onSearch: (_, query) async => result(resultSongs: [songs.first]),
        extraOverrides: [
          activeEmbedServiceConfigProvider.overrideWithValue(
            _configuredEmbed.copyWith(enabled: false),
          ),
          gdMusicApiClientProvider.overrideWithValue(external),
        ],
      );

      expect(find.text('搜索你的音乐库'), findsOneWidget);
      expect(find.bySemanticsLabel('外部探索'), findsNothing);
      await _submitQuery(tester, '晨光');
      expect(find.text(songs.first.title), findsOneWidget);
      verifyZeroInteractions(external);
    },
  );

  testWidgets('closing Embed while exploring restores the library results', (
    tester,
  ) async {
    final config = StateProvider((_) => _configuredEmbed);
    final external = _MockExternalMusicClient();
    final pending = Completer<List<Song>>();
    when(
      () => external.searchSongs(
        keyword: '晨光',
        source: 'netease',
        count: 30,
        page: 1,
      ),
    ).thenAnswer((_) => pending.future);
    await _pumpSearchPage(
      tester,
      player: _RecordingPlayerNotifier(PlayerState()),
      onSearch: (_, query) async => result(resultSongs: [songs.first]),
      extraOverrides: [
        activeEmbedServiceConfigProvider.overrideWith(
          (ref) => ref.watch(config),
        ),
        gdMusicApiClientProvider.overrideWithValue(external),
      ],
    );
    await _submitQuery(tester, '晨光');
    await tester.tap(find.bySemanticsLabel('外部探索'));
    await tester.pump();
    expect(find.bySemanticsLabel('返回本库'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SearchPage)),
      listen: false,
    );
    container.read(config.notifier).state = _configuredEmbed.copyWith(
      enabled: false,
    );
    await tester.pump();
    pending.complete([Song(id: 'external-id', title: '迟到的外部结果')]);
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('外部探索'), findsNothing);
    expect(find.bySemanticsLabel('返回本库'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '晨光',
    );
    expect(find.text(songs.first.title), findsOneWidget);
    expect(find.text('迟到的外部结果'), findsNothing);
    container.read(config.notifier).state = _configuredEmbed;
    await tester.pump();
    expect(find.bySemanticsLabel('外部探索'), findsOneWidget);
    expect(find.bySemanticsLabel('返回本库'), findsNothing);
  });

  testWidgets(
    'a library hit can play inside external search while the remote request is pending',
    (tester) async {
      final external = _MockExternalMusicClient();
      final pending = Completer<List<Song>>();
      final library = Completer<SearchResult>();
      final player = _RecordingPlayerNotifier(PlayerState());
      when(
        () => external.searchSongs(
          keyword: '晨光',
          source: 'netease',
          count: 30,
          page: 1,
        ),
      ).thenAnswer((_) => pending.future);
      final queries = <String>[];
      await _pumpSearchPage(
        tester,
        player: player,
        size: const Size(360, 600),
        onSearch: (_, query) async {
          queries.add(query);
          return library.future;
        },
        extraOverrides: [
          activeEmbedServiceConfigProvider.overrideWithValue(_configuredEmbed),
          gdMusicApiClientProvider.overrideWithValue(external),
        ],
      );
      await _submitQuery(tester, '晨光');
      verifyZeroInteractions(external);
      await tester.tap(find.bySemanticsLabel('外部探索'));
      await tester.pump();
      await tester.pump();
      verify(
        () => external.searchSongs(
          keyword: '晨光',
          source: 'netease',
          count: 30,
          page: 1,
        ),
      ).called(1);
      expect(find.byType(EchoSkeleton), findsWidgets);
      library.complete(result(resultSongs: songs));
      await tester.pump();
      await tester.pump();
      expect(pending.isCompleted, isFalse);
      expect(find.text(songs.first.title), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('播放本库歌曲，晨光序曲，远山乐队'));
      await tester.pump();
      expect(player.playedQueues.single, songs);
      expect(player.startIndices.single, 0);
      expect(find.bySemanticsLabel('返回本库'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('返回本库'));
      await tester.pump();
      expect(find.text(songs.first.title), findsOneWidget);
      expect(queries, ['晨光']);
      pending.complete([Song(id: 'external-id', title: '外部迟到的结果')]);
      await tester.pumpAndSettle();
      expect(find.text('外部迟到的结果'), findsNothing);
    },
  );

  testWidgets('a new draft hides committed results until it is searched', (
    tester,
  ) async {
    final queries = <String>[];
    await _pumpSearchPage(
      tester,
      player: _RecordingPlayerNotifier(PlayerState()),
      onSearch: (ref, query) async {
        queries.add(query);
        return query == '晨光'
            ? result(resultSongs: <Song>[songs.first])
            : result();
      },
    );

    await _submitQuery(tester, '晨光');
    await tester.pump();
    expect(find.text(songs.first.title), findsOneWidget);

    final textField = find.byType(TextField);
    await tester.tap(textField);
    await tester.enterText(textField, '夜航');
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('search_draft')), findsOneWidget);
    expect(find.bySemanticsLabel('正在搜索“夜航”'), findsNothing);
    expect(
      tester.widget<EchoTextField>(find.byType(EchoTextField)).helperText,
      isNull,
    );
    expect(
      find.ancestor(of: textField, matching: find.byType(EchoGlassSurface)),
      findsOneWidget,
    );
    expect(find.text(songs.first.title), findsNothing);
    expect(queries, <String>['晨光']);

    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(queries, <String>['晨光', '夜航']);
    expect(find.text('没有找到相关结果'), findsOneWidget);
  });

  testWidgets(
    'shows a mixed loading skeleton and a query-specific empty state',
    (tester) async {
      final completer = Completer<SearchResult>();
      await _pumpSearchPage(
        tester,
        player: _RecordingPlayerNotifier(PlayerState()),
        onSearch: (ref, query) => completer.future,
      );

      await _submitQuery(tester, '不存在');

      expect(
        find.byKey(const ValueKey<String>('search_results_loading')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('正在搜索“不存在”'), findsOneWidget);
      final skeletons = tester.widgetList<EchoSkeleton>(
        find.byType(EchoSkeleton),
      );
      expect(
        skeletons.any(
          (skeleton) => skeleton.width == 72 && skeleton.height == 72,
        ),
        isTrue,
      );
      expect(
        skeletons.any(
          (skeleton) => skeleton.width == 56 && skeleton.height == 56,
        ),
        isTrue,
      );
      expect(
        skeletons.any(
          (skeleton) => skeleton.width == 48 && skeleton.height == 48,
        ),
        isTrue,
      );

      completer.complete(result());
      await tester.pump();
      await tester.pump();

      expect(find.text('没有找到相关结果'), findsOneWidget);
      expect(find.textContaining('“不存在”没有匹配'), findsOneWidget);
      final emptyStatus = tester.getSemantics(
        find.byKey(const ValueKey<String>('search_results_empty')),
      );
      expect(emptyStatus.flagsCollection.isLiveRegion, isTrue);
    },
  );

  testWidgets('shows a retryable error state and retries the active query', (
    tester,
  ) async {
    var attempts = 0;
    await _pumpSearchPage(
      tester,
      player: _RecordingPlayerNotifier(PlayerState()),
      onSearch: (ref, query) async {
        attempts += 1;
        await Future<void>.delayed(Duration.zero);
        ref.read(searchLoadFailedProvider(query).notifier).state =
            attempts == 1;
        return result();
      },
    );

    await _submitQuery(tester, '夜航');
    await tester.pumpAndSettle();

    expect(find.text('搜索失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(attempts, 1);
    final errorStatus = tester.getSemantics(
      find.byKey(const ValueKey<String>('search_results_error')),
    );
    expect(errorStatus.flagsCollection.isLiveRegion, isTrue);

    await tester.tap(find.text('重试'));
    // Flush the invalidation and the asynchronous retry independently. The
    // reduced-motion loading state does not keep a frame ticker running.
    await tester.pump();
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('没有找到相关结果'), findsOneWidget);
  });

  testWidgets('uses distinct shared media rows without dividers at 200% text', (
    tester,
  ) async {
    final fullResult = result(
      resultSongs: songs,
      albums: <Album>[album],
      artists: <Artist>[artist],
    );
    await _pumpSearchPage(
      tester,
      size: const Size(320, 900),
      textScale: 2,
      player: _RecordingPlayerNotifier(
        PlayerState(
          currentSong: songs[1],
          queue: <Song>[songs[1]],
          currentIndex: 0,
          isPlaying: true,
        ),
      ),
      onSearch: (ref, query) async => fullResult,
    );

    await _submitQuery(tester, '夜航');
    await tester.pump();

    expect(find.byType(EchoSongRow), findsNWidgets(2));
    expect(find.byType(EchoDivider), findsNothing);
    final resultSummary = tester.getSemantics(
      find.byKey(const ValueKey<String>('search_results_summary')),
    );
    expect(resultSummary.flagsCollection.isLiveRegion, isTrue);
    expect(find.text('找到 4 项结果'), findsOneWidget);
    expect(tester.widget<Text>(find.text(songs[1].title)).maxLines, isNull);
    expect(
      find.byKey(const ValueKey<String>('search_section_songs')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('正在播放.*第二首.*歌手乙')), findsOneWidget);
    final filters = find.descendant(
      of: find.byKey(const ValueKey<String>('search_results_list')),
      matching: find.byType(EchoSegments),
    );
    final filtersTop = tester.getTopLeft(filters).dy;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('search_section_albums')),
      220,
      scrollable: resultsScrollable,
    );
    await tester.pump();
    expect(find.byType(EchoAlbumRow), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byType(EchoArtistRow),
      280,
      scrollable: resultsScrollable,
    );
    await tester.pump();
    expect(find.byType(EchoArtistRow), findsOneWidget);
    expect(tester.getTopLeft(filters).dy, filtersTop);
    expect(
      find.byKey(const ValueKey<String>('search_section_artists')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(EchoArtistRow),
        matching: find.byType(ClipOval),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('final search result clears the compact bottom overlay', (
    tester,
  ) async {
    const bottomObstruction = 176.0;
    final resultSongs = List<Song>.generate(
      14,
      (index) => Song(
        id: 'overlay-song-$index',
        title: '遮挡回归歌曲 ${index + 1}',
        artist: '移动端测试歌手',
        duration: 180 + index,
      ),
    );
    final finalArtist = Artist(
      id: 'overlay-artist',
      name: '最后一位歌手',
      albumCount: 3,
    );

    await _pumpSearchPage(
      tester,
      size: const Size(390, 760),
      bottomObstruction: bottomObstruction,
      player: _RecordingPlayerNotifier(PlayerState()),
      onSearch: (ref, query) async =>
          result(resultSongs: resultSongs, artists: <Artist>[finalArtist]),
    );

    await _submitQuery(tester, '遮挡回归');
    await tester.pumpAndSettle();

    final resultsList = find.byKey(
      const ValueKey<String>('search_results_list'),
    );
    await tester.fling(resultsList, const Offset(0, -5000), 10000);
    await tester.pumpAndSettle();

    final artistRow = find.bySemanticsLabel('歌手 最后一位歌手，3 张专辑');
    final overlay = find.byKey(
      const ValueKey<String>('test-compact-bottom-overlay'),
    );
    expect(artistRow, findsOneWidget);
    expect(overlay, findsOneWidget);
    expect(
      tester.getBottomLeft(artistRow).dy,
      lessThanOrEqualTo(tester.getTopLeft(overlay).dy),
    );

    await tester.tap(artistRow);
    await tester.pumpAndSettle();
    expect(find.byType(ArtistDetailPage), findsOneWidget);
  });

  testWidgets(
    'pages categories independently, plays song 31 and ignores a stale page',
    (tester) async {
      final api = MockSubsonicApiClient();
      final pendingArtists = Completer<Map<String, dynamic>>();
      final requests = <Map<String, dynamic>>[];
      when(
        () => api.get(
          '/rest/search3',
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer((invocation) async {
        final params =
            invocation.namedArguments[#queryParameters] as Map<String, dynamic>;
        requests.add(params);
        if (params.containsKey('artistOffset')) return pendingArtists.future;
        return {
          'searchResult3': {
            'song': [
              {'id': 's31', 'title': '第31首'},
            ],
          },
        };
      });
      final player = _RecordingPlayerNotifier(PlayerState());
      await _pumpSearchPage(
        tester,
        player: player,
        extraOverrides: [
          musicRepositoryProvider.overrideWithValue(MusicRepository(api)),
          ensureActiveAddressProvider.overrideWithValue(
            () async => const ServerAddress(
              id: 'server',
              libraryId: 'lib',
              label: 'Test',
              url: 'https://example.test',
              priority: 0,
            ),
          ),
        ],
        onSearch: (ref, query) async => query == '原查询'
            ? result(
                resultSongs: List.generate(
                  30,
                  (i) => Song(id: 's$i', title: '原歌曲$i'),
                ),
                artists: List.generate(
                  10,
                  (i) => Artist(id: 'a$i', name: '歌手$i'),
                ),
              )
            : result(resultSongs: [songs.first]),
      );
      await _submitQuery(tester, '原查询');
      final scrollable = resultsScrollable;
      expect(find.text('原歌曲3'), findsNothing);
      await tester.tap(find.bySemanticsLabel('搜索分类：歌曲'));
      await tester.pumpAndSettle();
      final moreSongs = find.text('查看更多歌曲');
      await tester.scrollUntilVisible(moreSongs, 500, scrollable: scrollable);
      await tester.tap(moreSongs);
      await tester.pumpAndSettle();
      final nextSong = find.text('第31首');
      await tester.scrollUntilVisible(nextSong, 200, scrollable: scrollable);
      await tester.tap(nextSong);
      expect(player.playedQueues.single.last.id, 's31');
      expect(player.startIndices.single, 30);
      expect(moreSongs, findsNothing);

      await tester.tap(find.bySemanticsLabel('搜索分类：歌手'));
      await tester.pumpAndSettle();
      final moreArtists = find.text('查看更多歌手');
      await tester.scrollUntilVisible(moreArtists, 500, scrollable: scrollable);
      await tester.tap(moreArtists);
      await tester.pump();
      expect(requests, [
        {
          'query': '原查询',
          'songCount': '30',
          'albumCount': '0',
          'artistCount': '0',
          'songOffset': '30',
        },
        {
          'query': '原查询',
          'songCount': '0',
          'albumCount': '0',
          'artistCount': '10',
          'artistOffset': '10',
        },
      ]);
      await _submitQuery(tester, '新查询');
      pendingArtists.complete({
        'searchResult3': {
          'artist': [
            {'id': 'late', 'name': '过期歌手'},
          ],
        },
      });
      await tester.pumpAndSettle();
      expect(find.text('过期歌手'), findsNothing);
      expect(find.text('找到 1 项结果'), findsOneWidget);
      expect(find.text(songs.first.title), findsOneWidget);
    },
  );

  testWidgets('plays the selected song and opens album and artist routes', (
    tester,
  ) async {
    final player = _RecordingPlayerNotifier(PlayerState());
    await _pumpSearchPage(
      tester,
      player: player,
      onSearch: (ref, query) async => result(
        resultSongs: songs,
        albums: <Album>[album],
        artists: <Artist>[artist],
      ),
    );

    await _submitQuery(tester, '夜航');
    await tester.pump();

    await tester.tap(
      find.bySemanticsLabel('第二首有很长标题用于验证移动端大字体布局，歌手乙与城市室内乐团，03:21'),
    );
    await tester.pump();
    expect(player.playedQueues.single, songs);
    expect(player.startIndices.single, 1);

    final albumRow = find.bySemanticsLabel('专辑 夜航与一张标题很长的现场专辑，歌手乙与城市室内乐团');
    await tester.ensureVisible(albumRow);
    await tester.longPress(albumRow);
    await tester.pumpAndSettle();
    expect(find.text('收藏专辑'), findsOneWidget);
    expect(find.byType(AlbumDetailPage), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(albumRow);
    await tester.pumpAndSettle();
    expect(find.byType(AlbumDetailPage), findsOneWidget);

    Navigator.of(tester.element(find.byType(AlbumDetailPage))).pop();
    await tester.pumpAndSettle();

    final artistRow = find.bySemanticsLabel('歌手 歌手乙与城市室内乐团，2 张专辑');
    await tester.ensureVisible(artistRow);
    await tester.tap(artistRow);
    await tester.pumpAndSettle();
    expect(find.byType(ArtistDetailPage), findsOneWidget);
  });

  testWidgets(
    'search editor and autofocus wait until EchoPageRoute entrance settles',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final player = _RecordingPlayerNotifier(PlayerState());

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            activeLibraryProvider.overrideWithValue(null),
            embedServiceClientProvider.overrideWithValue(_NoExternalTracks()),
            offlineDownloadJobsProvider.overrideWith(
              (_) => const Stream.empty(),
            ),
            searchProvider.overrideWith((ref, query) async => result()),
            playerProvider.overrideWith((ref) => player),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (host) => TextButton(
                  onPressed: () {
                    Navigator.of(host).push(
                      EchoPageRoute<void>(
                        context: host,
                        builder: (_) => const SearchPage(),
                      ),
                    );
                  },
                  child: const Text('去搜索'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('去搜索'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));

      expect(find.byType(SearchPage), findsOneWidget);
      expect(find.text('歌曲、专辑、歌手或歌单'), findsOneWidget);
      expect(find.byType(EditableText), findsNothing);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      expect(find.byType(EditableText), findsOneWidget);
      final editable = tester.widget<EditableText>(find.byType(EditableText));
      expect(editable.focusNode.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _pumpSearchPage(
  WidgetTester tester, {
  required _SearchHandler onSearch,
  required _RecordingPlayerNotifier player,
  Size size = const Size(430, 900),
  double textScale = 1,
  double bottomObstruction = 0,
  bool explore = false,
  MusicLibrary? library,
  List<Override> extraOverrides = const [],
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final page = EchoShellObstructionScope(
    bottom: bottomObstruction,
    child: SearchPage(explore: explore),
  );
  final home = bottomObstruction == 0
      ? page
      : Stack(
          fit: StackFit.expand,
          children: <Widget>[
            page,
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: bottomObstruction,
              child: const AbsorbPointer(
                child: ColoredBox(
                  key: ValueKey<String>('test-compact-bottom-overlay'),
                  color: Color(0x33000000),
                ),
              ),
            ),
          ],
        );

  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeLibraryProvider.overrideWithValue(library),
        embedServiceClientProvider.overrideWithValue(_NoExternalTracks()),
        offlineDownloadJobsProvider.overrideWith((_) => const Stream.empty()),
        searchProvider.overrideWith((ref, query) => onSearch(ref, query)),
        playerProvider.overrideWith((ref) => player),
        ...extraOverrides,
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
          );
        },
        home: home,
      ),
    ),
  );
  await tester.pump();
}

Future<void> _submitQuery(WidgetTester tester, String query) async {
  final textField = find.byType(TextField);
  await tester.enterText(textField, query);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pump();
  await tester.pump();
}

class _RecordingPlayerNotifier extends TestPlayerNotifier {
  _RecordingPlayerNotifier(super.state);

  final List<List<Song>> playedQueues = <List<Song>>[];
  final List<int> startIndices = <int>[];

  @override
  Future<void> playQueue(
    List<Song> songs, {
    int startIndex = 0,
    bool albumQueue = false,
    String? sourceLabel,
  }) async {
    playedQueues.add(List<Song>.unmodifiable(songs));
    startIndices.add(startIndex);
  }
}
