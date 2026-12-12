import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/services/download_service.dart';
import '../core/utils/logger.dart';
import '../data/models/download_task.dart';
import '../data/models/song.dart';
import '../data/repositories/download_collection.dart';
import '../data/repositories/download_repository.dart';
import '../data/sources/database/database_provider.dart';
import 'api_provider.dart';
import 'audio_cache_provider.dart';
import 'lyrics_cover_provider.dart';

/// 下载仓库 Provider
final downloadRepositoryProvider = Provider<DownloadRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return DownloadRepository(db);
});

/// 下载服务 Provider
final downloadServiceProvider = Provider<DownloadService>((ref) {
  final repository = ref.watch(downloadRepositoryProvider);
  final apiClient = ref.watch(subsonicApiClientProvider);
  final coverRepository = ref.watch(coverRepositoryProvider);
  final cacheService = ref.watch(audioCacheServiceProvider);

  // 使用独立的 Dio 实例进行下载（不走 FallbackInterceptor）
  final downloadDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(minutes: 10),
    ),
  );

  final service = DownloadService(
    dio: downloadDio,
    apiClient: apiClient,
    repository: repository,
    coverRepository: coverRepository,
    cacheService: cacheService,
  );

  ref.onDispose(() => service.dispose());
  return service;
});

/// 下载任务列表 Provider（响应式监听）
final downloadTasksProvider = StreamProvider<List<DownloadTask>>((ref) {
  final repository = ref.watch(downloadRepositoryProvider);
  return repository.watchAllTasks();
});

final activeDownloadCountProvider = StreamProvider.autoDispose<int>((ref) {
  return ref.watch(downloadRepositoryProvider).watchActiveTaskCount();
});

/// 下载进度 Provider
final downloadProgressProvider = StreamProvider<Map<String, double>>((ref) {
  final service = ref.watch(downloadServiceProvider);
  return service.progressStream;
});

/// 设备下载目录中的可播放歌曲，元数据来自本地下载记录。
final downloadedSongsProvider = FutureProvider<List<Song>>((ref) async {
  final service = ref.watch(downloadServiceProvider);
  final tasks = await service.getDownloadedTasks();
  return tasks.map(DownloadService.taskToSong).toList();
});

/// Ignore progress ticks: only completed records can change the offline library.
/// The service checks managed roots and file existence before exposing a song.
final playableDownloadsProvider = FutureProvider.autoDispose
    .family<List<Song>, String>((ref, libraryId) async {
      final signature = ref.watch(
        downloadTasksProvider.select(
          (result) => result.valueOrNull == null
              ? null
              : Object.hashAll(
                  result.valueOrNull!
                      .where(
                        (task) =>
                            task.libraryId == libraryId &&
                            task.status == DownloadTaskStatus.completed,
                      )
                      .map(
                        (task) => (
                          task.id,
                          task.filePath,
                          task.completedAt,
                          task.coverArt,
                        ),
                      ),
                ),
        ),
      );
      if (signature == null) {
        await ref.watch(downloadTasksProvider.future);
        return [];
      }
      final tasks = await ref
          .watch(downloadServiceProvider)
          .getDownloadedTasks(libraryId: libraryId);
      return tasks.map(DownloadService.taskToSong).toList();
    });

final downloadCollectionsProvider = StreamProvider.autoDispose
    .family<List<DownloadCollection>, String>(
      (ref, libraryId) => DownloadCollection.watch(libraryId),
    );

extension DownloadCollections on DownloadService {
  Future<void> enqueuePlaylist(
    List<Song> songs, {
    required String libraryId,
    required String playlistId,
    required String name,
  }) => _enqueueCollection(songs, libraryId, playlistId, name, false);

  Future<void> enqueueAlbum(
    List<Song> songs, {
    required String libraryId,
    required String albumId,
    required String name,
  }) => _enqueueCollection(songs, libraryId, albumId, name, true);

  Future<void> _enqueueCollection(
    List<Song> songs,
    String libraryId,
    String id,
    String name,
    bool isAlbum,
  ) async {
    if (songs.isEmpty) return;
    if (!kIsWeb) {
      try {
        await DownloadCollection(
          id: id,
          name: name,
          isAlbum: isAlbum,
          songIds: songs.map((song) => song.id).toList(),
        ).save(libraryId);
      } catch (error) {
        // A preferences failure must not interrupt the download itself.
        Logger.warn('Unable to save offline collection', error);
      }
    }
    await enqueueBatch(songs, libraryId: libraryId);
  }
}
