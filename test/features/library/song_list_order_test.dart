import 'package:echoes/data/models/song.dart';
import 'package:echoes/features/library/utils/library_sorting.dart';
import 'package:echoes/features/library/utils/song_list_order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'indexes a large library by initial and retains each original song',
    () async {
      final songs = [
        Song(id: 'duplicate', title: '竹', coverArt: 'one'),
        Song(id: 'number', title: '20'),
        Song(id: 'duplicate', title: 'Alpha', coverArt: 'two'),
        Song(id: 'b', title: '冰'),
        Song(id: 'empty', title: ''),
        for (var index = 0; index < 200; index++)
          Song(id: 'b$index', title: 'Beta $index'),
      ];
      final order = await prepareSongListOrder(
        songs,
        SongSortOption.alphabeticalAsc,
      );

      expect(order.indexTags, ['A', 'B', 'Z', '#']);
      expect(order.firstIndexByTag, {'A': 0, 'B': 1, 'Z': 202, '#': 203});
      expect(order.songs[0], same(songs[2]));
      expect(order.songs[1], same(songs[3]));
      expect(order.songs[202], same(songs[0]));
      expect(order.songs.last, same(songs[4]));
    },
  );

  test('keeps the time, duration and descending title sort rules', () async {
    final songs = [
      Song(id: '1', title: '竹', duration: 10, created: DateTime(2025)),
      Song(id: '2', title: '夜', duration: 10, created: DateTime(2024)),
      Song(id: '3', title: 'song', artist: '乙'),
      Song(id: '4', title: 'Song', artist: '甲'),
    ];
    for (final option in SongSortOption.values.where(
      (o) => !o.usesAlphabeticalIndexBar,
    )) {
      final order = await prepareSongListOrder(songs, option);
      expect(order.songs, sortSongs(songs, option), reason: option.name);
      expect(order.indexTags, isEmpty);
    }
  });
}
