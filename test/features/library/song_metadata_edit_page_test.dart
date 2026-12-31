import 'dart:async';

import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/embed_service_config.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:echoes/features/library/pages/song_metadata_edit_page.dart';
import 'package:echoes/providers/music_provider.dart';
import 'package:echoes/providers/offline_download_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/standard_glass_host.dart';
import '../player/test_player_notifier.dart';

class _Player extends TestPlayerNotifier {
  _Player() : super(PlayerState());
  String? refreshedSong;

  @override
  Future<void> refreshSongMetadata(String songId) async {
    refreshedSong = songId;
  }
}

const _configuredEmbedService = EmbedServiceConfig(
  enabled: true,
  baseUrl: 'https://embed.test',
  apiKey: 'test-key',
  libraryId: 'library',
);

final _song = Song(
  id: 'song-1',
  title: 'Page song title',
  artist: 'Page song artist',
  album: 'Page song album',
  path: 'Music/Page song.flac',
);

class _FakeEmbedServiceClient extends Fake implements EmbedServiceClient {
  _FakeEmbedServiceClient({this.current, this.success = false});

  final bool success;

  final Future<EditableSongMetadata?>? current;
  final writes = <EditableSongMetadata>[];

  @override
  Future<EditableSongMetadata?> readCurrentMetadata({
    required EmbedServiceConfig config,
    required Song song,
  }) async => current;

  @override
  Future<String> applyMetadata({
    required EmbedServiceConfig config,
    required Song song,
    required EditableSongMetadata metadata,
  }) async {
    writes.add(metadata);
    return 'job';
  }

  @override
  Future<MetadataApplyJobStatus> getMetadataJobStatus({
    required EmbedServiceConfig config,
    required String jobId,
  }) async => MetadataApplyJobStatus(
    jobId: jobId,
    status: success ? 'done' : 'failed',
    error: success ? null : '写入失败',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
  );
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required EmbedServiceClient client,
  double bottomObstruction = 0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 1200);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        activeEmbedServiceConfigProvider.overrideWithValue(
          _configuredEmbedService,
        ),
        embedServiceClientProvider.overrideWithValue(client),
        musicRepositoryProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: EchoShellObstructionScope(
          bottom: bottomObstruction,
          child: SongMetadataEditPage(song: _song),
        ),
      ),
    ),
  );
}

Finder _echoField(String label) {
  return find.byWidgetPredicate(
    (widget) => widget is EchoTextField && widget.label == label,
    description: 'EchoTextField labeled $label',
  );
}

TextEditingController _controllerFor(WidgetTester tester, String label) {
  return tester.widget<EchoTextField>(_echoField(label)).controller;
}

Finder _input(String label) =>
    find.descendant(of: _echoField(label), matching: find.byType(TextField));

EchoButton _saveButton(WidgetTester tester) =>
    tester.widget<EchoButton>(find.widgetWithText(EchoButton, '保存修改'));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await Scrollable.ensureVisible(tester.element(target), alignment: .5);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'opens the editor before search and preserves the bottom clearance',
    (tester) async {
      final client = _FakeEmbedServiceClient();
      await _pumpPage(tester, client: client, bottomObstruction: 120);
      await tester.pumpAndSettle();
      expect(find.text('基本信息'), findsOneWidget);
      expect(_echoField('歌名'), findsNothing);
      expect(find.text('在线匹配'), findsOneWidget);
      expect(_controllerFor(tester, '标题').text, _song.title);
      expect(_controllerFor(tester, '专辑歌手').text, isEmpty);
      expect(_saveButton(tester).onPressed, isNull);
      final bottom = tester.getBottomLeft(find.text('保存修改')).dy;
      expect(bottom, lessThanOrEqualTo(1200 - 120));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'late file values preserve typed text, undo and write only intentional changes',
    (tester) async {
      final tags = Completer<EditableSongMetadata?>();
      final client = _FakeEmbedServiceClient(current: tags.future);
      await _pumpPage(tester, client: client);
      await tester.pumpAndSettle();
      await tester.enterText(_input('歌手'), 'New artist');
      await tester.pump();
      expect(_saveButton(tester).onPressed, isNull);
      tags.complete(
        const EditableSongMetadata(
          title: 'File title',
          artist: 'File artist',
          albumArtist: 'Various Artists',
          trackNumber: 3,
          year: 2024,
          lyrics: 'Line one\nLine two',
        ),
      );
      await tester.pumpAndSettle();
      expect(_controllerFor(tester, '歌手').text, 'New artist');
      expect(_controllerFor(tester, '专辑歌手').text, 'Various Artists');
      expect(_controllerFor(tester, '曲号').text, '3');
      await _tap(tester, find.text('歌词'));
      expect(_controllerFor(tester, '歌词').text, 'Line one\nLine two');
      await tester.enterText(_input('标题'), 'New title');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('已修改 2 项'));
      await _tap(tester, find.bySemanticsLabel('恢复标题'));
      await _tap(tester, find.bySemanticsLabel('关闭'));
      expect(_controllerFor(tester, '标题').text, 'File title');
      await _tap(tester, find.text('保存修改'));
      expect(client.writes.single.toJson(), {
        'title': 'File title',
        'artist': 'New artist',
      });
      expect(find.text('已修改 1 项'), findsOneWidget);
    },
  );

  testWidgets(
    'validates numbers and confirms explicit clears and lyric deletion',
    (tester) async {
      final client = _FakeEmbedServiceClient(
        current: Future.value(
          const EditableSongMetadata(
            year: 2024,
            lyrics: 'Lyrics',
            albumArtist: 'Original',
          ),
        ),
      );
      await _pumpPage(tester, client: client);
      await tester.pumpAndSettle();
      await tester.enterText(_input('年份'), '-1');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('保存修改'));
      expect(find.text('请输入正整数'), findsOneWidget);
      expect(client.writes, isEmpty);
      await tester.enterText(_input('年份'), '');
      await tester.enterText(_input('专辑歌手'), _song.artist!);
      await _tap(tester, find.text('歌词'));
      await tester.enterText(_input('歌词'), '');
      await tester.pumpAndSettle();
      await _tap(tester, find.text('保存修改'));
      expect(find.textContaining('.lrc 歌词文件也会被删除'), findsOneWidget);
      expect(client.writes, isEmpty);
      await _tap(tester, find.text('确认保存'));
      expect(client.writes.single.toJson(), {
        'title': _song.title,
        'artist': _song.artist,
        'albumArtist': _song.artist,
        'setAlbumArtist': true,
        'clearFields': ['year', 'lyrics'],
      });
    },
  );

  testWidgets('guards unsaved edits and lets users restore all fields', (
    tester,
  ) async {
    await _pumpPage(tester, client: _FakeEmbedServiceClient());
    await tester.pumpAndSettle();
    await tester.enterText(_input('标题'), 'Edited title');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的更改？'), findsOneWidget);
    await _tap(tester, find.text('继续编辑'));
    expect(_controllerFor(tester, '标题').text, 'Edited title');
    await _tap(tester, find.text('恢复'));
    await _tap(tester, find.text('全部恢复'));
    expect(_controllerFor(tester, '标题').text, _song.title);
    expect(_saveButton(tester).onPressed, isNull);
  });

  testWidgets('opens from a glass sheet and refreshes playback after saving', (
    tester,
  ) async {
    final player = _Player();
    final client = _FakeEmbedServiceClient(success: true);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeEmbedServiceConfigProvider.overrideWithValue(
            _configuredEmbedService,
          ),
          embedServiceClientProvider.overrideWithValue(client),
          musicRepositoryProvider.overrideWithValue(null),
          playerProvider.overrideWith((_) => player),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: (_, child) => StandardGlassHost(child: child!),
          home: Scaffold(
            body: Builder(
              builder: (host) => TextButton(
                onPressed: () => showEchoBottomSheet<void>(
                  context: host,
                  builder: (sheet) => EchoBottomSheet(
                    title: '歌曲操作',
                    child: EchoButton.secondary(
                      label: '编辑',
                      onPressed: () =>
                          openAfterEchoSheet(sheet, host, () async {
                            await Navigator.of(host).push(
                              EchoPageRoute<bool>(
                                context: host,
                                builder: (_) =>
                                    SongMetadataEditPage(song: _song),
                              ),
                            );
                          }, pushPage: true),
                    ),
                  ),
                ),
                child: const Text('操作'),
              ),
            ),
          ),
        ),
      ),
    );
    await _tap(tester, find.text('操作'));
    await _tap(tester, find.text('编辑'));
    await tester.enterText(_input('标题'), 'New title');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('保存修改'));
    expect(client.writes.single.toJson(), {
      'title': 'New title',
      'artist': _song.artist,
    });
    expect(player.refreshedSong, _song.id);
    expect(find.text('操作'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'phone editor mounts at most one EditableText per frame and activates tapped previews immediately',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 1020);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeEmbedServiceConfigProvider.overrideWithValue(
              const EmbedServiceConfig(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (host) => TextButton(
                  onPressed: () {
                    Navigator.of(host).push(
                      EchoPageRoute<bool>(
                        context: host,
                        builder: (_) => SongMetadataEditPage(song: _song),
                      ),
                    );
                  },
                  child: const Text('打开编辑'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开编辑'));
      await tester.pump();

      var previousCount = find.byType(EditableText).evaluate().length;
      expect(previousCount, 0);

      var sawIncrementalStep = false;
      var tappedPreviewEarly = false;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final count = find.byType(EditableText).evaluate().length;
        expect(count - previousCount, lessThanOrEqualTo(1));
        if (count > 0 && count < 4) {
          sawIncrementalStep = true;
          if (!tappedPreviewEarly) {
            final artistField = _echoField('专辑歌手');
            expect(
              find.descendant(
                of: artistField,
                matching: find.byType(EditableText),
              ),
              findsNothing,
            );
            await tester.tap(artistField);
            await tester.pump();
            expect(
              find.descendant(
                of: artistField,
                matching: find.byType(EditableText),
              ),
              findsOneWidget,
            );
            tappedPreviewEarly = true;
            previousCount = find.byType(EditableText).evaluate().length;
            continue;
          }
        }
        previousCount = count;
      }

      expect(sawIncrementalStep, isTrue);
      expect(tappedPreviewEarly, isTrue);
      await tester.pumpAndSettle();
      expect(_controllerFor(tester, '标题').text, _song.title);
      expect(tester.takeException(), isNull);
    },
  );
}
