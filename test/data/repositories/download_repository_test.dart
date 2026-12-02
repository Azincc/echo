import 'package:drift/native.dart';
import 'package:echoes/data/models/download_task.dart';
import 'package:echoes/data/models/replay_gain.dart';
import 'package:echoes/data/repositories/download_repository.dart';
import 'package:echoes/data/sources/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late DownloadRepository repository;
  const id = 'task';

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = DownloadRepository(db);
  });
  tearDown(() => db.close());

  test(
    'version 4 downloads gain a nullable tag column during upgrade',
    () async {
      await db.close();
      db = AppDatabase.forTesting(
        NativeDatabase.memory(
          setup: (db) {
            db.execute('CREATE TABLE download_tasks (id TEXT PRIMARY KEY)');
            db.execute("INSERT INTO download_tasks VALUES ('existing')");
            db.execute('PRAGMA user_version = 4');
          },
        ),
      );
      final result = await db
          .customSelect(
            "SELECT replay_gain_json FROM download_tasks WHERE id = 'existing'",
          )
          .getSingle();
      expect(result.readNullable<String>('replay_gain_json'), isNull);
    },
  );

  test('a downloaded song retains gain and peak tags when read back', () async {
    const tags = ReplayGain(trackGain: -8, albumPeak: 1.1);
    await repository.createTask(
      DownloadTask(
        id: id,
        libraryId: 'library',
        songId: 'song',
        title: 'Song',
        createdAt: 1,
        replayGain: tags,
      ),
    );
    final stored = (await repository.getAllTasks()).single;
    expect(stored.replayGain!.toJson(), tags.toJson());
  });

  test(
    'legacy failure stays stopped until retry resets the original task',
    () async {
      await db.customStatement('''
      INSERT INTO download_tasks
        (id, library_id, song_id, title, created_at, status, progress,
         file_path, file_size, completed_at, error_message)
      VALUES ('task', 'library', 'song', 'Song', 1, 'failed', 1,
              '/missing.mp3', 256, 2, '本地文件已被删除')
    ''');

      final stopped = (await repository.getAllTasks()).single;
      expect(stopped.status.isStopped, isTrue);
      expect(stopped.errorMessage, '本地文件已被删除');
      expect(await repository.getPendingTasks(), isEmpty);
      expect(
        await repository.updateTask(
          taskId: id,
          status: DownloadTaskStatus.downloading,
        ),
        isFalse,
      );
      expect(
        await repository.updateTask(
          taskId: id,
          status: DownloadTaskStatus.paused,
        ),
        isFalse,
      );
      expect(
        await repository.updateTask(
          taskId: id,
          status: DownloadTaskStatus.pending,
        ),
        isTrue,
      );

      final queued = (await repository.getPendingTasks()).single;
      expect(queued.id, id);
      expect(queued.progress, 0);
      expect(queued.errorMessage, isNull);
      expect(queued.filePath, isNull);
      expect(queued.fileSize, isNull);
      expect(queued.completedAt, isNull);
      final row = await db.select(db.downloadTasks).getSingle();
      expect(row.errorMessage, isNull);
    },
  );

  test(
    'a late worker cannot replace a pause or a successful download with failure',
    () async {
      await repository.createTask(
        DownloadTask(
          id: id,
          libraryId: 'library',
          songId: 'song',
          title: 'Song',
          createdAt: 1,
        ),
      );
      Future<bool> transition(
        DownloadTaskStatus status, {
        DownloadTaskStatus? from,
      }) => repository.updateTask(
        taskId: id,
        status: status,
        expectedStatus: from,
      );

      expect(await repository.watchActiveTaskCount().first, 1);
      expect(await transition(DownloadTaskStatus.downloading), isTrue);
      expect(await repository.watchActiveTaskCount().first, 1);
      expect(await transition(DownloadTaskStatus.paused), isTrue);
      expect(await repository.watchActiveTaskCount().first, 0);
      expect(
        await transition(
          DownloadTaskStatus.failed,
          from: DownloadTaskStatus.downloading,
        ),
        isFalse,
      );
      expect(
        await repository.updateTask(
          taskId: id,
          expectedStatus: DownloadTaskStatus.downloading,
          progress: 0.5,
        ),
        isFalse,
      );
      expect((await repository.getAllTasks()).single.progress, 0);

      expect(await transition(DownloadTaskStatus.pending), isTrue);
      expect(await transition(DownloadTaskStatus.downloading), isTrue);
      expect(await transition(DownloadTaskStatus.completed), isTrue);
      expect(await transition(DownloadTaskStatus.pending), isFalse);
      expect(await transition(DownloadTaskStatus.failed), isFalse);
      expect(
        await repository.updateTask(
          taskId: id,
          status: DownloadTaskStatus.failed,
          expectedStatus: DownloadTaskStatus.completed,
          errorMessage: '本地文件已被删除',
        ),
        isTrue,
      );
      final missing = (await repository.getAllTasks()).single;
      expect(missing.status, DownloadTaskStatus.failed);
      expect(missing.errorMessage, '本地文件已被删除');
    },
  );
}
