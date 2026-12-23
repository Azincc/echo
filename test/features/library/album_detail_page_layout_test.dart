import 'dart:async';

import 'package:dio/dio.dart';
import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/album.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/repositories/music_repository.dart';
import 'package:echoes/features/library/pages/album_detail_page.dart';
import 'package:echoes/features/library/pages/album_list_page.dart';
import 'package:echoes/features/library/widgets/media_detail_components.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:echoes/widgets/cover_art_image.dart';
import 'package:echoes/widgets/song_list_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/mocks.dart';
import '../player/test_player_notifier.dart';

void main() {
  testWidgets(
    'compact album header leaves three tracks visible at first paint',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final connectivityMonitor = ConnectivityMonitor(AddressPool(Dio()));
      addTearDown(connectivityMonitor.stop);

      final songs = List<Song>.generate(
        5,
        (index) => Song(
          id: 'song-${index + 1}',
          title: '第 ${index + 1} 首歌曲',
          artist: '测试歌手',
          album: '紧凑专辑',
          albumId: 'album-1',
          track: index + 1,
          duration: 180,
        ),
      );
      final album = Album(
        id: 'album-1',
        name: '紧凑专辑',
        artist: '测试歌手',
        songCount: songs.length,
        duration: 900,
        year: 2026,
        genre: '流行',
      );

      final pendingDetail = Completer<AlbumDetail>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            playerProvider.overrideWith(
              (ref) => TestPlayerNotifier(PlayerState()),
            ),
            libraryRepositoryProvider.overrideWithValue(
              EmptyLibraryRepository(),
            ),
            connectivityMonitorProvider.overrideWithValue(connectivityMonitor),
            albumDetailProvider(
              album.id,
            ).overrideWith((ref) => pendingDetail.future),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 44, bottom: 34),
              ),
              child: AlbumDetailPage(
                albumId: album.id,
                initialSong: songs.first,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final initialCover = tester.getRect(find.byType(MediaDetailArtwork));
      expect(initialCover.shortestSide, 112);
      expect(find.text(album.name), findsOneWidget);
      expect(find.text('0 首'), findsNothing);
      expect(find.text('0:00'), findsNothing);
      expect(find.byType(MediaDetailLoadingSliver), findsOneWidget);
      pendingDetail.complete(AlbumDetail(album: album, songs: songs));
      await tester.pumpAndSettle();

      expect(tester.getRect(find.byType(MediaDetailArtwork)), initialCover);
      expect(find.text('5 首'), findsOneWidget);

      final thirdTrack = find.ancestor(
        of: find.text('第 3 首歌曲'),
        matching: find.byType(SongListItem),
      );
      expect(thirdTrack, findsOneWidget);

      const miniPlayerAndNavigationHeight = 182.0;
      final visibleBottom =
          tester.view.physicalSize.height - miniPlayerAndNavigationHeight;
      expect(
        tester.getRect(thirdTrack).bottom,
        lessThanOrEqualTo(visibleBottom),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'album grid Hero flies to the loading header and survives the detail response',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final monitor = ConnectivityMonitor(AddressPool(Dio()));
      addTearDown(monitor.stop);
      final album = Album(
        id: 'album-1',
        name: '列表中的专辑',
        artist: '测试歌手',
        songCount: 30,
        duration: 5400,
      );
      final response = Completer<AlbumDetail>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(
              (ref) => TestPlayerNotifier(PlayerState()),
            ),
            libraryRepositoryProvider.overrideWithValue(
              EmptyLibraryRepository(),
            ),
            connectivityMonitorProvider.overrideWithValue(monitor),
            allAlbumsProvider.overrideWith((ref) async => [album]),
            albumDetailProvider(
              album.id,
            ).overrideWith((ref) => response.future),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AlbumListPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tag = tester.widget<Hero>(find.byType(Hero)).tag;
      final thumbnail = tester.widget<CoverArtImage>(
        find.byType(CoverArtImage),
      );
      await tester.tap(find.text(album.name));
      await tester.pump();

      // Flutter lays out the incoming route offstage for the first Hero frame.
      final page = find.byType(AlbumDetailPage, skipOffstage: false);
      final destination = find.descendant(
        of: page,
        matching: find.byWidgetPredicate(
          (w) => w is Hero && w.tag == tag,
          skipOffstage: false,
        ),
      );
      final heroElement = tester.element(destination);
      expect(
        find.descendant(
          of: page,
          matching: find.text(album.name, skipOffstage: false),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: page,
          matching: find.byType(EchoSkeleton, skipOffstage: false),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: find.descendant(
            of: page,
            matching: find.byType(
              MediaDetailHeaderSurface,
              skipOffstage: false,
            ),
          ),
          matching: find.byType(EchoSkeleton, skipOffstage: false),
        ),
        findsNothing,
      );

      // During the flight the artwork is painted by the Navigator's overlay.
      await tester.pump(const Duration(milliseconds: 80));
      final artwork = find.byWidgetPredicate(
        (w) => w is CoverArtImage && w.semanticLabel == '${album.name} 封面',
      );
      expect(artwork, findsOneWidget);
      expect(
        tester.widget<CoverArtImage>(artwork).requestSize,
        thumbnail.requestSize,
      );
      expect(find.ancestor(of: artwork, matching: page), findsNothing);
      expect(
        find.ancestor(of: artwork, matching: find.byType(AlbumListPage)),
        findsNothing,
      );

      response.complete(
        AlbumDetail(
          album: album,
          songs: [
            for (var i = 1; i <= album.songCount; i++)
              Song(id: 'track-$i', title: '第 $i 首歌曲', duration: 180),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.element(destination), same(heroElement));
      expect(find.ancestor(of: artwork, matching: page), findsOneWidget);
      expect(find.text('第 1 首歌曲'), findsOneWidget);
      expect(find.byType(EchoSkeleton), findsNothing);

      final toolbar = find.byType(EchoTopBar);
      final scroll = find.byType(CustomScrollView);
      final restingBounds = tester.getRect(toolbar);
      String toolbarTitle() => tester.widget<EchoTopBar>(toolbar).title;
      double backdropDepth() => tester
          .widget<EchoHeaderBackdrop>(
            find.ancestor(
              of: toolbar,
              matching: find.byType(EchoHeaderBackdrop),
            ),
          )
          .depth;

      expect(tester.getTopLeft(scroll).dy, restingBounds.top);
      expect(backdropDepth(), 0);

      expect(toolbarTitle(), '专辑');
      expect(
        tester.getTopLeft(find.text('第 1 首歌曲')).dy,
        greaterThan(restingBounds.bottom),
      );
      await tester.drag(scroll, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(toolbarTitle(), album.name);
      expect(backdropDepth(), 1);
      expect(tester.getRect(toolbar), restingBounds);
      expect(
        tester.getTopLeft(find.text('第 1 首歌曲')).dy,
        lessThan(restingBounds.bottom),
      );
      await tester.drag(scroll, const Offset(0, 650));
      await tester.pumpAndSettle();
      expect(toolbarTitle(), '专辑');
      expect(backdropDepth(), 0);
      expect(tester.getRect(toolbar), restingBounds);
      expect(tester.takeException(), isNull);
    },
  );
}
