import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/embed_service_config.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:echoes/data/sources/remote/external_track_media.dart';
import 'package:echoes/features/library/pages/song_metadata_edit_page.dart';
import 'package:echoes/providers/gd_music_provider.dart';
import 'package:echoes/providers/offline_download_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FileTags extends Fake implements EmbedServiceClient {
  @override
  Future<EditableSongMetadata?> readCurrentMetadata({
    required EmbedServiceConfig config,
    required Song song,
  }) async => const EditableSongMetadata(
    title: 'Moon',
    artist: 'A / B',
    album: 'Night',
    albumArtist: 'Original album artist',
  );
}

class _Sources extends Fake implements ExternalTrackMedia {
  final calls = <(String, String, int)>[];
  final results = <String, String>{'kuwo': 'Moon (Live)'};

  @override
  Future<List<Song>> searchMetadataCandidates({
    required String source,
    required String keyword,
    required int limit,
  }) async {
    calls.add((source, keyword, limit));
    final title = results[source];
    if (title == null) return [];
    return [
      Song(
        id: 'gd_${source}_1',
        title: title,
        artist: 'Soloist',
        album: 'Concert',
        isPreview: true,
        previewSource: source,
        previewTrackId: '1',
      ),
    ];
  }
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is EchoTextField && widget.label == label,
  description: 'EchoTextField labeled $label',
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<_Sources> _openMatch(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final sources = _Sources();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        activeEmbedServiceConfigProvider.overrideWithValue(
          const EmbedServiceConfig(
            enabled: true,
            baseUrl: 'https://embed.test',
            apiKey: 'test-key',
          ),
        ),
        embedServiceClientProvider.overrideWithValue(_FileTags()),
        externalTrackMediaProvider.overrideWithValue(sources),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: SongMetadataEditPage(
          song: Song(
            id: '1',
            title: 'Moon',
            artist: 'A / B',
            album: 'Night',
            path: 'Music/Moon.flac',
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _tap(tester, find.widgetWithText(EchoButton, '在线匹配'));
  expect(sources.calls, isEmpty);
  return sources;
}

void main() {
  testWidgets('searches selected dimensions and applies only candidate tags', (
    tester,
  ) async {
    final sources = await _openMatch(tester);
    await _tap(tester, find.bySemanticsLabel('专辑搜索维度，未选择'));
    await _tap(tester, find.bySemanticsLabel('歌手搜索维度，已选择'));
    await _tap(tester, find.widgetWithText(EchoButton, '搜索'));
    expect(
      sources.calls,
      unorderedEquals([
        ('netease', 'Moon - Night', 3),
        ('kuwo', 'Moon - Night', 3),
      ]),
    );

    await _tap(tester, find.text('Moon (Live)'));
    await _tap(tester, find.widgetWithText(EchoButton, '应用 3 个字段'));

    String value(String label) =>
        tester.widget<EchoTextField>(_field(label)).controller.text;
    expect(value('标题'), 'Moon (Live)');
    expect(value('歌手'), 'Soloist');
    expect(value('专辑'), 'Concert');
    expect(value('专辑歌手'), 'Original album artist');
  });

  testWidgets('retry keeps the other source until the query changes', (
    tester,
  ) async {
    final sources = await _openMatch(tester);
    await _tap(tester, find.widgetWithText(EchoButton, '搜索'));
    expect(find.text('没有匹配的歌曲'), findsOneWidget);
    expect(find.text('Moon (Live)'), findsOneWidget);

    sources.results['netease'] = 'Moon (Radio Edit)';
    await _tap(tester, find.bySemanticsLabel('刷新网易云音乐'));
    expect(sources.calls, hasLength(3));
    expect(sources.calls.last, ('netease', 'Moon - A, B', 3));
    expect(find.text('Moon (Radio Edit)'), findsOneWidget);
    expect(find.text('Moon (Live)'), findsOneWidget);

    await tester.enterText(
      find.descendant(of: _field('歌名'), matching: find.byType(TextField)),
      'Stars',
    );
    await tester.pumpAndSettle();
    expect(find.text('Moon (Radio Edit)'), findsNothing);
    expect(find.text('Moon (Live)'), findsNothing);
    expect(find.bySemanticsLabel('刷新网易云音乐'), findsNothing);
  });
}
