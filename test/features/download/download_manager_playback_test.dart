import 'package:echoes/core/services/download_service.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/core/utils/toast_notifier.dart';
import 'package:echoes/data/models/download_task.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/features/download/pages/download_manager_page.dart';
import 'package:echoes/providers/auth_provider.dart';
import 'package:echoes/providers/download_provider.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:echoes/data/repositories/download_collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../player/test_player_notifier.dart';

class _Downloads extends Mock implements DownloadService {}

class _LocalAuth extends StateNotifier<AuthState> implements AuthNotifier {
  _LocalAuth(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _QueuePlayer extends TestPlayerNotifier {
  _QueuePlayer() : super(PlayerState());

  List<Song> songs = [];
  int index = 0;
  bool shuffled = false;

  @override
  Future<void> playQueue(
    List<Song> songs, {
    int startIndex = 0,
    bool albumQueue = false,
    String? sourceLabel,
  }) async {
    this.songs = songs;
    index = startIndex;
  }

  @override
  Future<void> playShuffledQueue(
    List<Song> songs, {
    String? sourceLabel,
  }) async {
    this.songs = songs;
    shuffled = true;
  }
}

void main() {
  testWidgets('failed and paused downloads share the stopped section', (
    tester,
  ) async {
    DownloadTask task(
      String title,
      DownloadTaskStatus status, {
      String? error,
    }) => DownloadTask(
      id: title,
      libraryId: 'A',
      songId: title,
      title: title,
      status: status,
      errorMessage: error,
      createdAt: 0,
    );
    final tasks = [
      task('First', DownloadTaskStatus.failed, error: '磁盘已满'),
      task('Second', DownloadTaskStatus.paused),
    ];
    final downloads = _Downloads();
    when(downloads.getDownloadDir).thenAnswer((_) async => '/downloads');
    when(() => downloads.resume(any())).thenAnswer((_) async {});
    when(downloads.resumeAll).thenAnswer((_) async {});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => _LocalAuth(AuthState())),
          downloadServiceProvider.overrideWithValue(downloads),
          downloadProgressProvider.overrideWith((ref) => const Stream.empty()),
          downloadTasksProvider.overrideWith((ref) => Stream.value(tasks)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const DownloadManagerPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('已停止'), findsOneWidget);
    expect(find.text('2 项'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('First.*磁盘已满')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Second.*已暂停')), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('重试 First'));
    await tester.tap(find.bySemanticsLabel('继续 Second'));
    verify(() => downloads.resume('First')).called(1);
    verify(() => downloads.resume('Second')).called(1);

    await tester.tap(find.bySemanticsLabel('下载批量操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部恢复'));
    await tester.pumpAndSettle();
    verify(downloads.resumeAll).called(1);
  });

  testWidgets(
    'download playback uses local metadata from the current library',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(600, 1050);
      addTearDown(tester.view.reset);
      DownloadTask task(String libraryId, String songId) => DownloadTask(
        id: '$libraryId-$songId',
        libraryId: libraryId,
        songId: songId,
        title: '$libraryId-$songId',
        artist: 'Local artist',
        filePath: '/downloads/$libraryId/$songId.mp3',
        status: DownloadTaskStatus.completed,
        createdAt: 0,
      );
      final first = task('A', 'first');
      final second = task(
        'A',
        'second',
      ).copyWith(errorMessage: 'Old download failure');
      final missing = task('A', 'missing');
      final otherLibrary = task('B', 'second');
      final library = MusicLibrary(
        id: 'A',
        name: 'Library A',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      final downloads = _Downloads();
      when(downloads.getDownloadDir).thenAnswer((_) async => '/downloads');
      when(
        () => downloads.getDownloadedPath('second', 'A'),
      ).thenAnswer((_) async => second.filePath);
      when(
        () => downloads.getDownloadedPath('missing', 'A'),
      ).thenAnswer((_) async => null);
      when(
        () => downloads.getDownloadedTasks(libraryId: 'A'),
      ).thenAnswer((_) async => [first, second]);
      SharedPreferences.setMockInitialValues({});
      await const DownloadCollection(
        id: '1',
        name: '通勤',
        isAlbum: false,
        songIds: ['second', 'missing', 'first', 'second'],
      ).save('A');
      await const DownloadCollection(
        id: '1',
        name: '其他库',
        isAlbum: false,
        songIds: ['second'],
      ).save('B');
      final player = _QueuePlayer();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(
              (ref) => _LocalAuth(
                AuthState(
                  currentLibrary: library,
                  isAuthenticated: true,
                  isInitializing: false,
                ),
              ),
            ),
            musicRepositoryProvider.overrideWith(
              (ref) => throw StateError('offline'),
            ),
            downloadServiceProvider.overrideWithValue(downloads),
            downloadProgressProvider.overrideWith(
              (ref) => const Stream.empty(),
            ),
            downloadTasksProvider.overrideWith(
              (ref) => Stream.value([second, missing, otherLibrary, first]),
            ),
            playerProvider.overrideWith((ref) => player),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            scaffoldMessengerKey: rootScaffoldMessengerKey,
            home: const DownloadManagerPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(RegExp('Old download failure')),
        findsNothing,
      );

      Future<void> tapTask(DownloadTask task) async {
        final action = find.bySemanticsLabel('播放 ${task.title}');
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
      }

      expect(find.text(missing.title), findsNothing);
      expect(find.text(otherLibrary.title), findsNothing);
      await tester.tap(find.text(second.title));
      expect(player.index, 1);
      expect(player.songs.map((s) => s.title), [first.title, second.title]);
      await tester.enterText(find.byType(TextField), 'FIRST');
      await tester.pumpAndSettle();
      await tester.tap(find.text('随机播放'));
      expect(player.shuffled, isTrue);
      expect(player.songs.single.title, first.title);
      await tester.tap(find.bySemanticsLabel('清空搜索'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('播放全部 · 2 首'));
      expect(player.songs.map((song) => song.title), [
        first.title,
        second.title,
      ]);
      await tester.tap(find.text('歌单'));
      await tester.pumpAndSettle();
      expect(find.text('其他库'), findsNothing);
      await tester.tap(find.text('通勤'));
      await tester.pumpAndSettle();
      expect(find.text('补齐 1 首'), findsOneWidget);
      await tester.tap(find.text('播放全部 · 3 首'));
      expect(player.songs.map((s) => s.id), ['second', 'first', 'second']);
      await tester.tap(find.bySemanticsLabel('返回'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('任务'));
      await tester.pumpAndSettle();
      player.songs = [];
      await tapTask(missing);
      expect(find.textContaining('请重新下载'), findsOneWidget);
      expect(player.songs, isEmpty);
      await tapTask(otherLibrary);
      expect(player.songs, isEmpty);

      await tapTask(second);
      expect(player.songs.single.title, second.title);
      expect(player.songs.single.artist, second.artist);
    },
  );
}
