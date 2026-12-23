import 'package:echoes/data/models/album.dart';
import 'package:echoes/data/models/playlist.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/repositories/metadata_cache_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test(
    'a catalog read sees the latest complete write for its library',
    () async {
      final repository = MetadataCacheRepository();
      final old = Song(id: 'a', title: 'First title');
      final revised = old.copyWith(title: 'Revised title');
      final oldWrite = repository.cacheAllSongs('main', [old]);
      final newWrite = repository.cacheAllSongs('main', [revised]);
      final otherWrite = repository.cacheAllSongs('other', [old]);
      expect(
        (await repository.getAllSongs('main'))!.single.title,
        revised.title,
      );
      expect((await repository.getAllSongs('other'))!.single.title, old.title);
      await Future.wait([oldWrite, newWrite, otherWrite]);
    },
  );

  test(
    'album snapshots retain order and unstarred entries during a refresh',
    () async {
      final repository = MetadataCacheRepository();
      final first = Album(id: 'a', name: 'A', songCount: 1, duration: 100);
      final starred = Album.fromJson({
        ...first.toJson(),
        'id': 'b',
        'starred': '2026-01-01',
      });
      final oldWrite = repository.cacheAllAlbums('main', [first]);
      final latestWrite = repository.cacheAllAlbums('main', [starred, first]);
      final restored = await repository.getAllAlbums('main');
      expect(restored!.map((album) => album.id), ['b', 'a']);
      expect(restored.map((album) => album.starred), [true, false]);
      await Future.wait([oldWrite, latestWrite]);
    },
  );

  test('song removal repairs detail and summary caches', () async {
    final repository = MetadataCacheRepository();
    final songs = <Song>[
      Song(id: 'song-a', title: 'A', duration: 100),
      Song(id: 'song-b', title: 'B', duration: 200),
      Song(id: 'song-c', title: 'C', duration: 300),
    ];
    final playlist = Playlist(
      id: 'playlist-1',
      name: 'Cached playlist',
      songCount: songs.length,
      duration: 600,
      songs: songs,
    );
    await repository.cachePlaylistDetail('library-1', playlist);
    await repository.cachePlaylists('library-1', <Playlist>[
      Playlist(
        id: playlist.id,
        name: playlist.name,
        songCount: playlist.songCount,
        duration: playlist.duration,
      ),
    ]);

    await repository.cachePlaylistSongRemoval(
      libraryId: 'library-1',
      playlist: playlist,
      removedIndexes: <int>{1},
    );

    final detail = await repository.getPlaylistDetail('library-1', playlist.id);
    final summaries = await repository.getPlaylists('library-1');
    expect(detail, isNotNull);
    expect(detail!.songs!.map((song) => song.id), <String>['song-a', 'song-c']);
    expect(detail.songCount, 2);
    expect(detail.duration, 400);
    expect(summaries, isNotNull);
    expect(summaries!.single.songCount, 2);
    expect(summaries.single.duration, 400);
  });
}
