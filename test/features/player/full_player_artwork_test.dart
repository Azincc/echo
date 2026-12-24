import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/features/player/widgets/full_player_artwork.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:echoes/widgets/cover_art_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/mocks.dart';
import 'test_player_notifier.dart';

// The library currently wraps manual skips. Exercise the artwork against a
// transport that exposes only one direction at each queue boundary.
class _LinearQueue extends PlayerState {
  _LinearQueue(List<Song> songs, int index)
    : super(queue: songs, currentIndex: index, currentSong: songs[index]);

  @override
  bool get hasPrevious => currentIndex > 0;

  @override
  bool get hasNext => currentIndex < queue.length - 1;
}

void main() {
  final songs = [Song(id: 'a', title: 'First'), Song(id: 'b', title: 'Last')];
  final cover = find.byType(FullPlayerArtwork);

  Future<void> mount(WidgetTester tester, TestPlayerNotifier player) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerProvider.overrideWith((ref) => player)],
        child: MaterialApp(
          home: Center(
            child: Consumer(
              builder: (context, ref, _) => FullPlayerArtwork(
                song: ref.watch(playerProvider).currentSong!,
                size: 240,
                direction: 1,
                onSkip: (direction) =>
                    direction > 0 ? player.next() : player.previous(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a one-way queue allows only the available direction', (
    tester,
  ) async {
    final player = TestPlayerNotifier(_LinearQueue(songs, 1));
    await mount(tester, player);
    final blocked = await tester.startGesture(tester.getCenter(cover));
    await blocked.moveBy(const Offset(-100, 0));
    await tester.pump();
    expect(find.byType(CoverArtImage), findsOneWidget);
    await blocked.up();
    await tester.pumpAndSettle();
    expect(player.nextCount, 0);
    await tester.drag(cover, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(player.previousCount, 1);

    player.emit(_LinearQueue(songs, 0));
    await tester.pumpAndSettle();
    await tester.drag(cover, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(player.previousCount, 1);
    await tester.drag(cover, const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(player.nextCount, 1);
  });

  testWidgets('release rechecks queue changes and still allows shuffle', (
    tester,
  ) async {
    final player = TestPlayerNotifier(
      PlayerState(
        queue: songs,
        currentSong: songs.last,
        currentIndex: 1,
        shuffleEnabled: true,
      ),
    );
    await mount(tester, player);
    await tester.drag(cover, const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(player.nextCount, 1);
    final drag = await tester.startGesture(tester.getCenter(cover));
    await drag.moveBy(const Offset(-100, 0));
    await tester.pump();
    player.emit(_LinearQueue(songs, 1));
    await drag.up();
    await tester.pumpAndSettle();
    expect(player.nextCount, 1);
  });

  testWidgets('a pull upgrades once at rest and keeps the visible frame', (
    tester,
  ) async {
    final api = MockSubsonicApiClient();
    final song = Song(id: 'one', title: 'Track', coverArt: 'art');
    final player = TestPlayerNotifier(
      PlayerState(currentSong: song, queue: [song]),
    );
    final expansion = ValueNotifier(.1);
    addTearDown(expansion.dispose);
    ImageInfo frame(int width) {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.blue, BlendMode.src);
      final picture = recorder.endRecording();
      try {
        return ImageInfo(image: picture.toImageSync(width, width));
      } finally {
        picture.dispose();
      }
    }

    void cache(int size, Future<ImageInfo> frame) {
      final url = 'https://images.example.test/art?size=$size';
      when(() => api.getCoverArtUrl('art', size: size)).thenReturn(url);
      final key = CachedNetworkImageProvider(url, cacheKey: 'art_$size');
      imageCache.putIfAbsent(key, () => OneFrameImageStreamCompleter(frame));
      addTearDown(() => imageCache.evict(key));
    }

    final detail = Completer<ImageInfo>();
    cache(320, SynchronousFuture(frame(8)));
    cache(720, detail.future);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => player),
          subsonicApiClientProvider.overrideWithValue(api),
        ],
        child: MaterialApp(
          home: Center(
            child: ValueListenableBuilder<double>(
              valueListenable: expansion,
              builder: (context, t, _) => FullPlayerArtwork(
                song: song,
                size: 240,
                expansion: t,
                direction: 1,
                onSkip: (_) async {},
              ),
            ),
          ),
        ),
      ),
    );
    List<int> frames() => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .map((w) => w.image!.width)
        .toList();
    for (final t in [.46, .3, .99]) {
      expansion.value = t;
      await tester.pump();
      expect(frames(), [8]);
    }
    verifyNever(() => api.getCoverArtUrl('art', size: 720));
    expansion.value = 1;
    await tester.pump();
    expect(frames(), [8]);
    expect(find.byType(EchoSkeleton), findsNothing);
    detail.complete(frame(16));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(frames(), [8, 16]);
    await tester.pumpAndSettle();
    expansion.value = .25;
    await tester.pump();
    expect(frames(), [16]);
    verify(() => api.getCoverArtUrl('art', size: 720)).called(1);
  });

  testWidgets(
    'horizontal drag keeps outer shadow intact, shrinks first, and leaves a clear gap',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final player = TestPlayerNotifier(
        PlayerState(
          queue: songs,
          currentIndex: 0,
          currentSong: songs.first,
          isPlaying: true,
        ),
      );
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [playerProvider.overrideWith((ref) => player)],
          child: MaterialApp(
            home: ColoredBox(
              color: Colors.white,
              child: Center(
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: Padding(
                    padding: const EdgeInsets.all(60),
                    child: Consumer(
                      builder: (context, ref, _) => FullPlayerArtwork(
                        song: ref.watch(playerProvider).currentSong!,
                        size: 240,
                        direction: 1,
                        onSkip: (direction) =>
                            direction > 0 ? player.next() : player.previous(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<int> sampleBottomBleedMaxDarkness() async {
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        final data = bytes!.buffer.asUint8List();
        // Cover occupies [60, 300] x [60, 300] inside the 360x360 boundary.
        // Sample immediately below the cover box (y = 304..312) where
        // Clip.hardEdge previously sliced the drop shadow off to pure white.
        var maxShadowDelta = 0;
        for (var y = 304; y <= 312; y++) {
          for (var x = 140; x <= 220; x++) {
            final i = (y * image.width + x) * 4;
            final minChannel = <int>[
              data[i],
              data[i + 1],
              data[i + 2],
            ].reduce((a, b) => a < b ? a : b);
            final delta = 255 - minChannel;
            if (delta > maxShadowDelta) maxShadowDelta = delta;
          }
        }
        image.dispose();
        return maxShadowDelta;
      }

      // At rest, shadow bleeds naturally below the 240x240 cover box.
      final restShadow = await tester.runAsync(sampleBottomBleedMaxDarkness);
      expect(restShadow, greaterThan(10));

      // Initial pull: cover shrinks first without clipping its outer shadow,
      // and the neighbor does not pop in edge-to-edge yet.
      final gesture = await tester.startGesture(tester.getCenter(cover));
      await gesture.moveBy(const Offset(-40, 0));
      await tester.pump();

      final slot = find.byKey(const ValueKey('current_cover_slot'));
      expect(
        tester.widget<FractionalTranslation>(slot).translation.dx,
        lessThan(0),
      );
      final initialScale = tester
          .widget<Transform>(
            find.descendant(of: slot, matching: find.byType(Transform)).first,
          )
          .transform
          .storage[0];
      expect(initialScale, lessThan(0.92));
      expect(find.byType(CoverArtImage), findsOneWidget);

      final initialDragShadow = await tester.runAsync(
        sampleBottomBleedMaxDarkness,
      );
      expect(initialDragShadow, greaterThan(5));

      // Deeper drag: incoming neighbor peeks in while both cards remain scaled
      // and separated by an explicit horizontal gap instead of glued seams.
      await gesture.moveBy(const Offset(-110, 0));
      await tester.pump();
      expect(find.byType(CoverArtImage), findsNWidgets(2));
      final artFrames = find.descendant(
        of: cover,
        matching: find.byType(ClipRRect),
      );
      final rects = artFrames
          .evaluate()
          .map(
            (e) => tester.getRect(
              find.byElementPredicate((el) => identical(el, e)),
            ),
          )
          .toList();
      rects.sort((a, b) => a.left.compareTo(b.left));
      expect(rects[1].left - rects[0].right, greaterThan(12));

      await gesture.up();
      await tester.pumpAndSettle();
      final settledScale = tester
          .widget<Transform>(
            find.descendant(of: slot, matching: find.byType(Transform)).first,
          )
          .transform
          .storage[0];
      expect(settledScale, closeTo(1.0, 0.001));
    },
  );

  testWidgets(
    'shuffle previews known in-round neighbor cover and omits preview only at round end',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final round = [...songs, Song(id: 'c', title: 'End')];
      final player = TestPlayerNotifier(
        PlayerState(
          queue: round,
          currentSong: round.first,
          currentIndex: 0,
          shuffleEnabled: true,
        ),
      );
      await mount(tester, player);

      final inRoundDrag = await tester.startGesture(tester.getCenter(cover));
      await inRoundDrag.moveBy(const Offset(-140, 0));
      await tester.pump();
      expect(find.byType(CoverArtImage), findsNWidgets(2));
      await inRoundDrag.up();
      await tester.pumpAndSettle();
      expect(player.nextCount, 1);

      player.emit(
        PlayerState(
          queue: round,
          currentSong: round.last,
          currentIndex: round.length - 1,
          shuffleEnabled: true,
        ),
      );
      await tester.pumpAndSettle();

      final roundEndDrag = await tester.startGesture(tester.getCenter(cover));
      await roundEndDrag.moveBy(const Offset(-140, 0));
      await tester.pump();
      expect(find.byType(CoverArtImage), findsOneWidget);
      await roundEndDrag.up();
      await tester.pumpAndSettle();
      expect(player.nextCount, 2);
    },
  );
}
