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
    double textScale = 1,
    EchoMediaVisuals? mediaVisuals,
    Color? albumColor,
  }) {
    return ProviderScope(
      child: MaterialApp(
        theme: AppTheme.dark(),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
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
            ),
          ),
        ),
      ),
    );
  }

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
    await tester.pump();
    expect(cleared, 1);
  });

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
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 112));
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
    final visuals = EchoMediaVisuals.fallback(seed: const Color(0xFFBFD7EA));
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

    final surface = tester.widget<EchoSurface>(find.byType(EchoSurface).first);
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
    expect(find.text('清空后续队列'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
