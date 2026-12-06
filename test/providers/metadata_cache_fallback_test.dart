import 'dart:async';

import 'package:dio/dio.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/core/utils/toast_notifier.dart';
import 'package:echoes/data/models/album.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/data/models/song.dart';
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
import 'package:shared_preferences/shared_preferences.dart';

class _Cache extends Mock implements MetadataCacheRepository {}

class _Music extends Mock implements MusicRepository {}

class _Playlists extends Mock implements PlaylistRepository {}

class _StartupPool extends AddressPool {
  _StartupPool(super.dio, {super.onActiveAddressChanged});

  final ping = Completer<ServerAddressStatus>();

  @override
  Future<ServerAddress> probeAddress(ServerAddress address) async =>
      address.copyWith(status: await ping.future);
}

void main() {
  test(
    'home sections load when the first LAN probe publishes its route',
    () async {
      SharedPreferences.setMockInitialValues({});
      const lan = ServerAddress(
        id: 'lan',
        libraryId: 'lib',
        label: 'LAN',
        url: 'http://192.168.1.5',
        priority: 0,
      );
      final music = _Music();
      final album = Album(
        id: 'album',
        name: 'Album',
        songCount: 1,
        duration: 90,
      );
      final song = Song(id: 'song', title: 'Song');
      when(
        () => music.getAlbumList(type: 'recent', size: 10),
      ).thenAnswer((_) async => [album]);
      when(
        () => music.getRandomSongs(size: 20),
      ).thenAnswer((_) async => [song]);
      final dio = Dio();
      addTearDown(dio.close);
      late final _StartupPool pool;
      final container = ProviderContainer(
        overrides: [
          activeLibraryProvider.overrideWithValue(
            MusicLibrary(
              id: 'lib',
              name: 'Library',
              addresses: [lan],
              createdAt: DateTime(2025),
              updatedAt: DateTime(2025),
            ),
          ),
          addressPoolProvider.overrideWith(
            (ref) => pool = _StartupPool(
              dio,
              onActiveAddressChanged: (address) => scheduleMicrotask(() {
                ref.read(activeAddressProvider.notifier).state = address;
              }),
            ),
          ),
          musicRepositoryProvider.overrideWithValue(music),
        ],
      );
      addTearDown(container.dispose);
      final recent = container.listen(recentAlbumsProvider, (_, _) {});
      final random = container.listen(randomSongsProvider, (_, _) {});
      expect(recent.read().isLoading, isTrue);
      expect(random.read().isLoading, isTrue);

      pool.ping.complete(ServerAddressStatus.ok);
      await container.pump();
      expect(await container.read(recentAlbumsProvider.future), [album]);
      expect(await container.read(randomSongsProvider.future), [song]);
      expect(container.read(activeAddressProvider)?.id, lan.id);
    },
  );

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
        ensureActiveAddressProvider.overrideWithValue(
          () async => throw StateError('offline'),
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
