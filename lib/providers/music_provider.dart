import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/models/album.dart';
import '../data/models/artist.dart';
import '../data/models/song.dart';
import '../data/repositories/music_repository.dart';
import '../core/utils/logger.dart';
import 'package:echoes/providers/library_provider.dart';

import 'api_provider.dart';
import 'metadata_cache_provider.dart';

const _musicLogTag = 'MUSIC';

/// 音乐仓库 Provider
final musicRepositoryProvider = Provider<MusicRepository?>((ref) {
  final activeLib = ref.watch(activeLibraryProvider);
  if (activeLib == null) return null;
  final apiClient = ref.watch(subsonicApiClientProvider);
  return MusicRepository(apiClient);
});

final randomSongsLoadFailedProvider = StateProvider<bool>((ref) => false);
final recentAlbumsLoadFailedProvider = StateProvider<bool>((ref) => false);
final frequentAlbumsLoadFailedProvider = StateProvider<bool>((ref) => false);
final allSongsLoadFailedProvider = StateProvider<bool>((ref) => false);
final allAlbumsLoadFailedProvider = StateProvider<bool>((ref) => false);
final albumDetailLoadFailedProvider = StateProvider.family<bool, String>(
  (ref, albumId) => false,
);
final newestAlbumsLoadFailedProvider = StateProvider<bool>((ref) => false);
final allArtistsLoadFailedProvider = StateProvider<bool>((ref) => false);
final artistDetailLoadFailedProvider = StateProvider.family<bool, String>(
  (ref, artistId) => false,
);
final starredLoadFailedProvider = StateProvider<bool>((ref) => false);
final topSongsByArtistLoadFailedProvider = StateProvider.family<bool, String>(
  (ref, artistName) => false,
);
final searchLoadFailedProvider = StateProvider.autoDispose.family<bool, String>(
  (ref, query) => false,
);

// ---------------------------------------------------------------------------
// 通用辅助：远程获取 + 缓存回退
// ---------------------------------------------------------------------------

/// 通用的远程获取 + 缓存回退逻辑。
///
/// [label] 用于日志标识。
/// [fetch] 执行远程 API 调用。
/// [cacheWrite] 将远程结果写入缓存。
/// [cacheRead] 在远程失败时从缓存读取。
/// [failedProvider] 在无可用缓存时让当前页面显示重试入口。
/// [emptyValue] 远程和缓存都不可用时的默认空值。
Future<T> _fetchWithCacheFallback<T>({
  required Ref ref,
  required String label,
  required Future<T> Function() fetch,
  required Future<void> Function(T data) cacheWrite,
  required Future<T?> Function() cacheRead,
  required StateProvider<bool> failedProvider,
  required T emptyValue,
}) async {
  try {
    await ref.read(ensureActiveAddressProvider)();
    final data = await fetch();
    await cacheWrite(data);
    ref.read(failedProvider.notifier).state = false;
    Logger.infoWithTag(_musicLogTag, '$label loaded from remote');
    return data;
  } catch (e, stackTrace) {
    Logger.warnWithTag(_musicLogTag, '$label remote load failed', e);
    Logger.debugWithTag(
      _musicLogTag,
      '$label fallback stackTrace',
      null,
      stackTrace,
    );
    final cached = await cacheRead();
    if (cached != null) {
      ref.read(failedProvider.notifier).state = false;
      Logger.infoWithTag(_musicLogTag, '$label fallback to cache');
      return cached;
    }
    ref.read(failedProvider.notifier).state = true;
    Logger.warnWithTag(_musicLogTag, '$label cache miss');
    return emptyValue;
  }
}

// ---------------------------------------------------------------------------
// Provider 定义
// ---------------------------------------------------------------------------

/// 随机歌曲 Provider（保持数据，不自动释放）
final randomSongsProvider = FutureProvider<List<Song>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  final cache = ref.watch(metadataCacheRepositoryProvider);
  final libraryId = ref.watch(activeLibraryProvider)?.id;
  if (repository == null || libraryId == null || libraryId.isEmpty) return [];

  return _fetchWithCacheFallback(
    ref: ref,
    label: 'randomSongs',
    fetch: () => repository.getRandomSongs(size: 20),
    cacheWrite: (songs) => cache.cacheRandomSongs(libraryId, songs),
    cacheRead: () => cache.getRandomSongs(libraryId),
    failedProvider: randomSongsLoadFailedProvider,
    emptyValue: [],
  );
});

/// 最近播放专辑 Provider（保持数据，不自动释放）
final recentAlbumsProvider = FutureProvider<List<Album>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  final cache = ref.watch(metadataCacheRepositoryProvider);
  final libraryId = ref.watch(activeLibraryProvider)?.id;
  if (repository == null || libraryId == null || libraryId.isEmpty) return [];

  return _fetchWithCacheFallback(
    ref: ref,
    label: 'recentAlbums',
    fetch: () => repository.getAlbumList(type: 'recent', size: 10),
    cacheWrite: (albums) => cache.cacheRecentAlbums(libraryId, albums),
    cacheRead: () => cache.getRecentAlbums(libraryId),
    failedProvider: recentAlbumsLoadFailedProvider,
    emptyValue: [],
  );
});

/// 常听专辑 Provider（保持数据，不自动释放）
final frequentAlbumsProvider = FutureProvider<List<Album>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  final cache = ref.watch(metadataCacheRepositoryProvider);
  final libraryId = ref.watch(activeLibraryProvider)?.id;
  if (repository == null || libraryId == null || libraryId.isEmpty) return [];

  return _fetchWithCacheFallback(
    ref: ref,
    label: 'frequentAlbums',
    fetch: () => repository.getAlbumList(type: 'frequent', size: 10),
    cacheWrite: (albums) => cache.cacheFrequentAlbums(libraryId, albums),
    cacheRead: () => cache.getFrequentAlbums(libraryId),
    failedProvider: frequentAlbumsLoadFailedProvider,
    emptyValue: [],
  );
});

/// 最新专辑 Provider（保持数据，不自动释放）
final newestAlbumsProvider = FutureProvider<List<Album>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  final cache = ref.watch(metadataCacheRepositoryProvider);
  final libraryId = ref.watch(activeLibraryProvider)?.id;
  if (repository == null || libraryId == null || libraryId.isEmpty) return [];

  return _fetchWithCacheFallback(
    ref: ref,
    label: 'newestAlbums',
    fetch: () => repository.getAlbumList(type: 'newest', size: 20),
    cacheWrite: (albums) => cache.cacheNewestAlbums(libraryId, albums),
    cacheRead: () => cache.getNewestAlbums(libraryId),
    failedProvider: newestAlbumsLoadFailedProvider,
    emptyValue: [],
  );
});

/// 所有专辑 Provider（按字母排序）
final allAlbumsProvider = FutureProvider.autoDispose<List<Album>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  final cache = ref.watch(metadataCacheRepositoryProvider);
  final libraryId = ref.watch(activeLibraryProvider)?.id;
  if (repository == null || libraryId == null || libraryId.isEmpty) return [];

  return _loadCatalog<Album>(
    ref: ref,
    label: 'allAlbums',
    fetch: (_) =>
        repository.getAlbumList(type: 'alphabeticalByName', size: 2000),
    cacheWrite: (albums) => cache.cacheAllAlbums(libraryId, albums),
    cacheRead: () => cache.getAllAlbums(libraryId),
    failedProvider: allAlbumsLoadFailedProvider,
  );
});

/// 专辑详情 Provider
final albumDetailProvider = FutureProvider.autoDispose
    .family<AlbumDetail?, String>((ref, albumId) async {
      final repository = ref.watch(musicRepositoryProvider);
      final cache = ref.watch(metadataCacheRepositoryProvider);
      final libraryId = ref.watch(activeLibraryProvider)?.id;
      if (repository == null || libraryId == null || libraryId.isEmpty) {
        return null;
      }

      return _fetchWithCacheFallback<AlbumDetail?>(
        ref: ref,
        label: 'albumDetail($albumId)',
        fetch: () => repository.getAlbum(albumId),
        cacheWrite: (detail) async {
          if (detail != null) await cache.cacheAlbumDetail(libraryId, detail);
        },
        cacheRead: () => cache.getAlbumDetail(libraryId, albumId),
        failedProvider: albumDetailLoadFailedProvider(albumId),
        emptyValue: null,
      );
    });

/// 所有歌曲 Provider
final allSongsProvider = FutureProvider.autoDispose<List<Song>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  final cache = ref.watch(metadataCacheRepositoryProvider);
  final libraryId = ref.watch(activeLibraryProvider)?.id;
  if (repository == null || libraryId == null || libraryId.isEmpty) return [];

  return _loadCatalog<Song>(
    ref: ref,
    label: 'allSongs',
    fetch: (isCancelled) => repository.getAllSongs(isCancelled: isCancelled),
    cacheWrite: (songs) => cache.cacheAllSongs(libraryId, songs),
    cacheRead: () => cache.getAllSongs(libraryId),
    failedProvider: allSongsLoadFailedProvider,
  );
});

// A valid remote catalog is immediately usable. Writing the offline copy
// must not hold up the first grid or turn a disk error into a network error.
Future<List<T>> _loadCatalog<T>({
  required Ref ref,
  required String label,
  required Future<List<T>> Function(bool Function() isCancelled) fetch,
  required Future<void> Function(List<T>) cacheWrite,
  required Future<List<T>?> Function() cacheRead,
  required StateProvider<bool> failedProvider,
}) async {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  try {
    await ref.read(ensureActiveAddressProvider)();
    if (disposed) return [];
    final items = await fetch(() => disposed);
    if (disposed) return [];

    // 短时间返回列表时复用同一份快照；切库、收藏及编辑仍会触发失效。
    final link = ref.keepAlive();
    Timer? expiry;
    ref.onCancel(() => expiry = Timer(const Duration(minutes: 2), link.close));
    ref.onResume(() => expiry?.cancel());
    ref.onDispose(() => expiry?.cancel());
    ref.read(failedProvider.notifier).state = false;
    unawaited(cacheWrite(items));
    return items;
  } catch (e) {
    if (disposed) return [];
    Logger.warnWithTag(_musicLogTag, '$label remote load failed', e);
    final cached = await cacheRead();
    if (disposed) return [];
    ref.read(failedProvider.notifier).state = cached == null;
    return cached ?? [];
  }
}

/// 所有歌手 Provider
final allArtistsProvider = FutureProvider.autoDispose<List<Artist>>((
  ref,
) async {
  final repository = ref.watch(musicRepositoryProvider);
  final cache = ref.watch(metadataCacheRepositoryProvider);
  final libraryId = ref.watch(activeLibraryProvider)?.id;
  if (repository == null || libraryId == null || libraryId.isEmpty) return [];

  return _fetchWithCacheFallback(
    ref: ref,
    label: 'allArtists',
    fetch: () => repository.getArtists(),
    cacheWrite: (artists) => cache.cacheAllArtists(libraryId, artists),
    cacheRead: () => cache.getAllArtists(libraryId),
    failedProvider: allArtistsLoadFailedProvider,
    emptyValue: [],
  );
});

/// 歌手详情 Provider
final artistDetailProvider = FutureProvider.autoDispose
    .family<ArtistDetail?, String>((ref, artistId) async {
      final repository = ref.watch(musicRepositoryProvider);
      final cache = ref.watch(metadataCacheRepositoryProvider);
      final libraryId = ref.watch(activeLibraryProvider)?.id;
      if (repository == null || libraryId == null || libraryId.isEmpty) {
        return null;
      }

      return _fetchWithCacheFallback<ArtistDetail?>(
        ref: ref,
        label: 'artistDetail($artistId)',
        fetch: () => repository.getArtist(artistId),
        cacheWrite: (detail) async {
          if (detail != null) {
            await cache.cacheArtistDetail(
              libraryId,
              detail.artist,
              detail.albums,
              detail.songs,
            );
          }
        },
        cacheRead: () async {
          final cached = await cache.getArtistDetail(libraryId, artistId);
          if (cached == null) return null;
          return ArtistDetail(
            artist: cached.artist,
            albums: cached.albums,
            songs: cached.songs,
          );
        },
        failedProvider: artistDetailLoadFailedProvider(artistId),
        emptyValue: null,
      );
    });

/// 热门歌曲 Provider（按歌手名）
final topSongsByArtistProvider = FutureProvider.autoDispose
    .family<List<Song>, String>((ref, artistName) async {
      final repository = ref.watch(musicRepositoryProvider);
      if (repository == null || artistName.trim().isEmpty) {
        return [];
      }

      try {
        await ref.read(ensureActiveAddressProvider)();
        final songs = await repository.getTopSongs(artistName);
        ref
                .read(topSongsByArtistLoadFailedProvider(artistName).notifier)
                .state =
            false;
        return songs;
      } catch (e) {
        Logger.warnWithTag(
          _musicLogTag,
          'topSongs failed: artist=$artistName',
          e,
        );
        ref
                .read(topSongsByArtistLoadFailedProvider(artistName).notifier)
                .state =
            true;
        return [];
      }
    });

/// 搜索 Provider
final searchProvider = FutureProvider.autoDispose.family<SearchResult, String>((
  ref,
  query,
) async {
  final emptyResult = SearchResult(artists: [], albums: [], songs: []);
  var disposed = false;
  ref.onDispose(() => disposed = true);
  final repository = ref.watch(musicRepositoryProvider);
  if (query.isEmpty || repository == null) {
    if (query.isNotEmpty && !disposed) {
      ref.read(searchLoadFailedProvider(query).notifier).state = false;
    }
    return emptyResult;
  }
  try {
    await ref.read(ensureActiveAddressProvider)();
    Logger.infoWithTag(_musicLogTag, 'search started');
    final result = await repository.search(
      query: query,
      artistCount: SearchCategory.artist.pageSize,
      albumCount: SearchCategory.album.pageSize,
      songCount: SearchCategory.song.pageSize,
    );
    if (disposed) return emptyResult;
    Logger.infoWithTag(
      _musicLogTag,
      'search completed songs=${result.songs.length} albums=${result.albums.length} artists=${result.artists.length}',
    );
    ref.read(searchLoadFailedProvider(query).notifier).state = false;
    return result;
  } catch (e) {
    if (disposed) return emptyResult;
    Logger.warnWithTag(_musicLogTag, 'search failed', e);
    ref.read(searchLoadFailedProvider(query).notifier).state = true;
    return emptyResult;
  }
});

/// 收藏列表 Provider
final starredProvider = FutureProvider.autoDispose<StarredResult>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  final cache = ref.watch(metadataCacheRepositoryProvider);
  final libraryId = ref.watch(activeLibraryProvider)?.id;
  if (repository == null || libraryId == null || libraryId.isEmpty) {
    return StarredResult(artists: [], albums: [], songs: []);
  }

  return _fetchWithCacheFallback<StarredResult>(
    ref: ref,
    label: 'starred',
    fetch: () => repository.getStarred(),
    cacheWrite: (result) => cache.cacheStarred(
      libraryId,
      artists: result.artists,
      albums: result.albums,
      songs: result.songs,
    ),
    cacheRead: () async {
      final cached = await cache.getStarred(libraryId);
      if (cached == null) return null;
      return StarredResult(
        artists: cached.artists,
        albums: cached.albums,
        songs: cached.songs,
      );
    },
    failedProvider: starredLoadFailedProvider,
    emptyValue: StarredResult(artists: [], albums: [], songs: []),
  );
});
