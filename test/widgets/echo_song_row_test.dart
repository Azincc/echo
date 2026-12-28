import 'dart:ui' show Tristate;

import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/features/discover/widgets/discover_media_widgets.dart';
import 'package:echoes/widgets/echo_artwork.dart';
import 'package:echoes/widgets/song_list_item.dart';
import 'package:echoes/widgets/playing_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final song = Song(
    id: 'song-1',
    title: '这是一首标题很长用于验证窄屏排版的歌曲',
    artist: '星海乐队与远方交响团',
    duration: 247,
    starred: true,
    isPreview: true,
  );

  testWidgets(
    'song row exposes current, favorite, download, preview, and more states',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var playCount = 0;
      var moreCount = 0;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 800),
                  textScaler: TextScaler.linear(2),
                ),
                child: EchoSongRow(
                  song: song,
                  isCurrent: true,
                  isPlaying: true,
                  isDownloaded: true,
                  onPressed: () => playCount += 1,
                  onMorePressed: () => moreCount += 1,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final rowSemantics = find.bySemanticsLabel(RegExp('正在播放.*已收藏.*已下载.*试听'));
      final moreSemantics = find.bySemanticsLabel('${song.title}，更多操作');

      expect(rowSemantics, findsOneWidget);
      expect(moreSemantics, findsOneWidget);
      final moreSize = tester.getSize(moreSemantics);
      expect(moreSize.width, greaterThanOrEqualTo(48));
      expect(moreSize.height, greaterThanOrEqualTo(48));
      expect(
        tester
            .widget<PlayingIndicator>(find.byType(PlayingIndicator))
            .isPlaying,
        isTrue,
      );
      expect(find.byIcon(AppIcons.heart), findsOneWidget);
      expect(find.byIcon(AppIcons.download), findsOneWidget);
      expect(find.byIcon(AppIcons.cloud), findsOneWidget);
      expect(find.byIcon(AppIcons.more), findsOneWidget);
      final title = tester.widget<Text>(find.text(song.title));
      expect(title.maxLines, isNull);
      expect(title.overflow, TextOverflow.visible);
      expect(tester.takeException(), isNull);

      await tester.tap(rowSemantics);
      await tester.tap(moreSemantics);
      expect((playCount, moreCount), (1, 1));
    },
  );

  testWidgets('row feedback wraps the artwork and the independent menu', (
    tester,
  ) async {
    var plays = 0;
    var menus = 0;
    final track = Song(id: 'test', title: 'Lilypad', artist: 'Amos Roddy');
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SizedBox(
              width: 395,
              child: DiscoverSongTile(
                song: track,
                onPressed: () => plays++,
                onOpenActions: () => menus++,
              ),
            ),
          ),
        ),
      ),
    );
    final tile = tester.getRect(find.byType(DiscoverSongTile));
    final art = tester.getRect(find.byType(EchoArtwork));
    final more = find.bySemanticsLabel('Lilypad 操作');
    final menu = tester.getRect(more);
    final ink = tester.element(more).echoColors.ink;
    final pressed = _rowFill(ink.withValues(alpha: .06));
    expect(tile.height, 72);
    expect(art.size, const Size.square(48));
    expect(menu.size, const Size.square(48));

    final hold = await tester.startGesture(art.center);
    await tester.pump(const Duration(milliseconds: 150));
    final fill = tester.getRect(pressed);
    expect(fill, Rect.fromLTWH(tile.left, tile.top + 4, tile.width, 64));
    expect(art.left - fill.left, 8);
    expect(art.top - fill.top, 8);
    expect(fill.right - menu.right, 8);
    expect(fill.center.dy, menu.center.dy);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getRect(pressed), fill);
    await hold.up();
    await tester.pump();
    expect(pressed, findsNothing);
    expect((plays, menus), (0, 1));

    final click = await tester.startGesture(menu.center);
    await tester.pump(const Duration(milliseconds: 150));
    expect(pressed, findsNothing);
    await click.up();
    await tester.pumpAndSettle();
    expect((plays, menus), (0, 2));
    await tester.tapAt(art.center);
    expect((plays, menus), (1, 2));
  });

  testWidgets(
    'minimal rows follow the selected density and show playback state',
    (tester) async {
      final track = Song(id: '1', title: 'Track', artist: 'Artist');
      for (final density in EchoDensity.values) {
        final playing = density == EchoDensity.compact;
        await tester.pumpWidget(
          MaterialApp(
            themeAnimationDuration: Duration.zero,
            theme: AppTheme.light(
              density: density,
              appearance: const EchoAppearance(
                songRowStyle: EchoSongRowStyle.minimal,
              ),
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: EchoSongRow(
                  song: track,
                  isCurrent: true,
                  isPlaying: playing,
                ),
              ),
            ),
          ),
        );
        expect(
          tester.getSize(find.byType(EchoSongRow)).height,
          EchoInteraction.forDensity(density).songRowHeight,
        );
        expect(
          tester
              .widget<PlayingIndicator>(find.byType(PlayingIndicator))
              .isPlaying,
          playing,
        );
      }
    },
  );

  testWidgets('legacy row maps its long-press menu to a visible more target', (
    tester,
  ) async {
    var menuCount = 0;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SongListItem(
              song: song,
              index: 4,
              variant: SongListItemVariant.albumTrack,
              onTap: () {},
              onLongPress: () => menuCount += 1,
            ),
          ),
        ),
      ),
    );

    expect(find.text('5'), findsOneWidget);
    final moreSemantics = find.bySemanticsLabel('${song.title}，更多操作');
    expect(moreSemantics, findsOneWidget);
    final moreSize = tester.getSize(moreSemantics);
    expect(moreSize.width, greaterThanOrEqualTo(48));
    expect(moreSize.height, greaterThanOrEqualTo(48));

    await tester.tap(moreSemantics);
    expect(menuCount, 1);
  });

  testWidgets('a menu-only row keeps static content at full emphasis', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: EchoSongRow(song: song, onMorePressed: () {}),
          ),
        ),
      ),
    );

    final rowSemantics = find.bySemanticsLabel(
      RegExp('${song.title}.*已收藏.*试听'),
    );
    final rowData = tester.getSemantics(rowSemantics).getSemanticsData();
    expect(rowData.flagsCollection.isButton, isFalse);
    expect(
      find.ancestor(
        of: find.text(song.title),
        matching: find.byType(AnimatedOpacity),
      ),
      findsNothing,
    );
    expect(find.bySemanticsLabel('${song.title}，更多操作'), findsOneWidget);
  });

  testWidgets('selection mode exposes selected state and replaces playback', (
    tester,
  ) async {
    var playCount = 0;
    var menuCount = 0;
    var toggleCount = 0;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: EchoSongRow(
              song: song,
              selectionMode: true,
              selected: true,
              onPressed: () => playCount += 1,
              onLongPress: () => menuCount += 1,
              onMorePressed: () => menuCount += 1,
              onToggleSelected: () => toggleCount += 1,
            ),
          ),
        ),
      ),
    );

    final row = find.bySemanticsLabel(RegExp('^${RegExp.escape(song.title)}，'));
    final toggle = find.bySemanticsLabel('取消选择 ${song.title}');
    expect(row, findsOneWidget);
    expect(toggle, findsOneWidget);
    expect(
      tester.getSemantics(row).flagsCollection.isSelected,
      Tristate.isTrue,
    );
    expect(find.bySemanticsLabel('${song.title}，更多操作'), findsNothing);
    final colors = tester.element(row).echoColors;
    expect(
      tester
          .widget<EchoIconButton>(find.byType(EchoIconButton))
          .backgroundColor,
      Colors.transparent,
    );
    final fill = tester.getRect(_rowFill(colors.selectionFill));
    final bounds = tester.getRect(find.byType(EchoSongRow));
    expect(fill, const EdgeInsets.symmetric(horizontal: 8).deflateRect(bounds));
    expect(fill.contains(tester.getCenter(toggle)), isTrue);
    expect(
      tester.widget<Icon>(find.byIcon(AppIcons.checkCircle)).color,
      colors.accent,
    );

    await tester.tap(row);
    await tester.tap(toggle);
    expect(toggleCount, 2);
    expect(playCount, 0);
    expect(menuCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('current row keeps a clean background without dark fill', (
    tester,
  ) async {
    for (final prominent in [false, true]) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: EchoSongRow(
                song: song,
                isCurrent: true,
                isPlaying: true,
                prominentCurrent: prominent,
                onPressed: () {},
              ),
            ),
          ),
        ),
      );

      final colors = tester.element(find.byType(EchoSongRow)).echoColors;
      expect(
        _rowFill(colors.ink.withValues(alpha: prominent ? .15 : .085)),
        findsNothing,
      );
      expect(_rowFill(Colors.transparent), findsOneWidget);
      expect(find.byType(PlayingIndicator), findsOneWidget);
      expect(
        tester.widget<Text>(find.text(song.title)).style?.color,
        colors.accent,
      );
    }
  });

  testWidgets('top-rank variant uses an explicit rank', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: EchoSongRow(
              song: song,
              variant: EchoSongRowVariant.topRank,
              rank: 2,
              onPressed: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Finder _rowFill(Color color) => find.ancestor(
  of: find.byType(EchoArtwork),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is DecoratedBox &&
        widget.position == DecorationPosition.background &&
        widget.decoration is BoxDecoration &&
        (widget.decoration as BoxDecoration).color == color,
  ),
);
