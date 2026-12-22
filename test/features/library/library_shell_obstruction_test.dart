import 'dart:async';

import 'package:dio/dio.dart';
import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/album.dart';
import 'package:echoes/data/models/artist.dart';
import 'package:echoes/data/models/playlist.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/repositories/music_repository.dart';
import 'package:echoes/features/library/pages/album_detail_page.dart';
import 'package:echoes/features/library/pages/album_list_page.dart';
import 'package:echoes/features/library/pages/artist_detail_page.dart';
import 'package:echoes/features/library/pages/artist_list_page.dart';
import 'package:echoes/features/library/pages/playlist_detail_page.dart';
import 'package:echoes/features/library/pages/song_list_page.dart';
import 'package:echoes/features/library/widgets/library_alphabet_index.dart';
import 'package:echoes/features/library/widgets/library_collection_components.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:echoes/providers/playlist_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../helpers/mocks.dart';
import '../player/test_player_notifier.dart';

const _obstruction = 120.0;
final _expectedBottomSpace = EchoSpacing.standard.xxl + _obstruction;

final _song = Song(
  id: 'song-1',
  title: 'Song',
  artist: 'Artist',
  artistId: 'artist-1',
  album: 'Album',
  albumId: 'album-1',
  duration: 180,
);

final _album = Album(
  id: 'album-1',
  name: 'Album',
  artist: 'Artist',
  artistId: 'artist-1',
  songCount: 1,
  duration: 180,
);

final _artist = Artist(id: 'artist-1', name: 'Artist', albumCount: 1);

final _playlist = Playlist(
  id: 'playlist-1',
  name: 'Playlist',
  songCount: 1,
  duration: 180,
  songs: <Song>[_song],
);

Future<void> _pumpPage(
  WidgetTester tester, {
  required Widget page,
  required List<Override> overrides,
  Size viewport = const Size(800, 1200),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final connectivityMonitor = ConnectivityMonitor(AddressPool(Dio()));
  addTearDown(connectivityMonitor.stop);

  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        libraryRepositoryProvider.overrideWithValue(EmptyLibraryRepository()),
        connectivityMonitorProvider.overrideWithValue(connectivityMonitor),
        ...overrides,
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: EchoShellObstructionScope(bottom: _obstruction, child: page),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectSpacer(WidgetTester tester, String key) {
  final spacer = tester.widget<SizedBox>(find.byKey(ValueKey<String>(key)));
  expect(spacer.height, _expectedBottomSpace);
  expect(tester.takeException(), isNull);
}

void _expectListPadding(WidgetTester tester, String key) {
  final list = tester.widget<ScrollablePositionedList>(
    find.byKey(ValueKey(key)),
  );
  expect(list.padding?.bottom, _expectedBottomSpace);
  expect(list.padding?.top, tester.getSize(find.byType(EchoTopBar)).height);
  expect(
    tester.getTopLeft(find.byKey(ValueKey(key))).dy,
    tester.getTopLeft(find.byType(EchoTopBar)).dy,
  );
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('song retry shows loading until the catalog has usable rows', (
    tester,
  ) async {
    var loaded = false;
    var pending = Completer<List<Song>>();
    await _pumpPage(
      tester,
      page: const SongListPage(),
      overrides: [
        allSongsLoadFailedProvider.overrideWith((_) => true),
        allSongsProvider.overrideWith((_) {
          if (loaded) return pending.future;
          loaded = true;
          return Future.value(<Song>[]);
        }),
        playerProvider.overrideWith((_) => _CollectionPlayer()),
      ],
    );

    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(find.byType(EchoMediaListSkeleton), findsOneWidget);
    expect(find.text('歌曲加载失败'), findsNothing);
    pending.complete([_song]);
    await tester.pumpAndSettle();
    expect(find.text(_song.title), findsOneWidget);

    pending = Completer<List<Song>>();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SongListPage)),
      listen: false,
    );
    container.invalidate(allSongsProvider);
    await tester.pump();
    expect(find.text(_song.title), findsOneWidget);
    expect(find.byType(EchoMediaListSkeleton), findsNothing);
    pending.complete([_song]);
    await tester.pumpAndSettle();
  });

  testWidgets('album detail keeps its base spacer above shell chrome', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      page: const AlbumDetailPage(albumId: 'album-1'),
      overrides: <Override>[
        albumDetailProvider('album-1').overrideWith(
          (ref) async => AlbumDetail(album: _album, songs: <Song>[_song]),
        ),
      ],
    );

    _expectSpacer(tester, 'album-detail-bottom-spacer');
  });

  testWidgets('artist sections follow taps and swipes above shell chrome', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      page: const ArtistDetailPage(artistId: 'artist-1'),
      overrides: <Override>[
        artistDetailProvider('artist-1').overrideWith(
          (ref) async => ArtistDetail(
            artist: _artist,
            albums: <Album>[_album],
            songs: <Song>[_song],
          ),
        ),
        topSongsByArtistProvider(
          'Artist',
        ).overrideWith((ref) async => <Song>[]),
      ],
    );

    _expectSpacer(tester, 'artist-detail-bottom-spacer');
    final view = find.byType(TabBarView);
    final tabs = DefaultTabController.of(
      tester.element(find.byType(EchoSegmentedControl)),
    );
    final gesture = await tester.startGesture(tester.getCenter(view));
    final width = tester.getSize(view).width;
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.moveBy(Offset(-width * 0.35, 0));
    await tester.pump();
    expect(tabs.animation!.value, inExclusiveRange(0.2, 0.6));
    await gesture.moveBy(Offset(-width * 0.35, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tabs.index, 1);
    expect(find.text('Album').hitTestable(), findsOneWidget);
    await tester.tap(find.text('歌曲'));
    await tester.pumpAndSettle();
    expect(tabs.index, 0);
    expect(find.text('所有歌曲').hitTestable(), findsOneWidget);
  });

  testWidgets('a collapsed artist keeps the first album below both headers', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      viewport: const Size(390, 800),
      page: const ArtistDetailPage(artistId: 'artist-1'),
      overrides: [
        artistDetailProvider('artist-1').overrideWith(
          (_) async => ArtistDetail(
            artist: _artist,
            albums: [_album],
            songs: [
              for (var i = 0; i < 25; i++)
                Song(id: 'row-$i', title: '歌曲 $i', duration: 80),
            ],
          ),
        ),
        topSongsByArtistProvider('Artist').overrideWith((_) async => <Song>[]),
      ],
    );
    await tester.drag(find.byType(NestedScrollView), const Offset(0, -680));
    await tester.pumpAndSettle();
    final segments = find.byType(EchoSegmentedControl);
    final pinned = tester.getRect(segments);
    final bar = find.byType(EchoTopBar);
    expect(tester.widget<EchoTopBar>(bar).title, 'Artist');
    expect(pinned.top, greaterThanOrEqualTo(tester.getBottomLeft(bar).dy));
    await tester.tap(find.text('专辑'));
    await tester.pumpAndSettle();
    expect(tester.getRect(segments), pinned);
    expect(
      tester.getTopLeft(find.text('Album')).dy,
      greaterThan(pinned.bottom),
    );
    expect(find.text('Album').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('playlist detail keeps its base spacer above shell chrome', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      page: const PlaylistDetailPage(playlistId: 'playlist-1'),
      overrides: <Override>[
        playlistDetailProvider(
          'playlist-1',
        ).overrideWith((ref) async => _playlist),
      ],
    );

    _expectSpacer(tester, 'playlist-detail-bottom-spacer');
  });

  testWidgets('album collection adds the shell obstruction to list padding', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      page: const AlbumListPage(),
      overrides: <Override>[
        allAlbumsProvider.overrideWith(
          (ref) async => [
            _album,
            Album(id: 'z', name: 'Zulu', songCount: 1, duration: 180),
          ],
        ),
      ],
    );

    _expectListPadding(tester, 'album-list-scroll');
    expect(find.bySemanticsLabel('按首字母跳转'), findsOneWidget);
  });

  testWidgets('artist collection uses the shared auto-hiding A-Z rail', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      page: const ArtistListPage(),
      overrides: <Override>[
        allArtistsProvider.overrideWith(
          (ref) async => [_artist, Artist(id: 'z', name: 'Zulu')],
        ),
      ],
    );

    _expectListPadding(tester, 'artist-list-scroll');
    final index = tester.widget<LibraryAlphabetIndex>(
      find.byType(LibraryAlphabetIndex),
    );
    expect(index.mode, LibraryAlphabetIndexMode.floating);
    expect(index.tags, ['A', 'Z']);
  });

  testWidgets('song collection jumps by letter and plays the displayed order', (
    tester,
  ) async {
    final last = Song(id: 'z', title: 'Zulu', duration: 1);
    final songs = [
      last,
      for (var i = 0; i < 90; i++)
        Song(id: 'a$i', title: 'Alpha $i', duration: i + 2),
    ];
    final player = _CollectionPlayer();
    var loads = 0;
    await _pumpPage(
      tester,
      page: const SongListPage(),
      viewport: const Size(1600, 1000),
      overrides: <Override>[
        allSongsProvider.overrideWith((ref) async {
          loads++;
          return songs;
        }),
        playerProvider.overrideWith((ref) => player),
      ],
    );

    _expectListPadding(tester, 'song-list-alphabetical-scroll');
    final index = tester.widget<LibraryAlphabetIndex>(
      find.byType(LibraryAlphabetIndex),
    );
    expect(index.mode, LibraryAlphabetIndexMode.external);
    expect(index.tags, ['A', 'Z']);
    expect(find.text('Zulu').hitTestable(), findsNothing);
    await tester.tap(find.text('Z'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zulu').hitTestable());
    expect(player.songs.last, same(last));
    expect(player.startIndex, 90);

    await tester.tap(find.bySemanticsLabel('歌曲排序：字母 A-Z'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('时长从短到长'));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryAlphabetIndex), findsNothing);
    await tester.tap(find.text('Zulu').hitTestable());
    expect(player.songs.first, same(last));
    expect(player.startIndex, 0);
    expect(loads, 1);
    expect(tester.takeException(), isNull);
  });
}

class _CollectionPlayer extends TestPlayerNotifier {
  _CollectionPlayer() : super(PlayerState());
  List<Song> songs = [];
  int? startIndex;

  @override
  Future<void> playQueue(
    List<Song> songs, {
    int startIndex = 0,
    bool albumQueue = false,
    String? sourceLabel,
  }) async {
    this.songs = songs;
    this.startIndex = startIndex;
  }
}
