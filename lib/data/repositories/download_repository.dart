import 'dart:convert';

import 'package:drift/drift.dart';
import '../models/download_task.dart';
import '../models/replay_gain.dart';
import '../sources/database/app_database.dart';

/// 下载任务仓库（Drift CRUD）
class DownloadRepository {
  final AppDatabase _db;

  DownloadRepository(this._db);

  Stream<int> watchActiveTaskCount() {
    final tasks = _db.downloadTasks;
    final count = tasks.id.count();
    final query = _db.selectOnly(tasks)
      ..addColumns([count])
      ..where(
        tasks.status.isIn([
          DownloadTaskStatus.pending.name,
          DownloadTaskStatus.downloading.name,
        ]),
      );
    return query.map((row) => row.read(count) ?? 0).watchSingle().distinct();
  }

  /// 创建下载任务
  Future<void> createTask(DownloadTask task) async {
    await _db
        .into(_db.downloadTasks)
        .insert(
          DownloadTasksCompanion.insert(
            id: task.id,
            libraryId: task.libraryId,
            songId: task.songId,
            title: task.title,
            artist: Value(task.artist),
            album: Value(task.album),
            coverArt: Value(task.coverArt),
            duration: Value(task.duration),
            suffix: Value(task.suffix),
            bitRate: Value(task.bitRate),
            contentType: Value(task.contentType),
            replayGainJson: Value(
              task.replayGain == null ? null : jsonEncode(task.replayGain),
            ),
            filePath: Value(task.filePath),
            fileSize: Value(task.fileSize),
            status: Value(task.status.name),
            progress: Value(task.progress),
            errorMessage: Value(task.errorMessage),
            createdAt: task.createdAt,
            completedAt: Value(task.completedAt),
          ),
          onConflict: DoNothing(
            target: [_db.downloadTasks.libraryId, _db.downloadTasks.songId],
          ),
        );
  }

  /// 查询所有任务（按创建时间倒序）
  Future<List<DownloadTask>> getAllTasks() async {
    final rows = await (_db.select(
      _db.downloadTasks,
    )..orderBy([(t) => OrderingTerm.desc(t.createdAt)])).get();
    return rows.map(_rowToTask).toList();
  }

  /// 查询指定音乐库的任务
  Future<List<DownloadTask>> getTasksByLibrary(String libraryId) async {
    final rows =
        await (_db.select(_db.downloadTasks)
              ..where((t) => t.libraryId.equals(libraryId))
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
            .get();
    return rows.map(_rowToTask).toList();
  }

  /// 按 songId + libraryId 查询
  Future<DownloadTask?> getTaskBySongId(String songId, String libraryId) async {
    final row =
        await (_db.select(_db.downloadTasks)..where(
              (t) => t.songId.equals(songId) & t.libraryId.equals(libraryId),
            ))
            .getSingleOrNull();
    return row != null ? _rowToTask(row) : null;
  }

  /// 在同一条 SQL 中校验并更新状态，过期的更新返回 false。
  Future<bool> updateTask({
    required String taskId,
    DownloadTaskStatus? status,
    DownloadTaskStatus? expectedStatus,
    double? progress,
    String? coverArt,
    String? suffix,
    String? filePath,
    int? fileSize,
    String? errorMessage,
    int? completedAt,
  }) async {
    final update = _db.update(_db.downloadTasks)
      ..where((t) => t.id.equals(taskId));
    if (status != null) {
      final sources = status.allowedSources(expectedStatus: expectedStatus);
      update.where((t) => t.status.isIn(sources.map((s) => s.name)));
    } else if (expectedStatus != null) {
      update.where((t) => t.status.equals(expectedStatus.name));
    }

    final requeued = status == DownloadTaskStatus.pending;
    final count = await update.write(
      DownloadTasksCompanion(
        status: Value.absentIfNull(status?.name),
        progress: requeued ? const Value(0.0) : Value.absentIfNull(progress),
        coverArt: Value.absentIfNull(coverArt),
        suffix: Value.absentIfNull(suffix),
        filePath: requeued ? const Value(null) : Value.absentIfNull(filePath),
        fileSize: requeued ? const Value(null) : Value.absentIfNull(fileSize),
        errorMessage: status == null
            ? const Value.absent()
            : Value(status == DownloadTaskStatus.failed ? errorMessage : null),
        completedAt: requeued
            ? const Value(null)
            : Value.absentIfNull(completedAt),
      ),
    );
    return count != 0;
  }

  /// 删除任务
  Future<void> deleteTask(String taskId) async {
    await (_db.delete(
      _db.downloadTasks,
    )..where((t) => t.id.equals(taskId))).go();
  }

  /// 清除所有已完成的任务记录
  Future<void> clearCompleted() async {
    await (_db.delete(
      _db.downloadTasks,
    )..where((t) => t.status.equals('completed'))).go();
  }

  /// 获取待处理的任务（pending 状态）
  Future<List<DownloadTask>> getPendingTasks() async {
    final rows =
        await (_db.select(_db.downloadTasks)
              ..where((t) => t.status.equals('pending'))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
    return rows.map(_rowToTask).toList();
  }

  /// 监听所有任务变化
  Stream<List<DownloadTask>> watchAllTasks() {
    return (_db.select(_db.downloadTasks)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch()
        .map((rows) => rows.map(_rowToTask).toList());
  }

  DownloadTask _rowToTask(DownloadTaskData row) {
    return DownloadTask(
      id: row.id,
      libraryId: row.libraryId,
      songId: row.songId,
      title: row.title,
      artist: row.artist,
      album: row.album,
      coverArt: row.coverArt,
      duration: row.duration,
      suffix: row.suffix,
      bitRate: row.bitRate,
      contentType: row.contentType,
      replayGain: row.replayGainJson == null
          ? null
          : ReplayGain.fromJson(jsonDecode(row.replayGainJson!)),
      filePath: row.filePath,
      fileSize: row.fileSize,
      status: DownloadTaskStatusExt.fromString(row.status),
      progress: row.progress,
      errorMessage: row.errorMessage,
      createdAt: row.createdAt,
      completedAt: row.completedAt,
    );
  }
}
