import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/features/player/widgets/play_queue_sheet.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:echoes/widgets/cover_art_image.dart';
import 'package:echoes/widgets/song_list_item.dart';
import 'package:echoes/widgets/playing_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassButton, LightweightLiquidGlass;

import '../../helpers/standard_glass_host.dart';

void main() {
  final songs = <Song>[
    Song(id: 'a', title: 'Current song', artist: 'First artist'),
    Song(
      id: 'b',
      title: 'A long queued song title that may wrap at large text sizes',
      artist: 'Second artist with a long display name',
      isPreview: true,
      previewCoverUrl: 'https://images.example.test/preview.jpg',
    ),
  ];

  Widget buildSubject({
    required PlayerState state,
    required Future<void> Function(int) onSelect,
    required Future<void> Function() onClear,
    required QueueSongAction onOpenSongActions,
    void Function(int, int)? onReorder,
    ValueChanged<int>? onRemove,
    ValueChanged<PlaybackMode>? onModeChanged,
    Future<void> Function()? onSave,
    ValueChanged<bool>? onStopAfterQueue,
    double textScale = 1,
    ThemeData? theme,
    bool glass = false,
    EchoMediaVisuals? mediaVisuals,
    Color? albumColor,
  }) {
    return ProviderScope(
      child: MaterialApp(
        theme: theme ?? AppTheme.dark(),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: !glass,
            ),
            child: glass ? StandardGlassHost(child: child!) : child!,
          );
        },
        home: Scaffold(
          body: SizedBox.expand(
            child: PlayQueueSheetView(
              playerState: state,
              mediaVisuals: mediaVisuals,
              albumColor: albumColor,
              onSelect: onSelect,
              onClear: onClear,
              onOpenSongActions: onOpenSongActions,
              onReorder: onReorder,
              onRemove: onRemove,
              onModeChanged: onModeChanged,
              onSave: onSave,
              onStopAfterQueue: onStopAfterQueue,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('one track keeps its position and both repeat modes only', (
    tester,
  ) async {
    final modes = <PlaybackMode>[];
    for (final repeatOne in [false, true]) {
      await tester.pumpWidget(
        buildSubject(
          state: PlayerState(
            currentSong: songs.first,
            queue: [songs.first],
            loopMode: repeatOne ? LoopMode.one : LoopMode.off,
          ),
          onSelect: (_) async {},
          onClear: () async {},
          onOpenSongActions: (_, _, _) async {},
          onModeChanged: modes.add,
          onReorder: (_, _) {},
        ),
      );
      await tester.pump();
      expect(find.text('1 / 1 首'), findsOneWidget);
      expect(find.bySemanticsLabel('定位当前歌曲'), findsNothing);
      expect(find.bySemanticsLabel('随机播放'), findsNothing);
      expect(find.byType(ReorderableDragStartListener), findsNothing);
      await tester.tap(
        find.bySemanticsLabel(repeatOne ? '单曲循环，切换到列表循环' : '列表循环，切换到单曲循环'),
      );
    }
    expect(modes, [PlaybackMode.repeatOne, PlaybackMode.repeatAll]);
  });

  testWidgets(
    'multi-track controls share one padded pill and keep action gaps',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        buildSubject(
          state: PlayerState(
            currentSong: songs.first,
            queue: [
              songs.first,
              Song(id: 'b', title: 'Next song'),
            ],
          ),
          theme: AppTheme.light(),
          glass: true,
          onSelect: (_) async {},
          onClear: () async {},
          onOpenSongActions: (_, _, _) async {},
          onModeChanged: (_) {},
          onSave: () async {},
          onStopAfterQueue: (_) {},
        ),
      );
      // The animated glass layer can continue scheduling frames while idle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final capsule = find.byWidgetPredicate(
        (w) => w is EchoGlassSurface && w.kind == EchoGlassKind.control,
      );
      final shuffle = find.bySemanticsLabel('随机播放');
      final repeat = find.bySemanticsLabel('列表循环，切换到单曲循环');
      final locate = find.bySemanticsLabel('定位当前歌曲');
      final close = find.bySemanticsLabel('关闭播放队列');
      expect(capsule, findsOneWidget);
      expect(
        find.descendant(of: capsule, matching: find.byType(EchoGlassOrb)),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate((w) => w is EchoGlassOrb && !w.embedded),
        findsOneWidget,
      );
      expect(find.byType(LightweightLiquidGlass), findsOneWidget);
      expect(
        tester
            .widgetList<GlassButton>(find.byType(GlassButton))
            .every((w) => !w.useOwnLayer),
        isTrue,
      );
      expect(tester.getSize(shuffle), const Size.square(48));
      expect(tester.getSize(repeat), const Size.square(48));
      double gap(Finder a, Finder b) =>
          tester.getRect(b).left - tester.getRect(a).right;
      expect(
        tester.getRect(shuffle).left - tester.getRect(capsule).left,
        closeTo(4, .001),
      );
      expect(gap(shuffle, repeat), closeTo(4, .001));
      expect(
        tester.getRect(capsule).right - tester.getRect(repeat).right,
        closeTo(4, .001),
      );
      expect(gap(capsule, locate), 8);
      expect(gap(locate, close), 8);
      final selected = find.byWidgetPredicate(
        (w) => w is EchoIconButton && w.icon == AppIcons.repeat && w.selected,
      );
      final context = tester.element(selected);
      final fill = tester
          .widgetList<DecoratedBox>(
            find.descendant(of: selected, matching: find.byType(DecoratedBox)),
          )
          .map((w) => w.decoration)
          .whereType<BoxDecoration>()
          .singleWhere((d) => d.color == EchoGlass.selectionFill(context));
      expect(fill.boxShadow, isNotEmpty);
      expect(fill.boxShadow, EchoGlass.selectionShadow(context));

      final save = find.bySemanticsLabel('保存队列到歌单');
      final stop = find.bySemanticsLabel('播完队列停止');
      final clear = find.bySemanticsLabel(RegExp('清空后续播放队列'));
      expect(gap(save, stop), 8);
      expect(gap(stop, clear), 8);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'queue exposes modes, save and end-of-queue actions on a narrow phone',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      final modes = <PlaybackMode>[];
      bool saved = false, stop = false;
      await tester.pumpWidget(
        buildSubject(
          state: PlayerState(
            currentSong: songs.first,
            queue: songs,
            currentIndex: 0,
          ),
          textScale: 2,
          onSelect: (index) async {},
          onClear: () async {},
          onOpenSongActions: (_, _, _) async {},
          onModeChanged: modes.add,
          onSave: () async => saved = true,
          onStopAfterQueue: (value) => stop = value,
        ),
      );
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('随机播放'));
      await tester.tap(find.bySemanticsLabel('列表循环，切换到单曲循环'));
      await tester.tap(find.bySemanticsLabel('保存队列到歌单'));
      await tester.tap(find.bySemanticsLabel('播完队列停止'));
      await tester.pump();
      expect(modes, [PlaybackMode.shuffle, PlaybackMode.repeatOne]);
      expect(saved && stop, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('queue rows remain operable at 200% text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final selected = <int>[];
    var cleared = 0;
    final opened = <int>[];
    await tester.pumpWidget(
      buildSubject(
        state: PlayerState(
          currentSong: songs.first,
          queue: songs,
          currentIndex: 0,
        ),
        textScale: 2,
        onSelect: (index) async => selected.add(index),
        onClear: () async => cleared += 1,
        onOpenSongActions: (context, index, song) async => opened.add(index),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel('关闭播放队列'), findsOneWidget);
    expect(find.byType(EchoSongRow), findsNWidgets(2));
    expect(find.byType(CoverArtImage), findsNWidgets(2));
    expect(find.bySemanticsLabel(RegExp('当前歌曲，已暂停')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('试听')), findsOneWidget);
    expect(
      tester.widget<PlayingIndicator>(find.byType(PlayingIndicator)).isPlaying,
      isFalse,
    );
    expect(find.text('2'), findsNothing);
    final covers = tester.widgetList<CoverArtImage>(find.byType(CoverArtImage));
    expect(covers.last.coverArtId, songs.last.artworkReference);
    expect(find.bySemanticsLabel(RegExp('更多操作')), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byType(ReorderableListView),
        matching: find.byType(EchoDivider),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text(songs[1].title));
    await tester.pump();
    await tester.tap(find.text(songs[1].title));
    await tester.pump();
    expect(selected, <int>[1]);
    expect(opened, isEmpty);

    final secondMore = find.bySemanticsLabel('${songs[1].title}，更多操作');
    await tester.drag(find.byType(ReorderableListView), const Offset(0, -160));
    await tester.pump();
    final moreSize = tester.getSize(secondMore);
    expect(moreSize.width, greaterThanOrEqualTo(48));
    expect(moreSize.height, greaterThanOrEqualTo(48));
    await tester.tap(secondMore);
    await tester.pump();
    expect(selected, <int>[1]);
    expect(opened, <int>[1]);

    await tester.drag(find.byType(ReorderableListView), const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.longPress(find.text(songs.first.title));
    await tester.pump();
    expect(selected, <int>[1]);
    expect(opened, <int>[1, 0]);

    final clearQueue = find.bySemanticsLabel(RegExp('清空后续播放队列'));
    await tester.tap(clearQueue);
    await tester.pumpAndSettle();
    expect(cleared, 0);
    await tester.tap(find.text('清空后续队列'));
    await tester.pumpAndSettle();
    expect(cleared, 1);
  });

  testWidgets(
    'up next heading stays put when dragging a song into first place',
    (tester) async {
      var queue = [
        songs.first,
        Song(id: 'b', title: 'Next song'),
        Song(id: 'c', title: 'Later song'),
      ];
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, update) => buildSubject(
            state: PlayerState(currentSong: songs.first, queue: queue),
            onSelect: (_) async {},
            onClear: () async {},
            onOpenSongActions: (_, _, _) async {},
            onReorder: (from, to) => update(() {
              queue = [...queue];
              queue.insert(to, queue.removeAt(from));
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final heading = find.text('接下来播放');
      final headingY = tester.getTopLeft(heading).dy;
      final handles = find.byType(ReorderableDragStartListener);
      final target = tester.getCenter(handles.at(1));
      final drag = await tester.startGesture(tester.getCenter(handles.at(2)));
      await drag.moveBy(const Offset(0, -20));
      await tester.pump();
      await drag.moveTo(target + const Offset(0, 24));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(heading).dy, headingY);

      await drag.up();
      await tester.pumpAndSettle();
      expect(queue.map((song) => song.id), ['a', 'c', 'b']);
      expect(tester.getTopLeft(heading).dy, headingY);
    },
  );

  testWidgets(
    'up next heading stays put when dragging the first upcoming song down',
    (tester) async {
      var queue = [
        songs.first,
        Song(id: 'b', title: 'Next song'),
        Song(id: 'c', title: 'Later song'),
      ];
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, update) => buildSubject(
            state: PlayerState(currentSong: songs.first, queue: queue),
            onSelect: (_) async {},
            onClear: () async {},
            onOpenSongActions: (_, _, _) async {},
            onReorder: (from, to) => update(() {
              queue = [...queue];
              queue.insert(to, queue.removeAt(from));
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final heading = find.text('接下来播放');
      final headingY = tester.getTopLeft(heading).dy;
      final handles = find.byType(ReorderableDragStartListener);
      final start = tester.getCenter(handles.at(1));
      final target = tester.getCenter(handles.at(2));
      final drag = await tester.startGesture(start);
      await drag.moveBy(const Offset(0, 20));
      await tester.pumpAndSettle();

      final floatingCard = find.byWidgetPredicate(
        (w) =>
            w is Material &&
            w.borderRadius != null &&
            find
                .descendant(
                  of: find.byWidget(w),
                  matching: find.text('Next song'),
                )
                .evaluate()
                .isNotEmpty,
      );
      expect(floatingCard, findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(PlayQueueSheetView),
          matching: find.text('接下来播放'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: floatingCard, matching: find.text('接下来播放')),
        findsNothing,
      );
      expect(tester.getTopLeft(heading).dy, headingY);

      for (final fraction in [.35, .60, .85, 1.0]) {
        await drag.moveTo(Offset.lerp(start, target, fraction)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(heading).dy, headingY);

      await drag.up();
      await tester.pumpAndSettle();
      expect(queue.map((song) => song.id), ['a', 'c', 'b']);
      expect(tester.getTopLeft(heading).dy, headingY);
    },
  );

  testWidgets(
    'dragging the current song floats only its row without section headings',
    (tester) async {
      final current = Song(id: 'cur', title: 'Current track');
      var queue = [
        Song(id: 'prev', title: 'Played track'),
        current,
        Song(id: 'next', title: 'Next track'),
      ];
      var currentIndex = 1;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, update) => buildSubject(
            state: PlayerState(
              currentSong: current,
              currentIndex: currentIndex,
              queue: queue,
            ),
            onSelect: (_) async {},
            onClear: () async {},
            onOpenSongActions: (_, _, _) async {},
            onReorder: (from, to) => update(() {
              queue = [...queue];
              queue.insert(to, queue.removeAt(from));
              currentIndex = queue.indexOf(current);
            }),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowTop = tester.getTopLeft(find.text('Current track')).dy;
      final handles = find.byType(ReorderableDragStartListener);
      final start = tester.getCenter(handles.at(1));
      final target = tester.getCenter(handles.at(2));
      final drag = await tester.startGesture(start);
      await drag.moveBy(const Offset(0, 20));
      await tester.pumpAndSettle();

      final floatingCard = find.byWidgetPredicate(
        (w) =>
            w is Material &&
            w.borderRadius != null &&
            find
                .descendant(
                  of: find.byWidget(w),
                  matching: find.text('Current track'),
                )
                .evaluate()
                .isNotEmpty,
      );
      expect(floatingCard, findsOneWidget);
      expect(
        find.descendant(of: floatingCard, matching: find.text('正在播放')),
        findsNothing,
      );
      expect(
        find.descendant(of: floatingCard, matching: find.text('接下来播放')),
        findsNothing,
      );
      expect(
        (tester.getTopLeft(find.text('Current track')).dy - (rowTop + 20))
            .abs(),
        lessThan(4.0),
      );

      for (final fraction in [.35, .60, .85, 1.0]) {
        await drag.moveTo(Offset.lerp(start, target, fraction)!);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await drag.up();
      await tester.pumpAndSettle();
      expect(queue.map((song) => song.id), ['prev', 'next', 'cur']);
      expect(currentIndex, 2);
    },
  );

  testWidgets(
    'locate, reorder and swipe work deep in a queue with duplicates',
    (tester) async {
      final current = Song(id: 'same', title: 'Repeated track');
      var queue = List.generate(200, (i) => Song(id: '$i', title: 'Song $i'));
      queue[149] = queue[150] = current;
      var currentIndex = 150;
      final moves = <(int, int)>[];
      final removals = <int>[];
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, update) {
            return buildSubject(
              state: PlayerState(
                queue: queue,
                currentIndex: currentIndex,
                currentSong: current,
              ),
              onSelect: (_) async {},
              onClear: () async {},
              onOpenSongActions: (_, _, _) async {},
              onReorder: (from, to) => update(() {
                moves.add((from, to));
                queue = [...queue];
                queue.insert(to, queue.removeAt(from));
                if (from == currentIndex) currentIndex = to;
              }),
              onRemove: (index) => update(() {
                removals.add(index);
                queue = [...queue]..removeAt(index);
                if (index < currentIndex) currentIndex--;
              }),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byType(ReorderableListView);
      final active = find.byWidgetPredicate(
        (row) => row is EchoSongRow && row.isCurrent,
      );
      final fraction =
          (tester.getTopLeft(active).dy - tester.getTopLeft(list).dy) /
          tester.getSize(list).height;
      expect(fraction, inInclusiveRange(0.17, 0.32));
      final controller = tester
          .widget<ReorderableListView>(list)
          .scrollController!;
      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(active, findsNothing);
      await tester.tap(find.bySemanticsLabel('定位当前歌曲'));
      await tester.pumpAndSettle();
      expect(active.hitTestable(), findsOneWidget);

      final handle = find.byWidgetPredicate(
        (w) => w is ReorderableDragStartListener && w.index == currentIndex,
      );
      final nextHandle = find.byWidgetPredicate(
        (w) => w is ReorderableDragStartListener && w.index == currentIndex + 1,
      );
      final distance =
          tester.getCenter(nextHandle).dy - tester.getCenter(handle).dy;
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      // Drag through the item's midpoint before settling over the next handle.
      for (final fraction in [.35, .60, .85, 1.0]) {
        await gesture.moveTo(
          tester.getCenter(nextHandle) - Offset(0, (1 - fraction) * distance),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(moves, [(150, 151)]);

      final duplicate = find.byWidgetPredicate(
        (w) => w is EchoSongRow && w.index == 149,
      );
      await tester.drag(duplicate, const Offset(-700, 0));
      await tester.pumpAndSettle();
      expect(removals, [149]);
      expect(currentIndex, 150);
      expect(active.hitTestable(), findsOneWidget);
    },
  );

  testWidgets('queue content consumes the panel media color scope', (
    tester,
  ) async {
    final visuals = EchoMediaVisuals.fallback(
      brightness: Brightness.dark,
      seed: const Color(0xFFBFD7EA),
    );
    await tester.pumpWidget(
      buildSubject(
        state: PlayerState(
          currentSong: songs.first,
          queue: songs,
          currentIndex: 0,
        ),
        mediaVisuals: visuals,
        albumColor: const Color(0xFF7B1E3A),
        onSelect: (_) async {},
        onClear: () async {},
        onOpenSongActions: (context, index, song) async {},
      ),
    );
    await tester.pump();

    final surface = tester.widget<EchoGlassSurface>(
      find.byType(EchoGlassSurface).first,
    );
    expect(surface.kind, EchoGlassKind.sheet);
    final currentTitle = tester.widget<Text>(find.text(songs.first.title));
    expect(surface.color, visuals.panelSurface);
    expect(currentTitle.style?.color, visuals.controlAccent);
  });

  testWidgets('empty queue explains the state and disables clear', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildSubject(
        state: PlayerState(),
        onSelect: (_) async {},
        onClear: () async {},
        onOpenSongActions: (context, index, song) async {},
      ),
    );
    await tester.pump();

    expect(find.text('队列为空'), findsOneWidget);
    final clear = tester.widget<EchoIconButton>(
      find.byWidgetPredicate(
        (w) => w is EchoIconButton && w.label.startsWith('清空后续'),
      ),
    );
    expect(clear.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'stop-after-queue feedback hugs its label pill on a wide queue sheet',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(640, 800);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildSubject(
          state: PlayerState(currentSong: songs.first, queue: songs),
          onSelect: (_) async {},
          onClear: () async {},
          onOpenSongActions: (_, _, _) async {},
          onSave: () async {},
          onStopAfterQueue: (_) {},
        ),
      );
      await tester.pump();

      final stop = find.bySemanticsLabel('播完队列停止');
      final feedback = find.descendant(
        of: stop,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.position == DecorationPosition.foreground,
        ),
      );
      expect(
        tester.getSize(feedback).width,
        lessThan(tester.getSize(stop).width),
      );
      expect(tester.getSize(feedback).height, 48);
    },
  );
}
