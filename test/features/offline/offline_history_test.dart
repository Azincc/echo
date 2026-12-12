import 'package:dio/dio.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/embed_service_config.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/features/offline/widgets/import_match_sheet.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:echoes/features/offline/pages/offline_download_status_page.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/offline_download_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const config = EmbedServiceConfig(
  enabled: true,
  baseUrl: 'http://embed',
  apiKey: 'test',
);

EmbedServiceClient clientWithHistory(
  List<String> titles, {
  bool legacy = false,
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        final query = request.queryParameters;
        final offset = legacy ? 0 : query['offset'] as int;
        final limit = legacy ? 50 : query['limit'] as int;
        handler.resolve(
          Response(
            requestOptions: request,
            statusCode: 200,
            data: {
              'jobs': [
                for (final title in titles.skip(offset).take(limit))
                  {'id': title, 'title': title, 'status': 'done'},
              ],
              if (!legacy) ...{
                'total': titles.length,
                'has_more': offset + limit < titles.length,
                if (query['include_counts'] == true)
                  'status_counts': {'done': titles.length},
              },
            },
          ),
        );
      },
    ),
  );
  return EmbedServiceClient(dio);
}

void main() {
  test(
    'a library match does not mistake a live, cover or ambiguous version for the original',
    () {
      final preview = Song(
        id: 'preview',
        title: 'Echo',
        artist: 'A',
        album: 'LP',
        duration: 180,
        isPreview: true,
      );
      final local = Song(
        id: '1',
        title: ' echo ',
        artist: 'a',
        album: 'LP',
        duration: 181,
      );
      final others = [
        local.copyWith(id: '2', title: 'Echo (Live)'),
        local.copyWith(id: '3', artist: 'B'),
        local.copyWith(id: '4', album: 'Live'),
        local.copyWith(id: '5', duration: 191),
      ];
      expect(ImportMatches(preview, [local, ...others]).exact, local);
      expect(ImportMatches(preview, others).exact, isNull);
      expect(
        ImportMatches(preview, [local, local.copyWith(id: '6')]).exact,
        isNull,
      );
      expect(
        ImportMatches(Song(id: 'a', title: 'Echo'), [local]).exact,
        isNull,
      );
    },
  );
  testWidgets('offline history pauses and resumes the same download', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final dio = Dio();
    var status = 'downloading';
    final actions = <String>[];
    var listRequests = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          final path = request.uri.path;
          if (request.method == 'GET') {
            expect(request.queryParameters['library_id'], 'default');
            listRequests++;
          }
          if (request.method == 'POST') {
            actions.add(path);
            status = path.endsWith('/pause') ? 'paused' : 'queued';
          }
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: {
                'jobs': [
                  {'id': 'song', 'title': '测试下载', 'status': status},
                ],
                'status_counts': {status: 1},
                'total': 1,
                'has_more': false,
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeLibraryProvider.overrideWithValue(null),
          activeEmbedServiceConfigProvider.overrideWithValue(config),
          embedServiceClientProvider.overrideWithValue(EmbedServiceClient(dio)),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const OfflineDownloadStatusPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试下载'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('暂停任务'));
    await tester.pumpAndSettle();
    expect(find.text('已暂停 · 0%'), findsOneWidget);
    expect(find.text('进行中 1'), findsOneWidget);
    final requestsWhilePaused = listRequests;
    await tester.pump(const Duration(seconds: 10));
    expect(listRequests, requestsWhilePaused);
    await tester.tap(find.text('测试下载'));
    await tester.pumpAndSettle();
    expect(find.text('取消任务'), findsOneWidget);
    await tester.tap(find.text('恢复任务'));
    await tester.pumpAndSettle();
    expect(find.text('等待中 · 0%'), findsOneWidget);
    expect(actions, ['/v1/jobs/song/pause', '/v1/jobs/song/resume']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'history restores the library page beyond 50 and clamps after deletion',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final titles = List.generate(65, (i) => 'Track $i');
      final client = clientWithHistory(titles);
      Future<void> open(String library) async {
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              activeLibraryProvider.overrideWithValue(
                MusicLibrary(
                  id: library,
                  name: library,
                  createdAt: DateTime(2026),
                  updatedAt: DateTime(2026),
                ),
              ),
              activeEmbedServiceConfigProvider.overrideWithValue(config),
              embedServiceClientProvider.overrideWithValue(client),
            ],
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const OfflineDownloadStatusPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open('home');
      expect(find.text('已写入 65'), findsOneWidget);
      for (int i = 1; i <= 3; i++) {
        await tester.tap(find.bySemanticsLabel('下一页'));
        await tester.pumpAndSettle();
        expect(find.text('Track ${i * 20}'), findsOneWidget);
      }
      await tester.tap(find.bySemanticsLabel('批量管理'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('全选或取消全选本页任务'));
      await tester.pumpAndSettle();
      expect(find.text('已选 5 项'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('上一页'));
      await tester.pumpAndSettle();
      expect(find.text('已选 0 项'), findsOneWidget);
      await open('other');
      expect(find.text('Track 0'), findsOneWidget);
      await open('home');
      expect(find.text('Track 40'), findsOneWidget);
      titles.removeRange(25, titles.length);
      await open('home');
      expect(find.text('Track 20'), findsOneWidget);
      expect(find.text('第 2 / 2 页'), findsOneWidget);
    },
  );

  test(
    'legacy server without page metadata paginates the exposed rows once',
    () async {
      final client = clientWithHistory(
        List.generate(65, (i) => 'Track $i'),
        legacy: true,
      );
      final page = await client.listJobsPage(
        config: config,
        offset: 40,
        limit: 20,
      );
      expect(page.jobs.first.title, 'Track 40');
      expect(page.jobs.length, 10);
      expect(page.total, 50);
      expect(page.hasMore, isFalse);
    },
  );
}
