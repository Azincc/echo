import 'package:echoes/data/models/song.dart';
import 'package:echoes/providers/player/media_item_artwork.dart';
import 'package:flutter_cache_manager/file.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Cache extends Mock implements BaseCacheManager {}

class _ImageFile extends Mock implements File {}

void main() {
  late _Cache cache;
  late File file;
  final fileUri = Uri.file('/cache/art.jpg');

  setUp(() {
    cache = _Cache();
    file = _ImageFile();
    when(() => file.uri).thenReturn(fileUri);
    when(() => cache.getFileFromCache(any())).thenAnswer((_) async => null);
  });

  test(
    'a signed server cover can be restored offline only in its library',
    () async {
      final song = Song(id: 'track', title: 'Song', coverArt: 'cover');
      const url = 'https://music.test/rest/getCoverArt?id=cover&t=token';
      final key = playerArtworkCacheKey('library-a', 'cover');
      when(
        () => cache.getSingleFile(url, key: key),
      ).thenAnswer((_) async => file);
      final playing = await loadMediaItemArtwork(
        song: song,
        libraryId: 'library-a',
        cache: cache,
        serverCoverUrl: (id) {
          expect(id, 'cover');
          return url;
        },
        cacheOnly: false,
      );
      expect(playing, fileUri);
      verify(() => cache.getSingleFile(url, key: key)).called(1);

      when(() => cache.getFileFromCache(key)).thenAnswer(
        (_) async => FileInfo(file, FileSource.Cache, DateTime(2000), url),
      );
      Future<Uri?> restore(String library) => loadMediaItemArtwork(
        song: song,
        libraryId: library,
        cache: cache,
        serverCoverUrl: (_) => fail('Restoring a queue must work offline'),
        cacheOnly: true,
      );
      expect(await restore('library-a'), fileUri);
      expect(await restore('library-b'), isNull);
      verifyNever(() => cache.getSingleFile(any(), key: any(named: 'key')));
    },
  );

  test('downloaded and preview tracks use their own artwork URLs', () async {
    const url = 'https://images.test/cover.jpg';
    when(
      () => cache.getSingleFile(url, key: url),
    ).thenAnswer((_) async => file);
    for (final song in [
      Song(id: 'download', title: 'Song', coverArt: 'trusted-url:$url'),
      Song(
        id: 'preview',
        title: 'Song',
        isPreview: true,
        previewCoverUrl: url,
        coverArt: 'fallback',
      ),
    ]) {
      expect(
        await loadMediaItemArtwork(
          song: song,
          libraryId: 'library',
          cache: cache,
          serverCoverUrl: (_) => fail('External artwork is already resolved'),
          cacheOnly: false,
        ),
        fileUri,
      );
    }
  });
}
