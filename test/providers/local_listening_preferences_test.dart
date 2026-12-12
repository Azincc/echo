import 'package:echoes/data/models/lyrics_line.dart';
import 'package:echoes/data/models/playlist.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/models/structured_lyrics.dart';
import 'package:echoes/providers/discover_mix_provider.dart';
import 'package:echoes/providers/home_pins_provider.dart';
import 'package:echoes/providers/lyric_calibration_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'lyric timing is independent of the cache, song, library and revised timelines',
    () async {
      StructuredLyrics lyrics(int time) => StructuredLyrics(
        synced: true,
        lines: [LyricsLine(startMs: time, value: 'line')],
      );
      final key = lyricCalibrationKey('library', 'song', lyrics(20))!;
      expect(
        lyricCalibrationKey(
          'library',
          'song',
          StructuredLyrics(synced: false, lines: lyrics(20).lines),
        ),
        isNull,
      );
      final first = ProviderContainer();
      final timing = lyricCalibrationProvider(key);
      final sub = first.listen(timing, (_, _) {});
      expect(await first.read(timing.future), 0);
      final changes = first.read(timing.notifier);
      await Future.wait([
        changes.adjust(deltaMs: -500),
        changes.adjust(deltaMs: -500),
      ]);
      expect(sub.read().requireValue, -1000);
      sub.close();
      first.dispose();
      final second = ProviderContainer();
      addTearDown(second.dispose);
      second.listen(timing, (_, _) {});
      expect(await second.read(timing.future), -1000);
      for (final other in [
        lyricCalibrationKey('other', 'song', lyrics(20)),
        lyricCalibrationKey('library', 'song2', lyrics(20)),
        lyricCalibrationKey('library', 'song', lyrics(55)),
      ]) {
        expect(await second.read(lyricCalibrationProvider(other!).future), 0);
      }
      await second.read(timing.notifier).adjust();
      expect((await SharedPreferences.getInstance()).containsKey(key), isFalse);
    },
  );

  test(
    'shortcuts follow playlist edits without following library switches',
    () async {
      final home = HomePinsNotifier('home');
      final playlist = HomePin.playlist(
        Playlist(id: 'mix', name: '旧名', songCount: 0, duration: 0),
      );
      await home.setPinned(playlist, true);
      await home.updatePlaylist('mix', name: '新名');
      home.dispose();
      final other = HomePinsNotifier('other');
      await other.loaded;
      expect(other.state, isEmpty);
      other.dispose();
      final again = HomePinsNotifier('home');
      await again.loaded;
      expect(again.state.single.name, '新名');
      await again.updatePlaylist('mix');
      expect(again.state, isEmpty);
      again.dispose();
    },
  );

  test(
    'revisit requires evidence of a play and excludes recent songs and duplicates',
    () {
      final songs = [
        Song(id: 'a', title: 'A', playCount: 5),
        Song(id: 'b', title: 'B'),
        Song(id: 'c', title: 'C', playCount: 1),
      ];
      final list = [...songs, songs.last];
      expect(
        selectUnrecentSongs(list, [songs.first], playedOnly: false),
        songs.skip(1),
      );
      expect(selectUnrecentSongs(list, [songs.first], playedOnly: true), [
        songs.last,
      ]);
    },
  );
}
