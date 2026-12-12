import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/playlist.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/repositories/playlist_repository.dart';
import 'package:echoes/features/library/widgets/add_to_playlist_sheet.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/library_recents_provider.dart';
import 'package:echoes/providers/playlist_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repository extends Mock implements PlaylistRepository {}

void main() {
  testWidgets(
    'create with first track, remember locally and confirm duplicates',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final repository = _Repository();
      final song = Song(id: 's1', title: '歌曲');
      final playlist = Playlist(
        id: 'p1',
        name: '通勤',
        songCount: 1,
        duration: 125,
        songs: [song],
      );
      final existing = <Playlist>[];
      when(
        () => repository.createPlaylist(name: '通勤', songIds: ['s1']),
      ).thenAnswer((_) async {
        existing.add(playlist);
        return playlist;
      });
      when(
        () => repository.getPlaylist('p1'),
      ).thenAnswer((_) async => playlist);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeLibraryProvider.overrideWithValue(
              MusicLibrary(
                id: 'lib',
                name: '本库',
                createdAt: DateTime(2026),
                updatedAt: DateTime(2026),
              ),
            ),
            playlistRepositoryProvider.overrideWithValue(repository),
            playlistsProvider.overrideWith((_) async => existing),
            ensureActiveAddressProvider.overrideWithValue(
              () async => const ServerAddress(
                id: 'server',
                libraryId: 'lib',
                label: 'Test',
                url: 'https://example.test',
                priority: 0,
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showAddToPlaylistSheet(context: context, songs: [song]),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建歌单并加入'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '通勤');
      await tester.tap(find.text('创建并加入'));
      await tester.pumpAndSettle();
      expect(existing.single, playlist);
      final container = ProviderScope.containerOf(
        tester.element(find.text('打开')),
        listen: false,
      );
      expect(
        await container.read(
          libraryRecentsProvider(('other', LibraryRecents.playlist)).future,
        ),
        isEmpty,
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('1 首 · 最近使用'), findsOneWidget);
      await tester.tap(find.text('通勤'));
      await tester.pumpAndSettle();
      expect(find.text('歌单中已有这首歌曲。'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      verifyNever(
        () => repository.updatePlaylist(playlistId: 'p1', songIdsToAdd: ['s1']),
      );
    },
  );
}
