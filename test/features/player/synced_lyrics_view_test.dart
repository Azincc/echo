import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/lyrics_line.dart';
import 'package:echoes/data/models/structured_lyrics.dart';
import 'package:echoes/features/player/widgets/synced_lyrics_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassAdaptiveScope, GlassQuality;
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

void main() {
  final lyrics = StructuredLyrics(
    synced: true,
    lines: <LyricsLine>[
      LyricsLine(startMs: 0, value: 'Opening line'),
      LyricsLine(startMs: 1000, value: 'Second line 第二行'),
      LyricsLine(startMs: 2000, value: 'Current line'),
      LyricsLine(startMs: 3000, value: 'Closing line'),
    ],
  );

  Widget buildSubject({
    required Duration position,
    required Future<void> Function(Duration) onSeek,
    double textScale = 1,
    bool disableAnimations = true,
    GlassQuality? quality,
    StructuredLyrics? subjectLyrics,
    int calibrationMs = 0,
    TextDirection textDirection = TextDirection.ltr,
  }) {
    return MaterialApp(
      theme: AppTheme.dark(),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: quality == null
              ? child!
              : GlassAdaptiveScope(
                  minQuality: quality,
                  maxQuality: quality,
                  initialQuality: quality,
                  child: child!,
                ),
        );
      },
      home: Directionality(
        textDirection: textDirection,
        child: Scaffold(
          body: SyncedLyricsSurface(
            lyrics: subjectLyrics ?? lyrics,
            calibrationMs: calibrationMs,
            position: position,
            onSeek: onSeek,
          ),
        ),
      ),
    );
  }

  testWidgets(
    'local calibration moves highlighting and seek together without mutating lyrics',
    (tester) async {
      final subject = StructuredLyrics(
        synced: true,
        offsetMs: 200,
        lines: lyrics.lines,
      );
      final seeks = <Duration>[];
      Future<void> display(int ms) async {
        await tester.pumpWidget(
          buildSubject(
            position: const Duration(milliseconds: 2000),
            subjectLyrics: subject,
            calibrationMs: ms,
            onSeek: (target) async => seeks.add(target),
          ),
        );
        await tester.pumpAndSettle();
      }

      await display(500);
      expect(find.bySemanticsLabel(RegExp('当前歌词，Second line')), findsOneWidget);
      await tester.tap(find.text('Current line'));
      await display(-500);
      expect(
        find.bySemanticsLabel(RegExp('当前歌词，Current line')),
        findsOneWidget,
      );
      await tester.tap(find.text('Opening line'));
      expect(seeks, [const Duration(milliseconds: 2700), Duration.zero]);
      expect(subject.offsetMs, 200);
    },
  );

  testWidgets('announces the current line and exposes semantic seek actions', (
    tester,
  ) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      buildSubject(
        position: const Duration(milliseconds: 2500),
        onSeek: (target) async => seeks.add(target),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel(RegExp('当前歌词，Current line')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('跳转到 0:03')), findsOneWidget);
    expect(find.text('Current line'), findsOneWidget);

    final activeStyle = tester.widget<AnimatedDefaultTextStyle>(
      find.byKey(const ValueKey<String>('lyrics-primary-style-2')),
    );
    final inactiveStyle = tester.widget<AnimatedDefaultTextStyle>(
      find.byKey(const ValueKey<String>('lyrics-primary-style-0')),
    );
    expect(activeStyle.style.fontSize, 22);
    expect(activeStyle.style.fontWeight, FontWeight.w700);
    expect(inactiveStyle.style.fontSize, activeStyle.style.fontSize);
    expect(inactiveStyle.style.fontWeight, activeStyle.style.fontWeight);
    expect(activeStyle.duration, Duration.zero);

    final activeMarker = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey<String>('lyrics-line-marker-2')),
    );
    final inactiveMarker = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey<String>('lyrics-line-marker-0')),
    );
    expect(activeMarker.opacity, 1);
    expect(inactiveMarker.opacity, 0);
    expect(
      tester
          .getSize(find.byKey(const ValueKey<String>('lyrics-line-2')))
          .height,
      greaterThanOrEqualTo(48),
    );

    await tester.tap(find.text('Closing line'));
    await tester.pump();
    expect(seeks, <Duration>[const Duration(seconds: 3)]);
  });

  testWidgets('one viewport mask softens the edges of the lyric list', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildSubject(position: Duration.zero, onSeek: (_) async {}),
    );
    await tester.pumpAndSettle();

    final mask = find.ancestor(
      of: find.byType(ScrollablePositionedList),
      matching: find.byType(ShaderMask),
    );
    expect(mask, findsOneWidget);
    expect(tester.widget<ShaderMask>(mask).blendMode, BlendMode.dstIn);
    final visibleBlur = find.byWidgetPredicate(
      (w) => w is ImageFiltered && w.enabled,
    );
    expect(visibleBlur, findsNothing);
    await tester.pumpWidget(
      buildSubject(
        position: const Duration(seconds: 2),
        disableAnimations: false,
        quality: GlassQuality.standard,
        onSeek: (_) async {},
      ),
    );
    await tester.pumpAndSettle();
    expect(visibleBlur, findsNothing);
    double alpha(int i) => tester
        .widget<AnimatedDefaultTextStyle>(
          find.byKey(ValueKey('lyrics-primary-style-$i')),
        )
        .style
        .color!
        .a;
    expect(alpha(0), lessThan(alpha(1)));
  });

  testWidgets(
    'lyrics use color depth without row filters and clear it while browsing',
    (tester) async {
      final longLyrics = StructuredLyrics(
        synced: true,
        lines: [
          for (var i = 0; i < 200; i++)
            LyricsLine(startMs: i * 1000, value: 'Line $i'),
        ],
      );
      Future<void> display(GlassQuality quality) async {
        await tester.pumpWidget(
          buildSubject(
            position: const Duration(seconds: 100),
            disableAnimations: false,
            subjectLyrics: longLyrics,
            quality: quality,
            onSeek: (_) async {},
          ),
        );
        await tester.pumpAndSettle();
      }

      final filters = find.descendant(
        of: find.byType(ScrollablePositionedList),
        matching: find.byType(ImageFiltered),
      );
      await display(GlassQuality.minimal);
      expect(filters, findsNothing);
      await display(GlassQuality.standard);
      expect(filters, findsNothing);
      double lineAlpha() => tester
          .widget<AnimatedDefaultTextStyle>(
            find.byKey(const ValueKey('lyrics-primary-style-102')),
          )
          .style
          .color!
          .a;
      final dimmed = lineAlpha();
      final drag = await tester.startGesture(
        tester.getCenter(find.byType(ScrollablePositionedList)),
      );
      await drag.moveBy(const Offset(0, -60));
      await tester.pump();
      expect(filters, findsNothing);
      expect(lineAlpha(), greaterThan(dimmed));
      await drag.cancel();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('invisible current lines do not show the emphasis rail', (
    tester,
  ) async {
    final lyricsWithGap = StructuredLyrics(
      synced: true,
      lines: <LyricsLine>[
        LyricsLine(startMs: 0, value: 'Opening line'),
        LyricsLine(startMs: 1000, value: ' \t\u200B\u2060\uFEFF '),
        LyricsLine(startMs: 2000, value: '♪ … 👩‍🎤'),
      ],
    );

    await tester.pumpWidget(
      buildSubject(
        position: const Duration(milliseconds: 1200),
        onSeek: (_) async {},
        subjectLyrics: lyricsWithGap,
      ),
    );
    await tester.pump();

    final invisibleMarker = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey<String>('lyrics-line-marker-1')),
    );
    expect(invisibleMarker.opacity, 0);
    expect(find.bySemanticsLabel(RegExp('当前歌词')), findsNothing);

    await tester.pumpWidget(
      buildSubject(
        position: const Duration(milliseconds: 2200),
        onSeek: (_) async {},
        subjectLyrics: lyricsWithGap,
      ),
    );
    await tester.pump();

    final visibleSymbolMarker = tester.widget<AnimatedOpacity>(
      find.byKey(const ValueKey<String>('lyrics-line-marker-2')),
    );
    expect(visibleSymbolMarker.opacity, 1);
    expect(find.bySemanticsLabel(RegExp('当前歌词，♪ … 👩‍🎤')), findsOneWidget);
  });

  testWidgets('bilingual lines wrap at 200% and reduced motion stays static', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final longLyrics = StructuredLyrics(
      synced: true,
      lines: <LyricsLine>[
        LyricsLine(startMs: 0, value: 'Opening line'),
        LyricsLine(
          startMs: 1000,
          value:
              'A deliberately long translated lyric that must wrap naturally '
              '这是一句需要在窄屏和大字体下自然换行的双语歌词',
        ),
        LyricsLine(startMs: 2000, value: 'Closing line'),
      ],
    );

    await tester.pumpWidget(
      buildSubject(
        position: const Duration(milliseconds: 1200),
        onSeek: (_) async {},
        textScale: 2,
        subjectLyrics: longLyrics,
      ),
    );
    await tester.pump();

    expect(
      find.text(
        'A deliberately long translated lyric that must wrap naturally',
      ),
      findsOneWidget,
    );
    expect(find.text('这是一句需要在窄屏和大字体下自然换行的双语歌词'), findsOneWidget);
    expect(
      tester
          .getSize(find.byKey(const ValueKey<String>('lyrics-line-1')))
          .height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester
          .widget<AnimatedDefaultTextStyle>(
            find.byKey(const ValueKey<String>('lyrics-primary-style-1')),
          )
          .duration,
      Duration.zero,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('start alignment mirrors the emphasis rail in RTL', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildSubject(
        position: const Duration(milliseconds: 2500),
        onSeek: (_) async {},
        textDirection: TextDirection.rtl,
      ),
    );
    await tester.pump();

    final primary = tester.widget<Text>(
      find.byKey(const ValueKey<String>('lyrics-primary-2')),
    );
    expect(primary.textAlign, TextAlign.start);

    final markerRect = tester.getRect(
      find.byKey(const ValueKey<String>('lyrics-line-marker-2')),
    );
    final textRect = tester.getRect(
      find.byKey(const ValueKey<String>('lyrics-primary-2')),
    );
    expect(markerRect.left, greaterThan(textRect.right));
  });

  testWidgets('highlight animates scale and color without reflowing lyrics', (
    tester,
  ) async {
    final position = ValueNotifier<Duration>(
      const Duration(milliseconds: 1200),
    );
    addTearDown(position.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(disableAnimations: false),
            child: child!,
          );
        },
        home: Scaffold(
          body: ValueListenableBuilder<Duration>(
            valueListenable: position,
            builder: (context, value, child) {
              return SyncedLyricsSurface(
                lyrics: lyrics,
                position: value,
                onSeek: (_) async {},
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<AnimatedDefaultTextStyle>(
            find.byKey(const ValueKey<String>('lyrics-primary-style-1')),
          )
          .duration,
      const Duration(milliseconds: 220),
    );

    final row = find.byKey(const ValueKey<String>('lyrics-line-1'));
    final initialHeight = tester.getSize(row).height;
    final initialColor = _resolvedTextStyle(
      tester,
      const ValueKey<String>('lyrics-primary-style-1'),
    ).color;
    double lineScale(int index) {
      return tester
          .widgetList<ScaleTransition>(
            find.ancestor(
              of: find.byKey(ValueKey<String>('lyrics-primary-$index')),
              matching: find.byType(ScaleTransition),
            ),
          )
          .first
          .scale
          .value;
    }

    expect(lineScale(1), 1);
    expect(lineScale(2), closeTo(0.90, 0.001));
    position.value = const Duration(milliseconds: 2500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));

    final becomingCurrent = _resolvedTextStyle(
      tester,
      const ValueKey<String>('lyrics-primary-style-2'),
    );
    final becomingInactive = _resolvedTextStyle(
      tester,
      const ValueKey<String>('lyrics-primary-style-1'),
    );
    expect(becomingCurrent.fontSize, 22);
    expect(becomingInactive.fontSize, 22);
    expect(becomingInactive.color, isNot(initialColor));
    expect(lineScale(1), inExclusiveRange(0.90, 1));
    expect(lineScale(2), inExclusiveRange(0.90, 1));
    expect(tester.getSize(row).height, initialHeight);

    await tester.pump(const Duration(milliseconds: 110));
    expect(
      _resolvedTextStyle(
        tester,
        const ValueKey<String>('lyrics-primary-style-2'),
      ).fontSize,
      22,
    );
    expect(
      _resolvedTextStyle(
        tester,
        const ValueKey<String>('lyrics-primary-style-1'),
      ).fontSize,
      22,
    );
    expect(lineScale(1), closeTo(0.90, 0.001));
    expect(lineScale(2), 1);
    expect(tester.getSize(row).height, initialHeight);
  });

  testWidgets(
    'user scrolling pauses follow and resumes after the idle window',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final longLyrics = StructuredLyrics(
        synced: true,
        lines: <LyricsLine>[
          for (var index = 0; index < 30; index += 1)
            LyricsLine(startMs: index * 1000, value: 'Lyric line $index'),
        ],
      );
      final position = ValueNotifier<Duration>(const Duration(seconds: 8));
      addTearDown(position.dispose);
      final playedLines = <Duration>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: ValueListenableBuilder<Duration>(
              valueListenable: position,
              builder: (context, value, child) {
                return SyncedLyricsSurface(
                  lyrics: longLyrics,
                  position: value,
                  onSeek: (_) async => fail('The timestamp plays the line'),
                  onPlayLine: (target) async => playedLines.add(target),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final list = find.byType(ScrollablePositionedList);
      final scrollable = find.descendant(
        of: list,
        matching: find.byType(Scrollable),
      );
      await tester.drag(list, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate((w) => w is ImageFiltered && w.enabled),
        findsNothing,
      );
      final pausedOffset = tester
          .state<ScrollableState>(scrollable)
          .position
          .pixels;

      position.value = const Duration(seconds: 22);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(pausedOffset, 0.5),
      );

      await tester.pump(const Duration(seconds: 3));
      expect(find.text('回到当前行'), findsOneWidget);
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(pausedOffset, 0.5),
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        isNot(closeTo(pausedOffset, 0.5)),
      );
      expect(find.text('回到当前行'), findsNothing);

      await tester.drag(list, const Offset(0, 120));
      await tester.pumpAndSettle();
      await tester.tap(find.text('回到当前行'));
      await tester.pumpAndSettle();
      expect(find.text('回到当前行'), findsNothing);
      expect(playedLines, isEmpty);

      await tester.drag(list, const Offset(0, 160));
      await tester.pumpAndSettle();
      final playLine = find.bySemanticsLabel(RegExp('播放此行'));
      final label = tester.getSemantics(playLine).label;
      final seconds = int.parse(label.split(':').last);
      await tester.tap(playLine);
      await tester.pumpAndSettle();
      expect(playedLines, [Duration(seconds: seconds)]);
      expect(find.text('回到当前行'), findsNothing);
    },
  );
}

TextStyle _resolvedTextStyle(WidgetTester tester, ValueKey<String> key) {
  final defaultTextStyle = find.descendant(
    of: find.byKey(key),
    matching: find.byType(DefaultTextStyle),
  );
  return tester.widget<DefaultTextStyle>(defaultTextStyle).style;
}
