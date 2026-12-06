import 'dart:async';

import 'package:dio/dio.dart';
import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/core/services/offline_download_service.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/embed_service_config.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:echoes/features/discover/pages/search_page.dart';
import 'package:echoes/features/explore/widgets/explore_widgets.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/explore_charts_provider.dart';
import 'package:echoes/providers/explore_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/offline_download_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/mocks.dart';
import '../player/test_player_notifier.dart';

const _configuredEmbed = EmbedServiceConfig(
  enabled: true,
  baseUrl: 'https://embed.example.test',
  apiKey: 'test-key',
);

void main() {
  testWidgets(
    'searches NetEase playlists and submits individual and full downloads',
    (tester) async {
      const playlist = {
        'id': '456',
        'name': '游戏原声歌单',
        'creator': '测试用户',
        'track_count': 2,
      };
      final albumTracks = [
        {'id': '101', 'title': '曲目甲', 'artist': '乐手甲', 'album': '游戏原声'},
        {'id': '102', 'title': '曲目乙', 'artist': '乐手乙', 'album': '游戏原声'},
      ];
      final submissions = <Map<String, dynamic>>[];
      var statusChecks = 0;
      var importing = false;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              Object body;
              switch (request.uri.path) {
                case '/v1/external-playlists':
                  expect(request.queryParameters['query'], '游戏原声');
                  body = {
                    'playlists': [playlist],
                    'has_more': false,
                  };
                case '/v1/external-playlists/456':
                  body = {...playlist, 'tracks': albumTracks};
                case '/v1/playlist-imports/456':
                  if (request.method == 'POST') {
                    submissions.add(Map<String, dynamic>.from(request.data));
                    importing = true;
                  } else {
                    statusChecks++;
                  }
                  body = {
                    'import': importing
                        ? {'status': 'running', 'total': 2, 'added': 0}
                        : null,
                  };
                case '/v1/jobs':
                  if (request.method == 'POST') {
                    submissions.add(Map<String, dynamic>.from(request.data));
                    body = {'job_id': 'download-101'};
                  } else {
                    body = {'jobs': [], 'total': 0, 'has_more': false};
                  }
                default:
                  throw StateError('Unexpected request ${request.uri}');
              }
              handler.resolve(
                Response(requestOptions: request, data: body, statusCode: 200),
              );
            },
          ),
        );
      addTearDown(dio.close);
      final connectivity = ConnectivityMonitor(AddressPool(Dio()));
      addTearDown(connectivity.stop);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            libraryRepositoryProvider.overrideWithValue(EmptyLibraryRepository()),
            connectivityMonitorProvider.overrideWithValue(connectivity),
            activeEmbedServiceConfigProvider.overrideWithValue(
              _configuredEmbed,
            ),
            embedServiceClientProvider.overrideWithValue(
              EmbedServiceClient(dio),
            ),
            musicRepositoryProvider.overrideWithValue(null),
            playerProvider.overrideWith(
              (_) => TestPlayerNotifier(PlayerState()),
            ),
            exploreRemoteSourceProvider.overrideWith((_) => 'netease'),
            exploreSearchTypeProvider.overrideWith(
              (_) => ExploreSearchType.playlist,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const SearchPage(explore: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '游戏原声');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.text('游戏原声歌单'));
      await tester.pumpAndSettle();
      expect(find.text('曲目甲'), findsOneWidget);
      expect(find.text('曲目乙'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('离线下载 曲目甲'));
      await tester.pumpAndSettle();
      expect(submissions.single['idempotency_key'], 'netease:101:default');

      await tester.tap(find.text('整单离线并加入歌单'));
      await tester.pumpAndSettle();
      expect(submissions.last, {
        'library_id': 'default',
        'retry_failed': false,
      });
      expect(find.text('已加入 0 / 2 首 · 正在导入'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(statusChecks, 2);
      Navigator.of(tester.element(find.text('曲目甲'))).pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      expect(statusChecks, 2);
    },
  );

  testWidgets('chart and metadata shortcuts search the selected source', (
    tester,
  ) async {
    final song = Song(
      id: 'preview',
      title: '榜单歌曲',
      artist: '甲 / 乙',
      album: '乙',
      isPreview: true,
    );
    final connectivity = ConnectivityMonitor(AddressPool(Dio()));
    addTearDown(connectivity.stop);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(EmptyLibraryRepository()),
          connectivityMonitorProvider.overrideWithValue(connectivity),
          activeEmbedServiceConfigProvider.overrideWithValue(_configuredEmbed),
          musicRepositoryProvider.overrideWithValue(null),
          playerProvider.overrideWith((_) => TestPlayerNotifier(PlayerState())),
          exploreRemoteSourceProvider.overrideWith((_) => 'joox'),
          exploreSearchTypeProvider.overrideWith(
            (_) => ExploreSearchType.album,
          ),
          exploreChartSongsProvider.overrideWith(
            (_, chart) async => [
              (rank: 1, title: '${chart.label}榜首', artist: '甲'),
            ],
          ),
          exploreRemoteSearchProvider.overrideWith(
            (ref) => _StaticExploreRemoteSearchNotifier(
              ref,
              ExploreRemoteState(songs: [song], hasMore: false),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SearchPage(explore: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SearchPage)),
    );
    void expectSearch(String query, ExploreSearchType type) {
      final result = container.read(exploreRemoteSearchProvider);
      expect(result.query, query);
      expect(result.searchType, type);
      expect(result.source, 'joox');
      expect(container.read(exploreRemoteSourceProvider), 'joox');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        query,
      );
    }

    await tester.tap(find.text('日本'));
    await tester.pumpAndSettle();
    expect(find.text('香港榜首'), findsNothing);
    await tester.tap(find.text('日本榜首'));
    await tester.pumpAndSettle();
    expectSearch('日本榜首 甲', ExploreSearchType.song);

    final row = find.byType(ExploreRemoteSongRow);
    final names = find.descendant(of: row, matching: find.text('乙'));
    await tester.longPress(names.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('搜索歌手'));
    await tester.pumpAndSettle();
    expectSearch('乙', ExploreSearchType.artist);

    // The album has the same name as the artist. A category change alone
    // still submits a new remote search.
    await tester.longPress(names.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('搜索专辑'));
    await tester.pumpAndSettle();
    expectSearch('乙', ExploreSearchType.album);
  });

  testWidgets('selection actions stay above the compact shell obstruction', (
    tester,
  ) async {
    const bottomObstruction = 176.0;
    final songs = List<Song>.generate(
      8,
      (index) => Song(
        id: 'remote-$index',
        title: '远程歌曲 ${index + 1}',
        artist: '探索测试歌手',
        album: '远程专辑',
        duration: 180 + index,
        isPreview: true,
        previewSource: 'netease',
        previewTrackId: 'track-$index',
      ),
    );
    final connectivity = ConnectivityMonitor(AddressPool(Dio()));
    addTearDown(connectivity.stop);

    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          libraryRepositoryProvider.overrideWithValue(EmptyLibraryRepository()),
          connectivityMonitorProvider.overrideWithValue(connectivity),
          activeEmbedServiceConfigProvider.overrideWithValue(_configuredEmbed),
          musicRepositoryProvider.overrideWithValue(null),
          playerProvider.overrideWith((_) => TestPlayerNotifier(PlayerState())),
          exploreRemoteSearchProvider.overrideWith(
            (ref) => _StaticExploreRemoteSearchNotifier(
              ref,
              ExploreRemoteState(
                songs: songs,
                page: 1,
                hasMore: false,
                query: '浮层避让',
                source: 'netease',
              ),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              const EchoShellObstructionScope(
                bottom: bottomObstruction,
                child: SearchPage(explore: true),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: bottomObstruction,
                child: AbsorbPointer(
                  child: ColoredBox(
                    key: ValueKey<String>('test-compact-bottom-overlay'),
                    color: Color(0x33000000),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField), '浮层避让');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    final resultFade = tester.widget<SliverFadeTransition>(
      find.descendant(
        of: find.byType(SliverAnimatedOpacity),
        matching: find.byType(SliverFadeTransition),
      ),
    );
    expect(resultFade.opacity.value, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(ExploreRemoteSongRow).first);
    await tester.pumpAndSettle();

    final selectionBar = find.byType(ExploreSelectionBar);
    final overlay = find.byKey(
      const ValueKey<String>('test-compact-bottom-overlay'),
    );
    expect(selectionBar, findsOneWidget);
    expect(find.text('已选 1 首'), findsOneWidget);
    expect(
      tester.getBottomLeft(selectionBar).dy,
      lessThanOrEqualTo(tester.getTopLeft(overlay).dy),
    );

    await tester.tap(find.text('取消选择'));
    await tester.pumpAndSettle();
    expect(selectionBar, findsNothing);
  });

  testWidgets(
    'single remote download gives immediate feedback and ignores repeated taps',
    (tester) async {
      final song = Song(
        id: 'remote-download',
        title: '待下载歌曲',
        artist: '探索测试歌手',
        album: '远程专辑',
        duration: 188,
        isPreview: true,
        previewSource: 'netease',
        previewTrackId: 'track-download',
      );
      final connectivity = ConnectivityMonitor(AddressPool(Dio()));
      final downloadService = _ControllableOfflineDownloadService();
      final jobs = StreamController<List<EmbedJobStatus>>.broadcast();
      addTearDown(jobs.close);
      final now = DateTime(2026, 7, 17);
      final library = MusicLibrary(
        id: 'library-1',
        name: '测试音乐库',
        isActive: true,
        extensions: const <String, dynamic>{
          'embedService': <String, dynamic>{
            'enabled': true,
            'baseUrl': 'https://embed.example.test',
            'apiKey': 'test-key',
            'libraryId': 'library-1',
          },
        },
        createdAt: now,
        updatedAt: now,
      );
      addTearDown(connectivity.stop);
      addTearDown(downloadService.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            libraryRepositoryProvider.overrideWithValue(EmptyLibraryRepository()),
            connectivityMonitorProvider.overrideWithValue(connectivity),
            activeLibraryProvider.overrideWithValue(library),
            musicRepositoryProvider.overrideWithValue(null),
            playerProvider.overrideWith(
              (_) => TestPlayerNotifier(PlayerState()),
            ),
            offlineDownloadServiceProvider.overrideWithValue(downloadService),
            offlineDownloadJobsProvider.overrideWith((_) => jobs.stream),
            exploreRemoteSearchProvider.overrideWith(
              (ref) => _StaticExploreRemoteSearchNotifier(
                ref,
                ExploreRemoteState(
                  songs: <Song>[song],
                  page: 1,
                  hasMore: false,
                  query: '下载反馈',
                  source: 'netease',
                ),
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const SearchPage(explore: true),
          ),
        ),
      );
      await tester.pump();

      await tester.enterText(find.byType(TextField), '下载反馈');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      final downloadAction = find.bySemanticsLabel('添加 待下载歌曲 到离线下载队列');
      expect(downloadAction, findsOneWidget);

      await tester.tap(downloadAction);
      await tester.tap(downloadAction);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(downloadService.enqueueCount, 1);
      expect(find.bySemanticsLabel('正在添加 待下载歌曲 到离线下载队列'), findsOneWidget);
      expect(downloadAction, findsNothing);

      downloadService.completeRequest();
      void updateJob(String status) {
        jobs.add([
          EmbedJobStatus(
            jobId: 'job-1',
            status: status,
            source: song.previewSource,
            trackId: song.previewTrackId,
            libraryId: library.id,
            createdAt: now,
            updatedAt: now,
          ),
        ]);
      }

      updateJob('paused');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(downloadService.enqueueCount, 1);
      expect(find.bySemanticsLabel('待下载歌曲 已加入离线下载队列'), findsOneWidget);
      expect(downloadAction, findsNothing);

      updateJob('cancelled');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(downloadAction);
      expect(downloadService.enqueueCount, 2);
    },
  );

  testWidgets('remote preview can be inserted after a normal current song', (
    tester,
  ) async {
    final currentSong = Song(id: 'normal', title: '音乐库歌曲');
    final previewSong = Song(
      id: 'gd_netease_preview-next',
      title: '待播试听歌曲',
      artist: '远程歌手',
      isPreview: true,
      previewSource: 'netease',
      previewTrackId: 'preview-next',
    );
    final player = TestPlayerNotifier(
      PlayerState(currentSong: currentSong, queue: <Song>[currentSong]),
    );
    final connectivity = ConnectivityMonitor(AddressPool(Dio()));
    addTearDown(connectivity.stop);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          libraryRepositoryProvider.overrideWithValue(EmptyLibraryRepository()),
          connectivityMonitorProvider.overrideWithValue(connectivity),
          activeEmbedServiceConfigProvider.overrideWithValue(_configuredEmbed),
          musicRepositoryProvider.overrideWithValue(null),
          playerProvider.overrideWith((ref) => player),
          exploreRemoteSearchProvider.overrideWith(
            (ref) => _StaticExploreRemoteSearchNotifier(
              ref,
              ExploreRemoteState(
                songs: <Song>[previewSong],
                page: 1,
                hasMore: false,
                query: '下一曲',
                source: 'netease',
              ),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SearchPage(explore: true),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), '下一曲');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('待播试听歌曲，更多试听操作'));
    await tester.pumpAndSettle();
    expect(find.text('试听歌曲操作'), findsOneWidget);

    await tester.tap(find.text('下一曲播放'));
    await tester.pumpAndSettle();

    expect(player.state.queue, <Song>[currentSong, previewSong]);
    expect(player.state.currentSong, currentSong);
  });
}

class _ControllableOfflineDownloadService extends OfflineDownloadService {
  _ControllableOfflineDownloadService()
    : super(embedClient: EmbedServiceClient());

  final Completer<void> _request = Completer<void>();
  int enqueueCount = 0;

  @override
  Future<void> enqueuePreviewSong({
    required Song song,
    required String libraryId,
    required EmbedServiceConfig config,
    bool force = false,
    bool refreshAfterSubmit = true,
  }) {
    enqueueCount += 1;
    return _request.future;
  }

  void completeRequest() {
    if (!_request.isCompleted) _request.complete();
  }
}

class _StaticExploreRemoteSearchNotifier extends ExploreRemoteSearchNotifier {
  _StaticExploreRemoteSearchNotifier(super.ref, this.initial) {
    state = initial;
  }

  final ExploreRemoteState initial;

  @override
  Future<void> search({
    required String keyword,
    required String source,
    required ExploreSearchType type,
  }) async {
    state = initial.copyWith(query: keyword, source: source, searchType: type);
  }

  @override
  Future<void> loadNextPage() async {}
}
