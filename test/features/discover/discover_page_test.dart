import 'dart:async';
import 'dart:convert';
import 'dart:ui' show ImageByteFormat;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/album.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/playlist.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/repositories/library_repository.dart';
import 'package:echoes/data/repositories/music_repository.dart';
import 'package:echoes/features/discover/pages/discover_page.dart';
import 'package:echoes/features/discover/pages/home_layout_editor_page.dart';
import 'package:echoes/features/discover/widgets/discover_media_widgets.dart';
import 'package:echoes/features/library/pages/album_detail_page.dart';
import 'package:echoes/features/settings/pages/app_settings_page.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/home_layout_provider.dart';
import 'package:echoes/providers/home_pins_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:echoes/providers/playlist_provider.dart';
import 'package:echoes/providers/song_history_provider.dart';
import 'package:echoes/widgets/cover_grid.dart';
import 'package:echoes/widgets/playing_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mocks.dart' show EmptyLibraryRepository;
import '../player/test_player_notifier.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'inline preview is a draft; back cancels, done persists the displayed shelf',
    (tester) async {
      await _pumpDiscover(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiscoverPage)),
        listen: false,
      );
      Future<void> tap(String label) async {
        final button = find.bySemanticsLabel(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await tap('编辑首页');
      await tap('隐藏最近播放');
      expect(find.byType(RecentAlbumsSection), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(RecentAlbumsSection), findsOneWidget);
      await tap('编辑首页');
      await tap('调整最近播放');
      await tap('最近播放：网格');
      await tap('最近播放：4 张');
      expect(
        tester.widget<CoverGrid>(find.byType(CoverGrid)).children,
        hasLength(4),
      );
      expect(container.read(homeLayoutProvider), HomeLayout.defaults);
      await tap('完成');
      expect(
        tester.widget<CoverGrid>(find.byType(CoverGrid)).children,
        hasLength(4),
      );
      final restarted = ProviderContainer();
      addTearDown(restarted.dispose);
      await restarted.read(homeLayoutReadyProvider.future);
      expect(
        restarted.read(homeLayoutProvider).displayFor(HomeFeed.recentAlbums),
        (style: HomeStyle.grid, count: 4),
      );
    },
  );

  testWidgets(
    'merged playlist grid opens from the editor and expands without losing the limit',
    (tester) async {
      final playlists = List.generate(
        7,
        (i) => Playlist(id: 'p$i', name: '歌单$i', songCount: 3, duration: 500),
      );
      SharedPreferences.setMockInitialValues({
        'home_layout_v1': jsonEncode({
          'libraryMerged': true,
          'order': ['playlists'],
          'hidden': [
            for (final section in HomeSection.values)
              if (section != HomeSection.playlists) section.name,
          ],
        }),
      });
      await _pumpDiscover(
        tester,
        size: const Size(390, 1100),
        extraOverrides: [
          playlistsProvider.overrideWith((_) async => playlists),
        ],
      );
      for (final label in ['编辑首页', '调整我的歌单', '我的歌单：网格', '我的歌单：4 个', '完成']) {
        await tester.tap(find.bySemanticsLabel(label));
        await tester.pumpAndSettle();
      }
      int count() =>
          tester.widget<CoverGrid>(find.byType(CoverGrid)).children.length;
      expect(count(), 4);
      await tester.tap(find.text('更多歌单'));
      await tester.pumpAndSettle();
      expect(count(), 7);
      await tester.ensureVisible(find.text('收起歌单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('收起歌单'));
      await tester.pumpAndSettle();
      expect(count(), 4);
    },
  );

  testWidgets(
    'a shorter numbered mix preserves the full play queue and expands',
    (tester) async {
      final player = _RecordingPlayerNotifier();
      final layout = HomeLayout.defaults
          .move(HomeSection.randomSongs, 0)
          .withDisplay(
            HomeFeed.randomSongs,
            count: 4,
            style: HomeStyle.numbered,
          );
      SharedPreferences.setMockInitialValues({
        'home_layout_v1': jsonEncode(layout),
      });
      await _pumpDiscover(tester, player: player);
      expect(find.byType(DiscoverSongTile), findsNWidgets(4));
      expect(
        tester
            .widget<DiscoverSongTile>(find.byType(DiscoverSongTile).last)
            .number,
        4,
      );
      await tester.tap(find.text('歌曲 4'));
      expect(player.queues.single, hasLength(8));
      expect(player.startIndices.single, 3);
      await tester.tap(find.text('更多歌曲'));
      await tester.pumpAndSettle();
      expect(find.byType(DiscoverSongTile), findsNWidgets(8));
    },
  );

  testWidgets(
    'hidden home makes no requests and the footer reopens the editor',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'home_layout_v1': jsonEncode({
          'libraryMerged': true,
          'hidden': HomeSection.values.map((s) => s.name).toList(),
        }),
      });
      final requested = <HomeSection>[];
      List<T> load<T>(HomeSection section) {
        requested.add(section);
        return [];
      }

      await _pumpDiscover(
        tester,
        extraOverrides: [
          randomSongsProvider.overrideWith(
            (_) async => load(HomeSection.randomSongs),
          ),
          recentAlbumsProvider.overrideWith(
            (_) async => load(HomeSection.recentAlbums),
          ),
          newestAlbumsProvider.overrideWith(
            (_) async => load(HomeSection.newestAlbums),
          ),
          frequentAlbumsProvider.overrideWith(
            (_) async => load(HomeSection.frequentAlbums),
          ),
          starredProvider.overrideWith(
            (_) async => StarredResult(
              songs: load(HomeSection.favorites),
              albums: [],
              artists: [],
            ),
          ),
          playlistsProvider.overrideWith(
            (_) async => load(HomeSection.playlists),
          ),
        ],
      );
      expect(find.text('首页还没有栏目'), findsOneWidget);
      final header = find.byType(EchoHeaderActions);
      expect(
        find.descendant(of: header, matching: find.byType(EchoGlassSurface)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: header, matching: find.byType(EchoGlassOrb)),
        findsNothing,
      );
      for (final label in ['搜索音乐库', '编辑首页', '设置']) {
        expect(
          find.descendant(of: header, matching: find.bySemanticsLabel(label)),
          findsOneWidget,
        );
      }
      await tester
          .widget<EchoRefreshView>(find.byType(EchoRefreshView))
          .onRefresh();
      expect(requested, isEmpty);

      await tester.tap(find.text('调整首页'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeLayoutEditorPage), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('随心听'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('返回'));
      await tester.pumpAndSettle();
      expect(find.text('随心听'), findsOneWidget);
      expect(requested, [HomeSection.randomSongs]);
    },
  );

  testWidgets('library groups can be placed between home sections', (
    tester,
  ) async {
    final sections = [
      HomeSection.favorites,
      HomeSection.listeningAndDownloads,
      HomeSection.randomSongs,
      HomeSection.playlists,
      HomeSection.libraryBrowse,
      HomeSection.newestAlbums,
    ];
    SharedPreferences.setMockInitialValues({
      'home_layout_v1': jsonEncode({
        'libraryMerged': true,
        'order': sections.map((s) => s.name).toList(),
        'hidden': ['recentAlbums', 'frequentAlbums'],
      }),
    });
    await _pumpDiscover(
      tester,
      size: const Size(480, 2400),
      libraries: _LocalLibraries(),
      extraOverrides: [
        randomSongsProvider.overrideWith((_) async => []),
        newestAlbumsProvider.overrideWith((_) async => []),
        starredProvider.overrideWith(
          (_) async => StarredResult(artists: [], albums: [], songs: []),
        ),
        playlistsProvider.overrideWith((_) async => []),
      ],
    );
    var previous = double.negativeInfinity;
    for (final section in sections) {
      final row = find.byKey(ValueKey(section));
      final y = tester.getTopLeft(row).dy;
      expect(y, greaterThan(previous), reason: section.name);
      previous = y;
      expect(
        find.descendant(of: row, matching: find.text(section.label)),
        findsOneWidget,
      );
    }
    expect(find.text('最近播放'), findsNothing);
    expect(find.text('常听专辑'), findsNothing);
  });

  testWidgets('settings opens the same home layout editor', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(_LocalLibraries()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AppSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.text('首页布局');
    await tester.scrollUntilVisible(
      row,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byType(HomeLayoutEditorPage), findsOneWidget);
  });

  testWidgets('opens song history from discover and replays a song', (
    tester,
  ) async {
    final player = _RecordingPlayerNotifier();
    await _pumpDiscover(tester, player: player, libraries: _LocalLibraries());
    await tester.tap(find.bySemanticsLabel('最近播放，查看单曲历史'));
    await tester.pumpAndSettle();
    expect(find.text('还没有听过的歌曲'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.text('单曲历史').last),
      listen: false,
    );
    final history = container.read(songHistoryProvider('home').notifier);
    await history.record(Song(id: '1', title: '昨日的歌'));
    await history.record(Song(id: '2', title: '今天的歌'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('昨日的歌'));
    expect(player.queues.single.map((song) => song.id), ['2', '1']);
    expect(player.startIndices.single, 1);
    expect(player.sourceLabels.single, '单曲历史');
  });

  testWidgets(
    'home pins, recent singles and selected song queue use the active library',
    (tester) async {
      final player = _RecordingPlayerNotifier();
      await _pumpDiscover(tester, player: player, libraries: _LocalLibraries());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiscoverPage)),
        listen: false,
      );
      final history = container.read(songHistoryProvider('home').notifier);
      for (final song in _songs(count: 5, titlePrefix: '往日')) {
        await history.record(song);
      }
      final pin = HomePin.album(_albums('首页固定').first);
      await container
          .read(currentHomePinsProvider.notifier)
          .setPinned(pin, true);
      await tester.pumpAndSettle();
      expect(find.text('首页固定 1'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('最近单曲'));
      await tester.pumpAndSettle();
      expect(find.byType(DiscoverRecentAlbumRail), findsNothing);
      await tester.tap(find.text('往日 4'));
      expect(player.queues.single.length, 5);
      expect(player.startIndices.single, 1);
      expect(player.sourceLabels.single, '最近播放');
      await tester.tap(find.text('管理'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('取消首页固定：首页固定 1'));
      await tester.pumpAndSettle();
      expect(container.read(currentHomePinsProvider), isEmpty);
    },
  );

  testWidgets(
    'recent song follows its ID after history reorder and toggles in place',
    (tester) async {
      final player = _RecordingPlayerNotifier();
      await _pumpDiscover(tester, player: player, libraries: _LocalLibraries());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiscoverPage)),
        listen: false,
      );
      final history = container.read(songHistoryProvider('home').notifier);
      final song = Song(id: 'history-a', title: '往日 A');
      await history.record(song);
      await history.record(Song(id: 'history-b', title: '往日 B'));
      await tester.tap(find.bySemanticsLabel('最近单曲'));
      await tester.pumpAndSettle();
      // A second tap during fade-out must not create another queue.
      final preparing = Completer<void>();
      player.queueStarted = preparing.future;
      await tester.tap(find.text('往日 A'));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.text('往日 A'));
      expect(player.startIndices, [1]);

      // Playing records this track at the front, but the queue remains in
      // its original order and may already hold a refreshed Song instance.
      final queue = player.queues.single;
      player.emit(
        PlayerState(
          currentSong: song.copyWith(artist: '新资料'),
          queue: queue,
          currentIndex: 1,
          isPlaying: true,
          position: const Duration(seconds: 27),
        ),
      );
      await history.record(song.copyWith());
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('往日 A')).dy,
        lessThan(tester.getTopLeft(find.text('往日 B')).dy),
      );
      expect(find.bySemanticsLabel(RegExp('正在播放，往日 A')), findsOneWidget);
      expect(
        tester
            .widget<PlayingIndicator>(find.byType(PlayingIndicator))
            .isPlaying,
        isTrue,
      );

      await tester.tap(find.text('往日 A'));
      await tester.pumpAndSettle();
      preparing.complete();
      expect(find.bySemanticsLabel(RegExp('当前歌曲，已暂停，往日 A')), findsOneWidget);
      expect(
        tester
            .widget<PlayingIndicator>(find.byType(PlayingIndicator))
            .isPlaying,
        isFalse,
      );
      await tester.tap(find.text('往日 A'));
      await tester.pumpAndSettle();
      expect(player.toggleCount, 2);
      expect(player.queues, hasLength(1));
      final state = container.read(playerProvider);
      expect(state.queue, same(queue));
      expect(state.currentIndex, 1);
      expect(state.position, const Duration(seconds: 27));
      expect(state.isPlaying, isTrue);

      await tester.tap(find.text('往日 B'));
      expect(player.queues.last.map((s) => s.id), ['history-a', 'history-b']);
      expect(player.startIndices, [1, 1]);
    },
  );

  testWidgets('discover uses four distinct music-flow compositions', (
    tester,
  ) async {
    final songs = _songs();
    final recent = _albums('最近专辑');
    final newest = _albums('新入库');
    final frequent = _albums('常听');

    await _pumpDiscover(
      tester,
      songs: songs,
      recent: recent,
      newest: newest,
      frequent: frequent,
    );

    expect(find.text('随机推荐'), findsNothing);
    expect(find.bySemanticsLabel('设置'), findsNothing);
    expect(find.bySemanticsLabel('打开应用菜单'), findsNothing);
    expect(find.byType(DiscoverRecentAlbumRail), findsOneWidget);
    expect(find.byKey(const Key('discover-recent-spotlight')), findsOneWidget);
    expect(find.byKey(const Key('discover-random-mix')), findsOneWidget);
    expect(find.byType(DiscoverRecentAlbumCard), findsWidgets);
    expect(find.byType(DiscoverSongTile), findsNWidgets(6));
    expect(
      tester.getSize(find.byType(DiscoverRecentAlbumCard).first).width,
      lessThan(
        tester
            .getSize(find.byKey(const Key('discover-recent-spotlight')))
            .width,
      ),
    );
    expect(
      tester.getTopLeft(find.text('最近播放')).dy,
      lessThan(tester.getTopLeft(find.text('随心听')).dy),
    );

    await tester.drag(find.byType(EchoPageList), const Offset(0, -1200));
    await tester.pumpAndSettle();

    expect(find.byType(DiscoverAlbumRail), findsOneWidget);
    expect(find.byKey(const Key('discover-newest-rail')), findsOneWidget);
    expect(find.byType(DiscoverAlbumTile), findsWidgets);
    expect(find.byType(DiscoverFrequentAlbumShelf), findsOneWidget);
    final frequentShelf = find.byKey(const Key('discover-frequent-shelf'));
    expect(frequentShelf, findsOneWidget);
    expect(
      find.descendant(of: frequentShelf, matching: find.byType(ListView)),
      findsOneWidget,
    );
    expect(find.byKey(const Key('discover-frequent-group-0')), findsOneWidget);
    await tester.drag(frequentShelf, const Offset(-900, 0));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('discover-frequent-group-3')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('discover survives 320dp and 200 percent text scaling', (
    tester,
  ) async {
    final songs = _songs(titlePrefix: '这是一首标题很长用于验证窄屏排版的歌曲', count: 2);
    final albums = _albums('这是一张名称很长用于验证移动端排版的专辑', count: 4);

    await _pumpDiscover(
      tester,
      size: const Size(320, 800),
      textScale: 2,
      songs: songs,
      recent: albums,
      newest: albums,
      frequent: albums,
    );

    expect(tester.takeException(), isNull);
    final recentSpotlight = find.byKey(const Key('discover-recent-spotlight'));
    expect(
      find.descendant(of: recentSpotlight, matching: find.byType(ListView)),
      findsNothing,
    );
    final recentTitle = find.descendant(
      of: recentSpotlight,
      matching: find.text(albums.first.name),
    );
    expect(tester.widget<Text>(recentTitle).maxLines, isNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('discover-random-mix')),
      320,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    final playMix = find.bySemanticsLabel('播放随心听');
    final moreAction = find.bySemanticsLabel('${songs.first.title} 操作');
    expect(playMix, findsOneWidget);
    expect(moreAction, findsOneWidget);
    expect(tester.getSize(playMix).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(moreAction).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(moreAction).height, greaterThanOrEqualTo(48));

    final pageScrollable = find.byType(Scrollable).first;
    final newestRail = find.byKey(const Key('discover-newest-rail'));
    await tester.scrollUntilVisible(
      newestRail,
      400,
      scrollable: pageScrollable,
    );
    await tester.pump();
    expect(
      find.descendant(of: newestRail, matching: find.byType(ListView)),
      findsNothing,
    );
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: newestRail,
              matching: find.text(albums.first.name),
            ),
          )
          .maxLines,
      isNull,
    );

    final frequentShelf = find.byKey(const Key('discover-frequent-shelf'));
    await tester.scrollUntilVisible(
      frequentShelf,
      400,
      scrollable: pageScrollable,
    );
    await tester.pump();
    expect(frequentShelf, findsOneWidget);
    expect(
      find.descendant(of: frequentShelf, matching: find.byType(GridView)),
      findsNothing,
    );
    expect(find.byKey(const Key('discover-frequent-group-0')), findsNothing);
    expect(find.byType(DiscoverAlbumTile), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('frequent shelf bounds long text before accessible mode', (
    tester,
  ) async {
    final frequent = _albums('这是一张名称非常长用于验证双行书架边界的专辑', count: 4);
    await _pumpDiscover(
      tester,
      textScale: 1.2,
      songs: _songs(count: 2),
      recent: _albums('最近专辑', count: 2),
      newest: _albums('新入库', count: 2),
      frequent: frequent,
    );

    for (var index = 0; index < 5; index += 1) {
      await tester.drag(find.byType(EchoPageList), const Offset(0, -500));
      await tester.pump();
    }

    final shelf = find.byKey(const Key('discover-frequent-shelf'));
    expect(
      find.descendant(of: shelf, matching: find.byType(ListView)),
      findsOneWidget,
    );
    final firstGroup = find.byKey(const Key('discover-frequent-group-0'));
    final groupSurface = tester.widget<DecoratedBox>(
      find
          .descendant(of: firstGroup, matching: find.byType(DecoratedBox))
          .first,
    );
    final decoration = groupSurface.decoration as BoxDecoration;
    expect(decoration.color, tester.element(firstGroup).echoColors.surface);
    expect(decoration.border, isNotNull);
    final groupDividerFinder = find.descendant(
      of: firstGroup,
      matching: find.byType(EchoDivider),
    );
    expect(groupDividerFinder, findsOneWidget);
    final groupDivider = tester.widget<EchoDivider>(groupDividerFinder);
    expect(groupDivider.inset, 0);
    expect(groupDivider.endInset, 0);
    final line = tester.widget<ColoredBox>(
      find.descendant(
        of: groupDividerFinder,
        matching: find.byType(ColoredBox),
      ),
    );
    expect(line.color, tester.element(firstGroup).echoColors.divider);
    final title = find.descendant(
      of: shelf,
      matching: find.text(frequent.first.name),
    );
    final titleText = tester.widget<Text>(title);
    expect(titleText.maxLines, 2);
    expect(titleText.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  testWidgets('album loading cards follow a live day and night theme change', (
    tester,
  ) async {
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.light;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const Scaffold(
          body: Column(
            children: [
              DiscoverRecentAlbumLoading(),
              DiscoverFrequentAlbumLoading(),
            ],
          ),
        ),
      ),
    );

    void expectCards(Color surface, Color divider) {
      final covers = find.descendant(
        of: find.byType(DiscoverRecentAlbumLoading),
        matching: find.byType(EchoSkeleton),
      );
      expect(covers, findsWidgets);
      final cover = tester.getSize(covers.first);
      expect(cover.width, cover.height);
      expect(tester.element(covers.first).echoColors.surface, surface);
      for (final rail in [DiscoverFrequentAlbumLoading]) {
        final decorations = tester
            .widgetList<DecoratedBox>(
              find.descendant(
                of: find.byType(rail),
                matching: find.byType(DecoratedBox),
              ),
            )
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .where((decoration) => decoration.border != null);
        expect(decorations, isNotEmpty);
        for (final decoration in decorations) {
          expect(decoration.color, surface);
          expect(decoration.border, Border.all(color: divider));
        }
      }
    }

    expectCards(EchoColors.daySurface, EchoColors.dayDivider);
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pump();
    await tester.pump(kThemeAnimationDuration);
    await tester.pump();
    expect(
      tester
          .element(find.byType(DiscoverRecentAlbumLoading))
          .echoColors
          .surface,
      EchoColors.nightSurface,
    );
    expectCards(EchoColors.nightSurface, EchoColors.nightDivider);
  });

  testWidgets('random loading mirrors the wide two-column song rhythm', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(840, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Center(
            child: SizedBox(width: 800, child: DiscoverSongLoading()),
          ),
        ),
      ),
    );

    final wrap = tester.widget<Wrap>(find.byType(Wrap));
    expect(wrap.children, hasLength(6));
    final firstItem = wrap.children.first as SizedBox;
    expect(firstItem.width, closeTo(392, 0.01));
    expect(
      tester.getSize(find.byWidget(firstItem)).height,
      greaterThanOrEqualTo(72),
    );
  });

  testWidgets('song taps and the mix action preserve queue playback', (
    tester,
  ) async {
    final songs = _songs(count: 3);
    final player = _RecordingPlayerNotifier();

    await _pumpDiscover(
      tester,
      songs: songs,
      recent: _albums('最近专辑', count: 2),
      newest: _albums('新入库', count: 2),
      frequent: _albums('常听', count: 2),
      player: player,
    );

    await tester.tap(
      find.bySemanticsLabel(
        '${songs[1].title}，${songs[1].artist}，${songs[1].durationString}',
      ),
    );
    await tester.pump();

    expect(player.queues, hasLength(1));
    expect(
      player.queues.single.map((song) => song.id),
      songs.map((song) => song.id),
    );
    expect(player.startIndices.single, 1);

    await tester.tap(find.bySemanticsLabel('播放随心听'));
    await tester.pump();

    expect(player.queues, hasLength(2));
    expect(player.startIndices.last, 0);
    expect(player.sourceLabels, ['随心听', '随心听']);
  });

  testWidgets(
    'album detail receives the snapshot and Hero of the tapped shelf',
    (tester) async {
      final shared = _albums('同一张专辑', count: 1);

      await _pumpDiscover(
        tester,
        size: const Size(390, 1800),
        songs: _songs(count: 2),
        recent: shared,
        newest: shared,
        frequent: shared,
      );

      final tags = [
        for (final shelf in [
          'discover-recent-spotlight',
          'discover-newest-rail',
          'discover-frequent-shelf',
        ])
          tester
              .widget<Hero>(
                find.descendant(
                  of: find.byKey(Key(shelf)),
                  matching: find.byType(Hero),
                ),
              )
              .tag,
      ];
      expect(tags.toSet(), hasLength(3));
      final album = shared.single;
      for (final shelf in [
        'discover-recent-spotlight',
        'discover-newest-rail',
        'discover-frequent-shelf',
      ]) {
        final cover = find.descendant(
          of: find.byKey(Key(shelf)),
          matching: find.byType(Hero),
        );
        await tester.ensureVisible(cover);
        await tester.longPress(cover);
        await tester.pumpAndSettle();
        expect(find.text('收藏专辑'), findsOneWidget, reason: shelf);
        expect(find.byType(AlbumDetailPage), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(
        find.byKey(const Key('discover-recent-spotlight')),
      );
      await tester.tap(
        find.bySemanticsLabel(
          '最近播放，专辑 ${album.name}，${album.artist}，${album.songCount} 首歌曲',
        ),
      );
      await tester.pumpAndSettle();

      final detail = tester.widget<AlbumDetailPage>(
        find.byType(AlbumDetailPage),
      );
      expect(detail.albumId, album.id);
      expect(detail.initialAlbum, same(album));
      expect(detail.heroTag, tags.first);
    },
  );

  testWidgets(
    'recent play control starts an album without opening its details',
    (tester) async {
      final album = _albums('清晨', count: 1).single;
      final songs = _songs(count: 3);
      final player = _RecordingPlayerNotifier();
      await _pumpDiscover(
        tester,
        player: player,
        extraOverrides: [
          randomSongsProvider.overrideWith((ref) async => songs),
          recentAlbumsProvider.overrideWith((ref) async => [album]),
          newestAlbumsProvider.overrideWith((ref) async => []),
          frequentAlbumsProvider.overrideWith((ref) async => []),
          albumDetailProvider(album.id).overrideWith(
            (ref) async => AlbumDetail(album: album, songs: songs),
          ),
        ],
      );
      await tester.tap(find.bySemanticsLabel('播放专辑 ${album.name}'));
      await tester.pumpAndSettle();
      expect(player.queues.single, songs);
      expect(player.albumQueues.single, isTrue);
      expect(player.startIndices.single, 0);
      expect(player.sourceLabels.single, '最近播放 · ${album.name}');
      expect(find.byType(AlbumDetailPage), findsNothing);

      final queue = player.queues.single;
      expect(queue.last.albumId, album.id);
      player.emit(
        PlayerState(
          currentSong: queue.last,
          queue: queue,
          currentIndex: 2,
          isPlaying: true,
          albumQueue: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('暂停专辑 ${album.name}'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('继续播放专辑 ${album.name}'));
      await tester.pumpAndSettle();
      expect(player.toggleCount, 2);
      expect(player.queues, hasLength(1));
      expect(find.byType(AlbumDetailPage), findsNothing);
    },
  );

  testWidgets('pull refresh invalidates every discover data source', (
    tester,
  ) async {
    var randomLoads = 0;
    var recentLoads = 0;
    var newestLoads = 0;
    var frequentLoads = 0;
    final songs = _songs(count: 1);
    final albums = _albums('专辑', count: 1);
    final randomRefresh = Completer<List<Song>>();
    final recentRefresh = Completer<List<Album>>();
    final newestRefresh = Completer<List<Album>>();
    final frequentRefresh = Completer<List<Album>>();

    await _pumpDiscover(
      tester,
      extraOverrides: <Override>[
        randomSongsProvider.overrideWith((ref) async {
          randomLoads += 1;
          return randomLoads == 1 ? songs : randomRefresh.future;
        }),
        recentAlbumsProvider.overrideWith((ref) async {
          recentLoads += 1;
          return recentLoads == 1 ? albums : recentRefresh.future;
        }),
        newestAlbumsProvider.overrideWith((ref) async {
          newestLoads += 1;
          return newestLoads == 1 ? albums : newestRefresh.future;
        }),
        frequentAlbumsProvider.overrideWith((ref) async {
          frequentLoads += 1;
          return frequentLoads == 1 ? albums : frequentRefresh.future;
        }),
      ],
    );

    final refreshView = tester.widget<EchoRefreshView>(
      find.byType(EchoRefreshView),
    );
    final refresh = refreshView.onRefresh();
    var refreshCompleted = false;
    final trackedRefresh = refresh.then((_) => refreshCompleted = true);
    await tester.pump();

    expect(
      <int>[randomLoads, recentLoads, newestLoads, frequentLoads],
      <int>[2, 2, 2, 2],
    );
    expect(refreshCompleted, isFalse);
    expect(find.text(songs.first.title), findsOneWidget);
    expect(find.byType(DiscoverRecentAlbumLoading), findsNothing);

    randomRefresh.complete(songs);
    recentRefresh.complete(albums);
    newestRefresh.complete(albums);
    await tester.pump();
    expect(refreshCompleted, isFalse);

    frequentRefresh.complete(albums);
    await trackedRefresh;
    await tester.pumpAndSettle();
    expect(refreshCompleted, isTrue);
  });

  testWidgets('section errors and empty states remain local', (tester) async {
    await _pumpDiscover(
      tester,
      extraOverrides: <Override>[
        randomSongsProvider.overrideWith((ref) async => _songs(count: 2)),
        recentAlbumsProvider.overrideWith((ref) async {
          throw StateError('recent unavailable');
        }),
        newestAlbumsProvider.overrideWith((ref) async => <Album>[]),
        frequentAlbumsProvider.overrideWith(
          (ref) async => _albums('常听', count: 2),
        ),
      ],
    );

    expect(find.text('最近播放加载失败'), findsOneWidget);
    expect(find.text('暂无最近入库'), findsOneWidget);
    expect(find.byKey(const Key('discover-random-mix')), findsOneWidget);
    expect(find.text('随心听'), findsOneWidget);
    expect(find.bySemanticsLabel('最近播放加载失败，请检查网络或切换线路后重试。'), findsOneWidget);
    expect(find.bySemanticsLabel('最近播放加载失败'), findsNothing);
    expect(find.bySemanticsLabel('重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('retrying a section without cached content shows loading', (
    tester,
  ) async {
    final done = Completer<void>();
    var songAttempts = 0;
    var albumAttempts = 0;
    await _pumpDiscover(
      tester,
      extraOverrides: [
        randomSongsLoadFailedProvider.overrideWith((_) => true),
        recentAlbumsLoadFailedProvider.overrideWith((_) => true),
        randomSongsProvider.overrideWith((_) async {
          if (++songAttempts > 1) await done.future;
          return <Song>[];
        }),
        recentAlbumsProvider.overrideWith((_) async {
          if (++albumAttempts > 1) await done.future;
          return <Album>[];
        }),
        newestAlbumsProvider.overrideWith((_) async => <Album>[]),
        frequentAlbumsProvider.overrideWith((_) async => <Album>[]),
      ],
    );

    Future<void> retry(Type section) async {
      final button = find.descendant(
        of: find.byType(section),
        matching: find.bySemanticsLabel('重试'),
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
    }

    await retry(RecentAlbumsSection);
    expect(find.byType(DiscoverRecentAlbumLoading), findsOneWidget);
    expect(find.text('最近播放加载失败'), findsNothing);
    await retry(RandomSongsSection);
    expect(find.byType(DiscoverSongLoading), findsOneWidget);
    expect(find.text('随心听暂时不可用'), findsNothing);
    done.complete();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'frequent album shelf press highlight reaches card edges and 26dp corners',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(440, 480);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      const boundaryKey = ValueKey<String>('frequent-shelf-boundary');
      final albums = _albums('常听', count: 2);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: RepaintBoundary(
                key: boundaryKey,
                child: ColoredBox(
                  color: EchoColors.dayCanvas,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: DiscoverFrequentAlbumShelf(
                      albums: albums,
                      heroTagFor: (album) => 'freq-${album.id}',
                      onAlbumPressed: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final groupFinder = find.byKey(const Key('discover-frequent-group-0'));
      final groupRect = tester.getRect(groupFinder);
      final pressables = find.descendant(
        of: groupFinder,
        matching: find.byType(EchoPressable),
      );
      expect(pressables, findsNWidgets(2));
      final firstPressable = pressables.first;
      final secondPressable = pressables.last;
      final divider = find.descendant(
        of: groupFinder,
        matching: find.byType(EchoDivider),
      );
      const sceneCorner = Radius.circular(26);
      expect(
        tester.widget<EchoPressable>(firstPressable).borderRadius,
        const BorderRadius.vertical(top: sceneCorner),
      );
      expect(
        tester.widget<EchoPressable>(secondPressable).borderRadius,
        const BorderRadius.vertical(bottom: sceneCorner),
      );
      final firstRect = tester.getRect(firstPressable);
      expect(firstRect.left, groupRect.left);
      expect(firstRect.right, groupRect.right);
      expect(firstRect.top, groupRect.top);
      expect(firstRect.bottom, tester.getRect(divider).top);

      final colors = tester.element(groupFinder).echoColors;
      final pressColor = Color.alphaBlend(
        colors.ink.withValues(alpha: .06),
        colors.surface,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(firstPressable),
      );
      await tester.pump(const Duration(milliseconds: 120));

      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundaryKey),
      );
      final samples = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          final bytes = (await image.toByteData(
            format: ImageByteFormat.rawRgba,
          ))!;
          Color at(double dx, double dy) {
            final x = dx.round().clamp(0, image.width - 1);
            final y = dy.round().clamp(0, image.height - 1);
            final i = (y * image.width + x) * 4;
            return Color.fromARGB(
              bytes.getUint8(i + 3),
              bytes.getUint8(i),
              bytes.getUint8(i + 1),
              bytes.getUint8(i + 2),
            );
          }

          return (
            topCenter: at(groupRect.center.dx, groupRect.top + 2),
            leftEdge: at(groupRect.left + 2, firstRect.top + 28),
            rightEdge: at(groupRect.right - 3, firstRect.center.dy),
            outerTopCorner: at(groupRect.left + 2, groupRect.top + 2),
          );
        } finally {
          image.dispose();
        }
      });

      Color quantize(Color c) => Color.fromARGB(
        (c.a * 255).round(),
        (c.r * 255).round(),
        (c.g * 255).round(),
        (c.b * 255).round(),
      );

      expect(samples!.topCenter, quantize(pressColor), reason: 'top=$samples');
      expect(samples.leftEdge, quantize(pressColor), reason: 'left=$samples');
      expect(samples.rightEdge, quantize(pressColor), reason: 'right=$samples');
      expect(samples.outerTopCorner, quantize(EchoColors.dayCanvas));

      await gesture.cancel();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'random songs grouped card keeps flush rows, footer corners, and snug recent header',
    (tester) async {
      await _pumpDiscover(tester, songs: _songs(count: 8));

      final recentHeader = find.ancestor(
        of: find.text('最近播放'),
        matching: find.byType(EchoPressable),
      );
      final recentFeedback = find.descendant(
        of: recentHeader,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.position == DecorationPosition.foreground,
        ),
      );
      expect(tester.getSize(recentHeader).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(recentFeedback).height, lessThan(48));

      final mix = find.byKey(const Key('discover-random-mix'));
      final group = find.descendant(
        of: mix,
        matching: find.byType(EchoCanvasGroup),
      );
      final groupRect = tester.getRect(group);
      final tiles = find.descendant(
        of: group,
        matching: find.byType(DiscoverSongTile),
      );
      expect(tiles, findsNWidgets(6));

      final firstRow = find
          .descendant(of: tiles.first, matching: find.byType(EchoPressable))
          .first;
      final lastRow = find
          .descendant(of: tiles.last, matching: find.byType(EchoPressable))
          .first;
      final footer = find.ancestor(
        of: find.text('更多歌曲'),
        matching: find.byType(EchoPressable),
      );
      const sceneCorner = Radius.circular(26);

      final firstRect = tester.getRect(firstRow);
      expect(firstRect.left, groupRect.left);
      expect(firstRect.right, groupRect.right);
      expect(firstRect.top, groupRect.top);
      expect(
        tester.widget<EchoPressable>(firstRow).borderRadius,
        const BorderRadius.vertical(top: sceneCorner),
      );
      expect(
        tester.widget<EchoPressable>(lastRow).borderRadius,
        BorderRadius.zero,
      );

      final footerRect = tester.getRect(footer);
      expect(footerRect.left, groupRect.left);
      expect(footerRect.right, groupRect.right);
      expect(footerRect.bottom, groupRect.bottom);
      expect(
        tester.widget<EchoPressable>(footer).borderRadius,
        const BorderRadius.vertical(bottom: sceneCorner),
      );
    },
  );
}

class _LocalLibraries extends Fake implements LibraryRepository {
  @override
  Stream<List<MusicLibrary>> watchLibraries() => Stream.value([
    MusicLibrary(
      id: 'home',
      name: 'Home',
      isActive: true,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ]);
}

class _RecordingPlayerNotifier extends TestPlayerNotifier {
  _RecordingPlayerNotifier() : super(PlayerState());

  Future<void>? queueStarted;
  final List<List<Song>> queues = <List<Song>>[];
  final List<bool> albumQueues = [];
  final List<int> startIndices = <int>[];
  final List<String?> sourceLabels = [];

  @override
  Future<void> playQueue(
    List<Song> songs, {
    int startIndex = 0,
    bool albumQueue = false,
    String? sourceLabel,
  }) async {
    albumQueues.add(albumQueue);
    queues.add(List<Song>.of(songs));
    startIndices.add(startIndex);
    sourceLabels.add(sourceLabel);
    await queueStarted;
  }
}

Future<void> _pumpDiscover(
  WidgetTester tester, {
  Size size = const Size(390, 900),
  double textScale = 1,
  List<Song>? songs,
  List<Album>? recent,
  List<Album>? newest,
  List<Album>? frequent,
  _RecordingPlayerNotifier? player,
  LibraryRepository? libraries,
  List<Override> extraOverrides = const <Override>[],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final connectivity = ConnectivityMonitor(AddressPool(Dio()));
  addTearDown(connectivity.stop);
  final overrides = <Override>[
    connectivityMonitorProvider.overrideWithValue(connectivity),
    libraryRepositoryProvider.overrideWithValue(
      libraries ?? EmptyLibraryRepository(),
    ),
    playerProvider.overrideWith((ref) => player ?? _RecordingPlayerNotifier()),
    if (extraOverrides.isEmpty) ...<Override>[
      randomSongsProvider.overrideWith((ref) async => songs ?? _songs()),
      recentAlbumsProvider.overrideWith(
        (ref) async => recent ?? _albums('最近专辑'),
      ),
      newestAlbumsProvider.overrideWith(
        (ref) async => newest ?? _albums('新入库'),
      ),
      frequentAlbumsProvider.overrideWith(
        (ref) async => frequent ?? _albums('常听'),
      ),
    ],
    ...extraOverrides,
  ];

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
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
        home: const DiscoverPage(),
      ),
    ),
  );
  await tester.pump();
  await tester.pumpAndSettle();
}

List<Song> _songs({String titlePrefix = '歌曲', int count = 8}) {
  return List<Song>.generate(
    count,
    (index) => Song(
      id: 'song-$index',
      title: '$titlePrefix ${index + 1}',
      artist: '歌手 ${index + 1}',
      duration: 180 + index,
    ),
  );
}

List<Album> _albums(String namePrefix, {int count = 8}) {
  return List<Album>.generate(
    count,
    (index) => Album(
      id: '${namePrefix.hashCode}-$index',
      name: '$namePrefix ${index + 1}',
      artist: '歌手 ${index + 1}',
      songCount: 10 + index,
      duration: 2400 + index * 120,
    ),
  );
}
