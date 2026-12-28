import 'dart:async';

import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/playlist.dart';
import 'package:echoes/data/repositories/music_repository.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:echoes/features/library/pages/library_page.dart';
import 'package:echoes/features/library/widgets/library_assets_section.dart';
import 'package:echoes/features/offline/pages/offline_download_status_page.dart';
import 'package:echoes/features/settings/pages/playback_stats_page.dart';
import 'package:echoes/providers/download_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/listening_time_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/offline_download_provider.dart';
import 'package:echoes/providers/playback_stats_provider.dart';
import 'package:echoes/providers/playlist_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'library refresh reloads weekly time and song history before opening stats',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'song_history_v1_home': <String>['{"id":"s","title":"Song"}'],
      });
      var weeklyTime = const Duration(minutes: 75);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeLibraryProvider.overrideWithValue(
              MusicLibrary(
                id: 'home',
                name: 'Home',
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
            ),
            weeklyListeningTimeProvider(
              'home',
            ).overrideWith((_) async => weeklyTime),
            playlistsProvider.overrideWith((_) async => []),
            starredProvider.overrideWith(
              (_) async => StarredResult(artists: [], albums: [], songs: []),
            ),
            activeDownloadCountProvider.overrideWith((_) => Stream.value(0)),
            offlineDownloadJobsProvider.overrideWith((_) => Stream.value([])),
            playbackStatsProvider.overrideWith(
              (_) => Completer<PlaybackStatsSummary>().future,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LibraryPage(),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('1 小时 15 分'), findsOneWidget);
      expect(find.text('1 首'), findsOneWidget);
      weeklyTime = const Duration(minutes: 90);
      await (await SharedPreferences.getInstance()).setStringList(
        'song_history_v1_home',
        ['{"id":"s","title":"Song"}', '{"id":"t","title":"Next"}'],
      );
      await tester
          .widget<EchoRefreshView>(find.byType(EchoRefreshView))
          .onRefresh();
      await tester.pump();
      expect(find.text('1 小时 30 分'), findsOneWidget);
      expect(find.text('2 首'), findsOneWidget);
      await tester.tap(find.text('本周聆听'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(PlaybackStatsPage), findsOneWidget);
    },
  );

  testWidgets('device and server tasks update their own badges', (
    tester,
  ) async {
    final downloads = StreamController<int>.broadcast();
    final jobs = StreamController<List<EmbedJobStatus>>.broadcast();
    addTearDown(downloads.close);
    addTearDown(jobs.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeLibraryProvider.overrideWithValue(null),
          activeDownloadCountProvider.overrideWith((_) => downloads.stream),
          offlineDownloadJobsProvider.overrideWith((_) => jobs.stream),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: LibraryDownloadsSection()),
        ),
      ),
    );
    final date = DateTime(2026);
    EmbedJobStatus job(String status) => EmbedJobStatus(
      jobId: status,
      status: status,
      createdAt: date,
      updatedAt: date,
    );
    downloads.add(2);
    jobs.add([job('queued'), job('done'), job('failed')]);
    await tester.pump();
    expect(find.text('2 项进行中'), findsOneWidget);
    expect(find.text('1 项进行中'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('本机下载.*2 项进行中')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('曲库导入.*1 项进行中')), findsOneWidget);
    downloads.add(0);
    jobs.add([job('done')]);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('项进行中')), findsNothing);
    await tester.tap(find.text('曲库导入'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(OfflineDownloadStatusPage), findsOneWidget);
  });

  testWidgets(
    'library shortcuts and playlist grouped rows fit outer corners edge to edge',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 1200);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final playlists = List<Playlist>.generate(
        4,
        (i) => Playlist(id: 'pl-$i', name: '歌单 $i', songCount: 3, duration: 90),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeLibraryProvider.overrideWithValue(null),
            playlistsProvider.overrideWith((_) async => playlists),
            starredProvider.overrideWith(
              (_) async => StarredResult(artists: [], albums: [], songs: []),
            ),
            activeDownloadCountProvider.overrideWith((_) => Stream.value(0)),
            offlineDownloadJobsProvider.overrideWith((_) => Stream.value([])),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    LibraryFavoritesSection(),
                    LibraryPlaylistsSection(limit: 2),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      const sceneCorner = Radius.circular(26);
      final favoritesGroup = find.descendant(
        of: find.byType(LibraryFavoritesSection),
        matching: find.byType(EchoCanvasGroup),
      );
      final favoritesRect = tester.getRect(favoritesGroup);
      final songsShortcut = find.ancestor(
        of: find.text('收藏歌曲'),
        matching: find.byType(EchoPressable),
      );
      final albumsShortcut = find.ancestor(
        of: find.text('收藏专辑'),
        matching: find.byType(EchoPressable),
      );
      final artistsShortcut = find.ancestor(
        of: find.text('收藏歌手'),
        matching: find.byType(EchoPressable),
      );
      expect(tester.getRect(songsShortcut).left, favoritesRect.left);
      expect(tester.getRect(artistsShortcut).right, favoritesRect.right);
      expect(
        tester.widget<EchoPressable>(songsShortcut).borderRadius,
        const BorderRadius.horizontal(left: sceneCorner),
      );
      expect(
        tester.widget<EchoPressable>(albumsShortcut).borderRadius,
        BorderRadius.zero,
      );
      expect(
        tester.widget<EchoPressable>(artistsShortcut).borderRadius,
        const BorderRadius.horizontal(right: sceneCorner),
      );

      final playlistsGroup = find.descendant(
        of: find.byType(LibraryPlaylistsSection),
        matching: find.byType(EchoCanvasGroup),
      );
      final playlistsRect = tester.getRect(playlistsGroup);
      final firstRow = find.ancestor(
        of: find.text('歌单 0'),
        matching: find.byType(EchoPressable),
      );
      final secondRow = find.ancestor(
        of: find.text('歌单 1'),
        matching: find.byType(EchoPressable),
      );
      final moreRow = find.ancestor(
        of: find.text('更多歌单'),
        matching: find.byType(EchoPressable),
      );
      expect(tester.getRect(firstRow).left, playlistsRect.left);
      expect(tester.getRect(firstRow).right, playlistsRect.right);
      expect(tester.getRect(firstRow).top, playlistsRect.top);
      expect(
        tester.widget<EchoPressable>(firstRow).borderRadius,
        const BorderRadius.vertical(top: sceneCorner),
      );
      expect(
        tester.widget<EchoPressable>(secondRow).borderRadius,
        BorderRadius.zero,
      );
      expect(tester.getRect(moreRow).bottom, playlistsRect.bottom);
      expect(
        tester.widget<EchoPressable>(moreRow).borderRadius,
        const BorderRadius.vertical(bottom: sceneCorner),
      );
    },
  );
}
