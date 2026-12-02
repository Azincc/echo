import 'package:echoes/data/models/song.dart';
import 'package:echoes/providers/song_history_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'recent songs keep play order, metadata and library across restarts',
    () async {
      SharedPreferences.setMockInitialValues({});
      final firstRun = ProviderContainer();
      final home = firstRun.read(songHistoryProvider('home').notifier);
      final work = firstRun.read(songHistoryProvider('work').notifier);
      final songA = Song(id: '1', title: 'A');
      final songB = Song(id: '2', title: 'B');
      await Future.wait([
        home.record(songA),
        home.record(songB),
        work.record(Song(id: '1', title: 'Other library')),
        home.record(songA),
        home.record(Song(id: 'preview', title: 'Preview', isPreview: true)),
      ]);
      firstRun.dispose();

      final nextRun = ProviderContainer();
      addTearDown(nextRun.dispose);
      final homeSongs = await nextRun.read(songHistoryProvider('home').future);
      final workSongs = await nextRun.read(songHistoryProvider('work').future);
      expect(homeSongs.map((song) => song.title), ['A', 'B']);
      expect(workSongs.map((song) => song.title), ['Other library']);
    },
  );
}
