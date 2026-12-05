import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/core/utils/toast_notifier.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/repositories/metadata_cache_repository.dart';
import 'package:echoes/data/repositories/music_repository.dart';
import 'package:echoes/data/repositories/playlist_repository.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/metadata_cache_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/playlist_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Cache extends Mock implements MetadataCacheRepository {}

class _Music extends Mock implements MusicRepository {}

class _Playlists extends Mock implements PlaylistRepository {}

void main() {
  testWidgets('background loads report only cache misses to their pages', (
    tester,
  ) async {
    final cache = _Cache();
    when(() => cache.getRecentAlbums('lib')).thenAnswer((_) async => []);
    when(() => cache.getPlaylists('lib')).thenAnswer((_) async => null);
    final container = ProviderContainer(
      overrides: [
        activeLibraryProvider.overrideWithValue(
          MusicLibrary(
            id: 'lib',
            name: 'Library',
            createdAt: DateTime(2025),
            updatedAt: DateTime(2025),
          ),
        ),
        ensureActiveAddressProvider.overrideWith(
          (_) async => throw StateError('offline'),
        ),
        musicRepositoryProvider.overrideWithValue(_Music()),
        playlistRepositoryProvider.overrideWithValue(_Playlists()),
        metadataCacheRepositoryProvider.overrideWithValue(cache),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: rootScaffoldMessengerKey,
        theme: AppTheme.light(),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    );
    container.listen(playlistsProvider, (_, _) {});
    expect(await container.read(recentAlbumsProvider.future), isEmpty);
    expect(await container.read(playlistsProvider.future), isEmpty);
    expect(container.read(recentAlbumsLoadFailedProvider), isFalse);
    expect(container.read(playlistsLoadFailedProvider), isTrue);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });
}
