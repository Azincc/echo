import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:echoes/core/services/audio_cache_service.dart';
import 'package:echoes/core/services/download_service_native.dart';
import 'package:echoes/data/models/audio_quality.dart';
import 'package:echoes/data/models/download_task.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/repositories/cover_repository.dart';
import 'package:echoes/data/repositories/download_repository.dart';
import 'package:echoes/data/sources/database/app_database.dart';
import 'package:echoes/data/sources/subsonic_api_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Cache extends Mock implements AudioCacheService {}

class _Api extends Mock implements SubsonicApiClient {}

class _Covers extends Mock implements CoverRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'queue advances past failure and retries the same task on request',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final repository = DownloadRepository(db);
      final cache = _Cache();
      final api = _Api();
      when(() => api.library).thenReturn(
        MusicLibrary(
          id: 'lib',
          name: 'Library',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      when(
        () => api.getDownloadUrl('second'),
      ).thenReturn('https://example.test/download');
      final dio = Dio();
      final headers = {
        Headers.contentTypeHeader: ['application/xml; charset=utf-8'],
      };
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                headers: Headers.fromMap(headers),
                data: ResponseBody.fromString(
                  '<subsonic-response status="failed"/>',
                  200,
                  headers: headers,
                ),
              ),
            );
          },
        ),
      );
      addTearDown(dio.close);
      final service = DownloadService(
        dio: dio,
        apiClient: api,
        repository: repository,
        coverRepository: _Covers(),
        cacheService: cache,
        maxConcurrent: 1,
      );
      addTearDown(service.dispose);
      final temp = await Directory.systemTemp.createTemp('echo-download-test-');
      addTearDown(() => temp.delete(recursive: true));
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => temp.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(await service.getDownloadDir(), startsWith(temp.path));

      final retryStarted = Completer<void>();
      final retryResult = Completer<String?>();
      var attempts = 0;
      when(
        () => cache.getCachedPath(
          songId: 'first',
          libraryId: 'lib',
          quality: AudioQualityLevel.original,
        ),
      ).thenAnswer((_) async {
        if (++attempts == 1) throw StateError('cache is unavailable');
        retryStarted.complete();
        return retryResult.future;
      });
      when(
        () => cache.getCachedPath(
          songId: 'second',
          libraryId: 'lib',
          quality: AudioQualityLevel.original,
        ),
      ).thenAnswer((_) async => null);
      Future<DownloadTask> waitForFailure(String songId, String message) =>
          repository
              .watchAllTasks()
              .expand((tasks) => tasks)
              .firstWhere(
                (task) =>
                    task.songId == songId &&
                    task.status == DownloadTaskStatus.failed &&
                    (task.errorMessage?.contains(message) ?? false),
              );

      await service.enqueueBatch([
        Song(id: 'first', title: 'First', artist: ''),
        Song(id: 'second', title: 'Second', artist: ''),
      ], libraryId: 'lib');
      final stopped = await waitForFailure('first', 'cache is unavailable');
      await waitForFailure('second', '未收到音频文件');
      expect(attempts, 1);

      await service.resume(stopped.id);
      await retryStarted.future;
      final retry = (await repository.getTaskBySongId('first', 'lib'))!;
      expect(retry.id, stopped.id);
      expect(retry.status, DownloadTaskStatus.downloading);
      expect(retry.errorMessage, isNull);
      final cached = File('${temp.path}/first.mp3');
      await cached.writeAsBytes([0x49, 0x44, 0x33]);
      retryResult.complete(cached.path);
      final completed = await repository
          .watchAllTasks()
          .expand((tasks) => tasks)
          .firstWhere(
            (task) =>
                task.id == stopped.id &&
                task.status == DownloadTaskStatus.completed,
          );
      expect(completed.errorMessage, isNull);
      expect(
        await File(completed.filePath!).readAsBytes(),
        await cached.readAsBytes(),
      );
    },
  );
}
