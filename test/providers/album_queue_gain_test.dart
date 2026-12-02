import 'package:echoes/data/models/song.dart';
import 'package:echoes/providers/player/player_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('smart gain distinguishes album, mixed, shuffled and edited queues', () {
    Song track(int disc, int number) => Song(
      id: '$disc-$number',
      title: 'Track $number',
      albumId: 'album',
      discNumber: disc,
      track: number,
    );
    final tracks = [track(1, 1), track(1, 2), track(2, 1), track(2, 2)];
    final album = PlayerState().copyWith(queue: tracks, albumQueue: true);
    expect(album.prefersAlbumGain, isTrue);
    expect(PlayerState().copyWith(queue: tracks).prefersAlbumGain, isFalse);
    expect(album.copyWith(shuffleEnabled: true).prefersAlbumGain, isFalse);
    expect(album.copyWith(queue: tracks.sublist(1)).prefersAlbumGain, isTrue);
    expect(
      album.copyWith(queue: tracks.reversed.toList()).prefersAlbumGain,
      isFalse,
    );
    expect(
      album
          .copyWith(
            queue: [
              tracks.first,
              tracks[1].copyWith(albumId: 'other'),
            ],
          )
          .prefersAlbumGain,
      isFalse,
    );
    expect(
      album.copyWith(queue: [tracks.first, track(1, 3)]).prefersAlbumGain,
      isFalse,
    );
  });

  test(
    'untagged album tracks retain the order supplied by the album endpoint',
    () {
      final songs = [
        for (final id in ['a', 'b', 'c']) Song(id: id, title: id),
      ];
      final album = PlayerState().copyWith(queue: songs, albumQueue: true);
      expect(album.prefersAlbumGain, isTrue);
      expect(album.copyWith(queue: songs.sublist(1)).prefersAlbumGain, isTrue);
      expect(
        album.copyWith(queue: [songs.last, songs.first]).prefersAlbumGain,
        isFalse,
      );
    },
  );
}
