import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/core/utils/logger.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/features/player/pages/full_player_page.dart';
import 'package:echoes/features/player/widgets/mini_player.dart';
import 'package:echoes/features/player/widgets/player_cover_art.dart';
import 'package:echoes/features/player/widgets/player_hero_helpers.dart';
import 'package:echoes/features/player/widgets/player_motion.dart';
import 'package:echoes/providers/lyrics_cover_provider.dart';
import 'package:echoes/providers/palette_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:echoes/widgets/echo_app_shell/echo_app_shell.dart';
import 'package:echoes/widgets/echo_app_shell/echo_shell_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassButtonGroup, GlassButton;

import 'test_player_notifier.dart';

import '../../helpers/standard_glass_host.dart';

void main() {
  final track = find.byKey(const Key('mini-player-track'));
  final preview = find.byKey(const ValueKey('player-pull-preview'));
  final dock = find.byKey(const ValueKey('echo-glass-navigation'));

  Future<void> pumpPlayer(
    WidgetTester tester, {
    ValueChanged<int>? onSelect,
    VoidCallback? onSearch,
    bool reduced = false,
    int branch = 0,
    double width = 390,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
    final song = Song(id: 'one', title: '呼吸之间经过的那段漫长时光', artist: 'Echo');
    final notifier = TestPlayerNotifier(
      PlayerState(
        currentSong: song,
        queue: [song],
        currentIndex: 0,
        duration: const Duration(minutes: 3),
        position: const Duration(seconds: 42),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => notifier),
          currentSongPaletteProvider.overrideWith((ref) async => null),
          currentLyricsProvider.overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: StandardGlassHost(child: child!),
          ),
          home: EchoAppShell(
            body: ListView.builder(
              itemExtent: 64,
              itemCount: 38,
              itemBuilder: (context, i) => ListTile(title: Text('Track $i')),
            ),
            destinations: const [
              EchoShellDestination(
                branchIndex: 0,
                label: '音乐流',
                icon: AppIcons.home,
                selectedIcon: AppIcons.homeFilled,
              ),
              EchoShellDestination(
                branchIndex: 2,
                label: '我的',
                icon: AppIcons.library,
                selectedIcon: AppIcons.libraryFilled,
              ),
            ],
            selectedBranchIndex: branch,
            onSearch: onSearch ?? () {},
            onDestinationSelected: onSelect ?? (_) {},
            miniPlayer: const MiniPlayer(),
            showMiniPlayer: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the utility capsule shares one spring across four actions', (
    tester,
  ) async {
    await pumpPlayer(tester);
    await tester.tap(track);
    await tester.pumpAndSettle();
    final group = find.byType(GlassButtonGroup);
    expect(group, findsOneWidget);
    expect(
      find.descendant(of: group, matching: find.byType(GlassButton)),
      findsOneWidget,
    );
    for (final label in ['显示歌词', '播放队列', '睡眠定时器']) {
      final target = find.bySemanticsLabel(label);
      expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(48));
    }
    await tester.tap(find.bySemanticsLabel('播放队列'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('关闭播放队列'), findsOneWidget);
  });

  testWidgets('dock keeps the live player during scroll and maps branch ids', (
    tester,
  ) async {
    int? selected;
    int searches = 0;
    await pumpPlayer(
      tester,
      onSelect: (v) => selected = v,
      onSearch: () => searches++,
    );
    expect(dock, findsOneWidget);
    final initialWidth = tester.getSize(track).width;
    double obstruction() =>
        tester.element(find.byType(ListView)).echoShellBottomObstruction;
    final before = obstruction();
    await tester.drag(find.byType(ListView), const Offset(0, -280));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 190));
    expect(obstruction(), before);
    await tester.pumpAndSettle();
    expect(tester.getSize(track).width, lessThan(initialWidth));
    expect(obstruction(), before);
    expect(
      tester.getSize(find.text('呼吸之间经过的那段漫长时光').hitTestable().first).width,
      greaterThanOrEqualTo(110),
    );
    expect(find.byType(MiniPlayer), findsOneWidget);
    final search = find.byKey(const ValueKey('echo-dock-search'));
    final mini = find.byKey(const Key('mini-player-surface'));
    expect(tester.getSize(mini).height, tester.getSize(search).height);
    expect(
      tester.getRect(mini).left - tester.getRect(dock).right,
      closeTo(8, .1),
    );
    expect(
      tester.getRect(search).left - tester.getRect(mini).right,
      closeTo(8, .1),
    );
    expect(
      tester.getRect(search).left,
      greaterThan(tester.getRect(mini).right),
    );
    await tester.tapAt(tester.getRect(dock).centerRight - const Offset(24, 0));
    await tester.pumpAndSettle();
    expect(selected, 2);
    await tester.tap(search);
    expect(searches, 1);
    await tester.pumpAndSettle();
    expect(tester.getSize(track).width, closeTo(initialWidth, .1));
    await tester.tap(find.text('我的').hitTestable().first);
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a restored tab counts only its own first scroll delta', (
    tester,
  ) async {
    void move(double pixels, double delta) {
      final context = tester.element(find.byType(ListView));
      final metrics = FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 1700,
        pixels: pixels,
        viewportDimension: 800,
        axisDirection: AxisDirection.down,
        devicePixelRatio: 1,
      );
      UserScrollNotification(
        metrics: metrics,
        context: context,
        direction: ScrollDirection.reverse,
      ).dispatch(context);
      ScrollUpdateNotification(
        metrics: metrics,
        context: context,
        scrollDelta: delta,
      ).dispatch(context);
    }

    bool folded() => tester
        .widget<EchoGlassDock>(find.byType(EchoGlassDock))
        .minimize
        .minimized;
    await pumpPlayer(tester);
    move(62, 2);
    await pumpPlayer(tester, branch: 2);
    move(202, 2);
    expect(folded(), isFalse);
    move(221, 19);
    expect(folded(), isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('narrow screens keep the player on its own row', (tester) async {
    await pumpPlayer(tester, width: 320);
    await tester.drag(find.byType(ListView), const Offset(0, -240));
    await tester.pumpAndSettle();
    final mini = find.byKey(const Key('mini-player-surface'));
    expect(
      tester.getRect(dock).top - tester.getRect(mini).bottom,
      closeTo(8, .1),
    );
    expect(tester.getSize(mini).height, tester.getSize(dock).height);
    expect(find.text('我的').hitTestable(), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching to fixed chrome preserves the active scrollable', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final scrollable = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(Scrollable),
    );
    final state = tester.state<ScrollableState>(scrollable);
    final mini = tester.state(find.byType(MiniPlayer));
    state.position.jumpTo(384);
    await pumpPlayer(tester, reduced: true);
    expect(dock, findsNothing);
    expect(tester.state<ScrollableState>(scrollable), same(state));
    expect(tester.state(find.byType(MiniPlayer)), same(mini));
    expect(state.position.pixels, 384);
  });

  testWidgets('a tap paints the stage at the mini player on the first frame', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final home = tester.getRect(find.byKey(const Key('mini-player-surface')));
    final flight = find.byKey(const ValueKey('player-background-flight'));
    await tester.tap(track);
    await tester.pump();
    // A PageRoute laid out by HeroController can exist without painting.
    expect(flight, findsOneWidget);
    expect(tester.getRect(flight), rectMoreOrLessEquals(home));
    expect(ModalRoute.of(tester.element(flight))!.offstage, isFalse);
    expect(
      find.ancestor(
        of: flight,
        matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0),
      ),
      findsNothing,
    );
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getRect(flight).top, lessThan(home.top));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(track.hitTestable(), findsOneWidget);
  });

  testWidgets('revealing the lyric hint keeps the mounted controls', (
    tester,
  ) async {
    await pumpPlayer(tester);
    Logger.clearBuffer();
    addTearDown(Logger.clearBuffer);
    final buttons = find.byKey(const Key('full_player_transport_controls'));
    await tester.tap(track);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final transport = tester.element(buttons);
    await tester.pump(const Duration(milliseconds: 95));
    expect(tester.element(buttons), same(transport));
    await tester.pumpAndSettle();
    expect(tester.element(buttons), same(transport));
    await tester.tap(find.bySemanticsLabel('收起播放器'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.element(buttons), same(transport));
    await tester.pumpAndSettle();
    expect(track.hitTestable(), findsOneWidget);
    final actions = Logger.exportLogs()
        .split('\n')
        .where((line) => line.contains('full_player'));
    expect(actions, [
      contains('open full_player'),
      contains('close full_player'),
    ]);
  });

  testWidgets('a diagonal skip never replaces the mini player with a preview', (
    tester,
  ) async {
    await pumpPlayer(tester);
    final start = tester.getRect(track);
    final drag = await tester.startGesture(start.center);
    await drag.moveBy(const Offset(0, -1));
    await tester.pump();
    expect(preview, findsNothing);
    expect(tester.getRect(track), start);
    await drag.moveBy(const Offset(-48, -4));
    await tester.pump();
    expect(preview, findsNothing);
    expect(tester.getRect(track), start);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerPage), findsNothing);
  });

  testWidgets('late disposal cannot flatten a new pull or route', (
    tester,
  ) async {
    final depth = PlayerDepthController();
    addTearDown(depth.dispose);
    final first = Object();
    final next = Object();
    depth.claim(first);
    depth.update(first, .55);
    depth.release(first);
    depth.claim(next);
    depth.update(next, .38);
    final live = depth.value;
    depth.update(first, 0);
    await tester.pump();
    expect(depth.value, live);
    expect(live, greaterThan(0));
    depth.release(next);
    await tester.pump();
    expect(depth.value, 0);
  });

  testWidgets(
    'drag preview can retreat and hands off to the player hero flight',
    (tester) async {
      await pumpPlayer(tester);
      final underlay = find
          .ancestor(
            of: find.byType(ListView),
            matching: find.byType(SnapshotWidget),
          )
          .first;
      final cache = tester.widget<SnapshotWidget>(underlay).controller;
      expect(cache.allowSnapshotting, isFalse);
      expect(find.descendant(of: underlay, matching: track), findsNothing);
      final top = tester.getTopLeft(track).dy;
      final gesture = await tester.startGesture(tester.getCenter(track));
      await gesture.moveBy(const Offset(0, -3));
      await tester.pump();
      expect(preview, findsNothing);
      expect(tester.getTopLeft(track).dy, closeTo(top - 3, .1));
      await gesture.moveBy(const Offset(0, -117));
      await tester.pump();
      expect(tester.getTopLeft(preview).dy, closeTo(top - 120, 1));
      expect(cache.allowSnapshotting, isTrue);
      expect(find.byType(FullPlayerPage), findsNothing);
      await gesture.moveBy(const Offset(0, 104));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      expect(find.byType(FullPlayerPage), findsNothing);
      expect(cache.allowSnapshotting, isFalse);
      final lift = await tester.startGesture(tester.getCenter(track));
      await lift.moveBy(const Offset(0, -240));
      await tester.pump();
      final release = tester.getRect(preview);
      await lift.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final flight = find.byKey(const ValueKey('player-background-flight'));
      expect(flight, findsOneWidget);
      expect(tester.getRect(flight).top, lessThanOrEqualTo(release.top));
      await tester.pumpAndSettle();
      expect(find.byType(FullPlayerPage), findsOneWidget);
      expect(cache.allowSnapshotting, isFalse);
      expect(
        find.byKey(const ValueKey('player-pull-preview'), skipOffstage: false),
        findsNothing,
      );
      await tester.tap(find.bySemanticsLabel('收起播放器'));
      await tester.pumpAndSettle();
      expect(cache.allowSnapshotting, isFalse);
      expect(tester.getTopLeft(track).dy, closeTo(top, 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('folded thumbnail follows the original Hero path both ways', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(bottom: 48);
    await pumpPlayer(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -280));
    await tester.pumpAndSettle();
    final home = tester.getRect(track);
    final cover = find.byType(PlayerCoverArt);
    final clip = find.descendant(
      of: cover.last,
      matching: find.byType(ClipRRect),
    );
    double radius() => tester
        .widget<ClipRRect>(clip.first)
        .borderRadius
        .resolve(TextDirection.ltr)
        .topLeft
        .x;
    final thumb = tester.getRect(cover.last);
    expect(thumb.left, greaterThan(tester.getRect(dock).right));
    expect(radius(), thumb.width / 2);

    final drag = await tester.startGesture(home.center);
    final samples = <double, Rect>{};
    for (final t in [.08, .2, .5, .75, .5]) {
      await drag.moveTo(home.center - Offset(0, home.top * t));
      await tester.pump();
      final frame = tester.getRect(cover.last);
      expect(radius(), closeTo(21 - 5 * t, .01));
      if (samples[t] case final previous?) {
        expect(frame, rectMoreOrLessEquals(previous));
      }
      samples[t] = frame;
      if (t >= .2) {
        final card = tester.getRect(preview);
        final panel = tester.getRect(
          find.byKey(const Key('full_player_control_panel')),
        );
        expect(panel.center.dx, closeTo(card.center.dx, .01));
        expect(panel.width, lessThan(card.width));
        if (panel.bottom >
            tester.view.physicalSize.height - tester.view.padding.bottom) {
          final utility = find.byKey(const Key('full_player_utility_bar'));
          expect(Visibility.of(tester.element(utility)), isFalse);
          expect(utility.hitTestable(), findsNothing);
        }
      }
    }
    await drag.up();
    await tester.pump();
    expect(tester.getRect(cover.last), rectMoreOrLessEquals(samples[.5]!));
    await tester.pumpAndSettle();
    final stage = tester.getRect(cover.last);
    expect(radius(), 16);
    final flight = playerCoverRectTween(thumb, stage);
    for (final sample in samples.entries) {
      expect(sample.value, rectMoreOrLessEquals(flight.transform(sample.key)!));
    }

    final close = await tester.startGesture(stage.center);
    await close.moveBy(Offset(0, home.top / 2));
    await tester.pump();
    expect(tester.getRect(cover.last), rectMoreOrLessEquals(samples[.5]!));
    await close.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(cover.last), thumb);
    expect(radius(), thumb.width / 2);
  });

  testWidgets(
    'half pull, route handoff and immediate back share the same geometry',
    (tester) async {
      await pumpPlayer(tester);
      final body = tester.getRect(find.byType(ListView));
      final start = tester.getRect(track);
      final drag = await tester.startGesture(start.center);
      await drag.moveBy(Offset(0, -start.top / 2));
      await tester.pump();
      expect(tester.getRect(find.byType(ListView)), body);
      final surface = find.byKey(const ValueKey('player-background-flight'));
      final transport = find.byKey(
        const ValueKey('full_player_transport_controls'),
      );
      final fade = find.byKey(
        const ValueKey('full_player_foreground_transition'),
      );
      final before = tester.getRect(surface);
      final buttons = tester.getRect(transport);
      final mountedTransport = tester.element(transport);
      final visibility = tester.widget<FadeTransition>(fade).opacity.value;
      expect(visibility, inExclusiveRange(.4, 1));
      expect(buttons.center.dy, lessThan(before.bottom));
      expect(
        find.ancestor(
          of: dock,
          matching: find.byWidgetPredicate(
            (w) => w is Opacity && w.opacity == 0,
          ),
        ),
        findsWidgets,
      );
      await drag.up();
      await tester.pump();
      expect(preview, findsNothing);
      expect(tester.getRect(surface), before);
      expect(tester.getRect(transport), buttons);
      expect(tester.element(transport), same(mountedTransport));
      expect(
        tester.widget<FadeTransition>(fade).opacity.value,
        closeTo(visibility, .001),
      );
      await tester.pump(const Duration(milliseconds: 40));
      final open = tester.getRect(surface);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(tester.getRect(surface).top, closeTo(open.top, .001));
      expect(tester.getRect(surface).bottom, closeTo(open.bottom, .001));
      await tester.pumpAndSettle();
      expect(tester.getRect(track), start);
      expect(find.byType(FullPlayerPage), findsNothing);
      expect(find.bySemanticsLabel('搜索音乐库').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('queue handle expands, returns and keeps the player open', (
    tester,
  ) async {
    await pumpPlayer(tester);
    await tester.tap(track);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('播放队列'));
    await tester.pumpAndSettle();
    final handle = find.byKey(const ValueKey('queue-height-handle'));
    final initialTop = tester.getTopLeft(handle).dy;
    final canceled = await tester.startGesture(tester.getCenter(handle));
    await canceled.moveBy(const Offset(0, -40));
    await canceled.moveBy(const Offset(0, -130));
    await tester.pump();
    await canceled.cancel();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(handle).dy, closeTo(initialTop, 1));
    await tester.drag(handle, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(handle).dy, lessThan(initialTop - 100));
    await tester.drag(handle, const Offset(0, 180));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(handle).dy, closeTo(initialTop, 1));
    await tester.tap(find.bySemanticsLabel('关闭播放队列'));
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerPage), findsOneWidget);
  });

  testWidgets(
    'atmosphere stays continuous through flight while heavy upgrades wait for settle',
    (tester) async {
      await pumpPlayer(tester);
      final atmosphere = find.byKey(const ValueKey('player-atmosphere'));
      expect(atmosphere, findsNothing);

      await tester.tap(track);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(FullPlayerPage), findsOneWidget);
      expect(atmosphere, findsOneWidget);
      final cover = find.descendant(
        of: find.byKey(const ValueKey('full_player_cover')),
        matching: find.byType(PlayerCoverArt),
      );
      expect(tester.widget<PlayerCoverArt>(cover).fullResolution, isFalse);

      await tester.pumpAndSettle();
      expect(atmosphere, findsOneWidget);
      expect(tester.widget<PlayerCoverArt>(cover).fullResolution, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reduced motion keeps fixed chrome and drag shortcut', (
    tester,
  ) async {
    await pumpPlayer(tester, reduced: true);
    expect(dock, findsNothing);
    final drag = await tester.startGesture(tester.getCenter(track));
    await drag.moveBy(const Offset(0, -140));
    await tester.pump();
    expect(preview, findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerPage), findsOneWidget);
  });
}
