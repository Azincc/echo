import 'dart:ui' show SemanticsAction, Tristate;

import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/audio_quality.dart';
import 'package:echoes/data/models/lyrics.dart';
import 'package:echoes/data/models/lyrics_line.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/models/structured_lyrics.dart';
import 'package:echoes/data/repositories/library_repository.dart';
import 'package:echoes/features/player/pages/full_player_page.dart';
import 'package:echoes/features/player/widgets/mini_player.dart';
import 'package:echoes/features/player/widgets/player_hero_helpers.dart';
import 'package:echoes/features/player/widgets/player_scrubber.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/lyrics_cover_provider.dart';
import 'package:echoes/providers/palette_provider.dart';
import 'package:echoes/providers/player_provider.dart';
import 'package:echoes/widgets/cover_art_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' hide PlayerState;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show AdaptiveGlass, GlassButton, GlassButtonGroup;
import 'package:marquee/marquee.dart';

import '../../helpers/standard_glass_host.dart';
import 'test_player_notifier.dart';

class _EmptyLibraryRepository extends Fake implements LibraryRepository {
  @override
  Stream<List<MusicLibrary>> watchLibraries() => Stream.value(const []);
}

class _QueueTransport extends TestPlayerNotifier {
  _QueueTransport(super.initialState);

  @override
  Future<void> next() =>
      skipToQueueItem((state.currentIndex + 1) % state.queue.length);

  @override
  Future<void> previous() =>
      skipToQueueItem((state.currentIndex - 1) % state.queue.length);
}

class _TimerTransport extends TestPlayerNotifier {
  _TimerTransport(super.initialState);

  Duration? requested;
  bool extended = false;

  @override
  void setSleepTimer(Duration duration) {
    requested = duration;
    emit(
      state.copyWith(
        sleepTimer: SleepTimerState(deadlineAt: DateTime.now().add(duration)),
      ),
    );
  }

  @override
  void extendSleepTimer() => extended = true;

  @override
  void setSleepTimerEndOfTrack() =>
      emit(state.copyWith(sleepTimer: const SleepTimerState(endOfTrack: true)));

  @override
  void cancelSleepTimer() =>
      emit(state.copyWith(sleepTimer: const SleepTimerState()));
}

void main() {
  final song = Song(
    id: 'current',
    title:
        'A deliberately long player title that must remain usable at large text sizes',
    artist: 'A long artist name',
    album: 'A long album name',
    bitRate: 320,
    bitDepth: 24,
    samplingRate: 96000,
  );

  PlayerState initialState() => PlayerState(
    currentSong: song,
    queue: <Song>[
      song,
      Song(id: 'next', title: 'Next song'),
    ],
    currentIndex: 0,
    isPlaying: true,
    position: const Duration(seconds: 30),
    duration: const Duration(minutes: 4),
    bufferedPosition: const Duration(minutes: 2),
    loopMode: LoopMode.all,
    currentQuality: AudioQualityLevel.original,
    playbackSource: PlaybackSource.downloaded,
    currentBitRateKbps: 320,
  );

  Widget providerApp({
    required TestPlayerNotifier notifier,
    required Widget home,
    double textScale = 1,
    bool dark = true,
    bool? disableAnimations = true,
    EchoMediaVisuals? visuals,
  }) {
    final brightness = dark ? Brightness.dark : Brightness.light;
    final resolvedVisuals =
        visuals ?? EchoMediaVisuals.fallback(brightness: brightness);
    return ProviderScope(
      overrides: [
        libraryRepositoryProvider.overrideWithValue(_EmptyLibraryRepository()),
        playerProvider.overrideWith((ref) => notifier),
        currentSongPaletteProvider.overrideWith((ref) async => null),
        themedPlayerVisualsProvider(
          brightness,
        ).overrideWithValue(resolvedVisuals),
        currentLyricsProvider.overrideWith((ref) async => null),
      ],
      child: MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: disableAnimations ?? media.disableAnimations,
            ),
            child: child!,
          );
        },
        home: home,
      ),
    );
  }

  void expectControlHierarchy(WidgetTester tester) {
    final transport = find.byKey(
      const ValueKey<String>('full_player_transport_controls'),
    );
    final utility = find.byKey(
      const ValueKey<String>('full_player_utility_bar'),
    );
    final quality = find.byKey(
      const ValueKey<String>('full_player_quality_metadata'),
    );
    expect(transport, findsOneWidget);
    expect(utility, findsOneWidget);
    expect(quality, findsOneWidget);
    expect(
      find.descendant(of: transport, matching: find.byType(EchoPressable)),
      findsNWidgets(3),
    );
    expect(
      find.descendant(of: utility, matching: find.byType(EchoPressable)),
      findsNWidgets(4),
    );

    for (final label in <String>['上一首', '暂停', '下一首']) {
      final target = find.descendant(
        of: transport,
        matching: find.bySemanticsLabel(label),
      );
      expect(target, findsOneWidget);
      final rect = tester.getRect(target);
      expect(rect.width, greaterThanOrEqualTo(47.99));
      expect(rect.height, greaterThanOrEqualTo(47.99));
    }
    for (final label in <String>['列表循环，点击切换到单曲循环', '显示歌词', '播放队列', '睡眠定时器']) {
      final target = find.descendant(
        of: utility,
        matching: find.bySemanticsLabel(label),
      );
      expect(target, findsOneWidget);
      final rect = tester.getRect(target);
      expect(rect.width, greaterThanOrEqualTo(47.99));
      expect(rect.height, greaterThanOrEqualTo(47.99));
    }
    expect(
      find.descendant(of: transport, matching: find.bySemanticsLabel('红心')),
      findsNothing,
    );
    expect(
      find.descendant(of: utility, matching: find.bySemanticsLabel('暂停')),
      findsNothing,
    );
    expect(find.descendant(of: utility, matching: quality), findsNothing);
    expect(
      find.descendant(of: utility, matching: find.bySemanticsLabel('红心')),
      findsNothing,
    );
    for (final label in ['红心', '添加到歌单']) {
      final rect = tester.getRect(find.bySemanticsLabel(label));
      expect(rect.shortestSide, greaterThanOrEqualTo(48));
      expect(rect.bottom, lessThanOrEqualTo(tester.getRect(transport).top));
    }
    final heart = tester.getRect(find.bySemanticsLabel('红心'));
    final add = tester.getRect(find.bySemanticsLabel('添加到歌单'));
    expect(add.left - heart.right, closeTo(4, .01));
  }

  Future<void> pumpGlassPlayer(WidgetTester tester, PlayerState state) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      providerApp(
        notifier: TestPlayerNotifier(state),
        disableAnimations: false,
        home: const StandardGlassHost(child: FullPlayerPage()),
      ),
    );
    await tester.pump();
  }

  testWidgets('glass utility buttons each name one tappable keyboard target', (
    tester,
  ) async {
    final track = Song(id: 'one', title: 'Lilypad');
    await pumpGlassPlayer(
      tester,
      PlayerState(currentSong: track, queue: [track]),
    );
    const labels = ['列表循环，点击切换到单曲循环', '显示歌词', '播放队列', '睡眠定时器'];
    final group = tester.widget<GlassButtonGroup>(
      find.byType(GlassButtonGroup),
    );
    expect(group.settings?.blur, 0);
    expect(group.items!.map((item) => item.label), labels);
    for (final label in labels) {
      final node = find.semantics.byLabel(label).evaluate().single;
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue, reason: label);
      expect(data.hasAction(SemanticsAction.tap), isTrue, reason: label);
      expect(data.hasAction(SemanticsAction.focus), isTrue, reason: label);
    }
    expect(
      find.semantics.byPredicate(
        (node) =>
            node.label.isEmpty &&
            node.getSemanticsData().flagsCollection.isButton,
      ),
      findsNothing,
    );
    tester.semantics.tap(find.semantics.byLabel(labels.first));
    await tester.pump();
    final repeatOne = find.semantics.byLabel('单曲循环，点击切换到随机播放');
    tester.semantics.performAction(repeatOne, SemanticsAction.focus);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.semantics.byLabel('随机播放，点击切换到列表循环'), findsOne);
  });

  testWidgets(
    'disabled skip lenses stay grouped and only play has a local tint',
    (tester) async {
      // During restoration a track can be known before its queue is available.
      await pumpGlassPlayer(
        tester,
        PlayerState(
          currentSong: Song(id: 'one', title: 'Lilypad'),
        ),
      );
      final controls = find.byType(PlaybackControls);
      final lenses = find.descendant(
        of: controls,
        matching: find.byType(AdaptiveGlass),
      );
      expect(lenses, findsNWidgets(3));
      expect(
        find.descendant(of: controls, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      for (final lens in tester.widgetList<AdaptiveGlass>(lenses)) {
        expect(lens.useOwnLayer, isFalse);
        expect(lens.settings.blur, 0);
      }
      for (final label in ['上一首', '下一首']) {
        final data = find.semantics
            .byLabel(label)
            .evaluate()
            .single
            .getSemanticsData();
        expect(data.flagsCollection.isEnabled, Tristate.isFalse);
        expect(data.hasAction(SemanticsAction.tap), isFalse);
        expect(data.hasAction(SemanticsAction.focus), isFalse);
      }
      final button = find.descendant(
        of: controls,
        matching: find.byType(GlassButton),
      );
      expect(button, findsOneWidget);
      final tint = find.descendant(
        of: controls,
        matching: find.byWidgetPredicate((w) {
          if (w is! DecoratedBox || w.decoration is! BoxDecoration) {
            return false;
          }
          final d = w.decoration as BoxDecoration;
          return d.shape == BoxShape.circle && (d.color?.a ?? 0) > 0;
        }),
      );
      expect(tint, findsOneWidget);
      expect(find.ancestor(of: tint, matching: button), findsOneWidget);
      expect(tester.getSize(tint), tester.getSize(button));
    },
  );

  testWidgets('the empty player still has a glass close action', (
    tester,
  ) async {
    await pumpGlassPlayer(tester, PlayerState());
    final close = find.bySemanticsLabel('关闭播放器');
    expect(
      find.descendant(of: close, matching: find.byType(GlassButton)),
      findsOneWidget,
    );
    expect(
      tester
          .getSemantics(close)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
  });

  testWidgets('full player keeps Hero contract and works at 200% text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final notifier = TestPlayerNotifier(initialState());
    await tester.pumpWidget(
      providerApp(
        notifier: notifier,
        textScale: 2,
        home: const FullPlayerPage(),
      ),
    );
    await tester.pump();
    await tester.pump();

    final tags = tester
        .widgetList<Hero>(find.byType(Hero))
        .map((hero) => hero.tag)
        .toSet();
    expect(
      tags,
      containsAll(<Object>[
        playerBackgroundHeroTag,
        playerCoverHeroTag,
        playerTitleHeroTag,
        playerSubtitleHeroTag,
      ]),
    );
    expect(find.bySemanticsLabel('收起播放器'), findsOneWidget);
    expect(find.bySemanticsLabel('暂停'), findsOneWidget);
    expect(find.bySemanticsLabel('显示歌词'), findsOneWidget);
    expect(find.bySemanticsLabel('播放队列'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('full_player_portrait_layout')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('full_player_wide_layout')),
      findsNothing,
    );
    expect(
      tester.getSize(find.bySemanticsLabel('收起播放器')).height,
      greaterThanOrEqualTo(48),
    );
    expectControlHierarchy(tester);
    expect(find.byType(Marquee), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an open queue follows the player into dark mode', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final track = Song(id: 'solo', title: 'Lilypad');
    final notifier = TestPlayerNotifier(
      PlayerState(currentSong: track, queue: [track], currentIndex: 0),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(
            _EmptyLibraryRepository(),
          ),
          playerProvider.overrideWith((ref) => notifier),
          currentLyricsProvider.overrideWith((ref) async => null),
          for (final brightness in Brightness.values)
            themedPlayerVisualsProvider(brightness).overrideWithValue(
              EchoMediaVisuals.fallback(brightness: brightness),
            ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeAnimationDuration: Duration.zero,
          home: const FullPlayerPage(),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('播放队列'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final close = find.bySemanticsLabel('关闭播放队列');
    final panel = tester.element(close);
    expect(Theme.of(panel).brightness, Brightness.light);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.element(close), same(panel));
    expect(Theme.of(panel).brightness, Brightness.dark);
    expect(
      panel.echoColors.surface,
      EchoMediaVisuals.fallback(brightness: Brightness.dark).panelSurface,
    );
  });

  testWidgets('play glyph is optically centered inside the primary control', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final notifier = TestPlayerNotifier(
      initialState().copyWith(isPlaying: false),
    );
    await tester.pumpWidget(
      providerApp(notifier: notifier, home: const FullPlayerPage()),
    );
    await tester.pump();

    Offset glyphOffset(IconData icon, String label) {
      final button = find.bySemanticsLabel(label);
      final ink = find.descendant(
        of: find.descendant(of: button, matching: find.byIcon(icon)),
        matching: find.byType(RichText),
      );
      return tester.getCenter(ink) - tester.getCenter(button);
    }

    final play = glyphOffset(AppIcons.play, '播放');
    expect(play.dx, closeTo(44 * .09, .01));
    expect(play.dy, closeTo(0, .01));
    final target = tester.getRect(find.bySemanticsLabel('播放'));
    await tester.tap(find.bySemanticsLabel('播放'));
    await tester.pump();

    expect(tester.getRect(find.bySemanticsLabel('暂停')), target);
    expect(glyphOffset(AppIcons.pause, '暂停').distance, closeTo(0, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'landscape player uses two columns and keeps controls reachable at 130%',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 360);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final notifier = TestPlayerNotifier(initialState());
      await tester.pumpWidget(
        providerApp(
          notifier: notifier,
          textScale: 1.3,
          disableAnimations: false,
          home: const FullPlayerPage(),
        ),
      );
      await tester.pumpAndSettle();

      final wideLayout = find.byKey(
        const ValueKey<String>('full_player_wide_layout'),
      );
      final artworkPane = find.byKey(
        const ValueKey<String>('full_player_artwork_pane'),
      );
      final detailsPane = find.byKey(
        const ValueKey<String>('full_player_details_pane'),
      );
      expect(wideLayout, findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('full_player_portrait_layout')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('full_player_cover')),
        findsOneWidget,
      );
      expect(find.byType(EchoPlayerScrubber), findsOneWidget);
      final heroTags = tester
          .widgetList<Hero>(find.byType(Hero))
          .map((hero) => hero.tag)
          .toSet();
      expect(
        heroTags,
        containsAll(<Object>[
          playerBackgroundHeroTag,
          playerCoverHeroTag,
          playerTitleHeroTag,
          playerSubtitleHeroTag,
        ]),
      );

      final artworkRect = tester.getRect(artworkPane);
      final detailsRect = tester.getRect(detailsPane);
      expect(artworkRect.right, lessThan(detailsRect.left));
      expect(artworkRect.height, closeTo(detailsRect.height, 0.1));
      expectControlHierarchy(tester);
      expect(find.byType(Marquee), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byType(Marquee), findsOneWidget);
      expect(find.bySemanticsLabel(song.title), findsOneWidget);

      for (final label in <String>['暂停', '显示歌词', '播放队列']) {
        final target = find.bySemanticsLabel(label);
        expect(target, findsOneWidget);
        final targetRect = tester.getRect(target);
        expect(targetRect.width, greaterThanOrEqualTo(48));
        expect(targetRect.height, greaterThanOrEqualTo(48));
        expect(targetRect.top, greaterThanOrEqualTo(detailsRect.top));
        expect(targetRect.bottom, lessThanOrEqualTo(detailsRect.bottom));
      }
      expect(tester.takeException(), isNull);

      await tester.tap(find.bySemanticsLabel('显示歌词'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();

      expect(find.text('暂无歌词'), findsOneWidget);
      expect(find.bySemanticsLabel('显示封面'), findsOneWidget);
      expect(
        tester.getRect(find.text('暂无歌词')).center.dx,
        lessThan(detailsRect.left),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('expanded portrait width also uses the player split layout', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1200);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final notifier = TestPlayerNotifier(initialState());
    await tester.pumpWidget(
      providerApp(
        notifier: notifier,
        textScale: 1.3,
        home: const FullPlayerPage(),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('full_player_wide_layout')),
      findsOneWidget,
    );
    expect(
      tester
          .getRect(
            find.byKey(const ValueKey<String>('full_player_artwork_pane')),
          )
          .right,
      lessThan(
        tester
            .getRect(
              find.byKey(const ValueKey<String>('full_player_details_pane')),
            )
            .left,
      ),
    );
    expectControlHierarchy(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced-motion close collapses lyrics before popping', (
    tester,
  ) async {
    final notifier = TestPlayerNotifier(initialState());
    await tester.pumpWidget(
      providerApp(
        notifier: notifier,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(builder: (_) => const FullPlayerPage()),
              ),
              child: const Text('打开播放器'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开播放器'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('显示歌词'));
    await tester.pumpAndSettle();
    expect(find.text('暂无歌词'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('收起播放器'));
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byType(FullPlayerPage), findsNothing);
    expect(find.text('打开播放器'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'enabling reduced motion during lyrics collapse still closes the player',
    (tester) async {
      final dispatcher = tester.binding.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      await tester.pumpWidget(
        providerApp(
          notifier: TestPlayerNotifier(initialState()),
          disableAnimations: null,
          home: const Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('显示歌词'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('收起播放器'));
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pumpAndSettle();

      expect(find.byType(FullPlayerPage), findsNothing);
    },
  );

  testWidgets(
    'a sheet opened during lyrics collapse leaves the close button usable',
    (tester) async {
      final notifier = TestPlayerNotifier(initialState());
      await tester.pumpWidget(
        providerApp(
          notifier: notifier,
          disableAnimations: false,
          home: const Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('显示歌词'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('收起播放器'));
      final context = tester.element(find.byType(FullPlayerPage));
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        builder: (_) => const SizedBox(height: 80, child: Text('弹层')),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('弹层'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('收起播放器'));
      await tester.pumpAndSettle();
      expect(find.byType(FullPlayerPage), findsNothing);
    },
  );

  testWidgets(
    'controls accept taps during the last stretch of push and rebound',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      final notifier = TestPlayerNotifier(initialState());
      await tester.pumpWidget(
        providerApp(
          notifier: notifier,
          disableAnimations: false,
          home: const Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 210));
      final cover = find.byKey(const ValueKey('full_player_cover'));
      final route = ModalRoute.of(tester.element(cover))!;
      expect(route.animation!.value, inExclusiveRange(.92, 1));
      await tester.tap(find.bySemanticsLabel('暂停').hitTestable());
      expect(notifier.toggleCount, 1);
      await tester.pumpAndSettle();

      final drag = await tester.startGesture(tester.getCenter(cover));
      await drag.moveBy(const Offset(0, 200));
      await tester.pump();
      await drag.cancel();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 145));
      expect(route.animation!.value, inExclusiveRange(.92, 1));
      expect(route.navigator!.userGestureInProgress, isFalse);
      await tester.tap(find.bySemanticsLabel('播放').hitTestable());
      expect(notifier.toggleCount, 2);
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'route foreground fades progress and controls together on close',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final notifier = TestPlayerNotifier(initialState());
      await tester.pumpWidget(
        providerApp(
          notifier: notifier,
          disableAnimations: false,
          home: const Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      final route = ModalRoute.of(tester.element(find.byType(FullPlayerPage)))!;
      expect(route.animation!.value, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(find.byType(FullPlayerPage), findsOneWidget);

      final foreground = find.byKey(
        const ValueKey<String>('full_player_foreground_transition'),
      );
      expect(foreground, findsOneWidget);
      expect(
        find.descendant(of: foreground, matching: find.byType(ProgressBar)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: foreground,
          matching: find.byKey(
            const ValueKey<String>('full_player_transport_controls'),
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(find.bySemanticsLabel('收起播放器'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 24));

      final fade = tester.widget<FadeTransition>(foreground);
      expect(fade.opacity.value, greaterThan(0));
      expect(fade.opacity.value, lessThan(1));
      expect(find.byType(ProgressBar), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 66));
      final later = tester.widget<FadeTransition>(foreground).opacity.value;
      expect(later, inExclusiveRange(0, fade.opacity.value));

      await tester.pumpAndSettle();
      expect(find.byType(FullPlayerPage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'dragging the cover rewinds, cancels and commits the Hero flight',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final notifier = TestPlayerNotifier(initialState());
      await tester.pumpWidget(
        providerApp(
          notifier: notifier,
          disableAnimations: false,
          home: const Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
          ),
        ),
      );
      final artwork = find.byWidgetPredicate(
        (w) => w is CoverArtImage && w.heroTag == playerCoverHeroTag,
      );
      double radius() => tester
          .element(artwork.last)
          .findAncestorWidgetOfExactType<ClipRRect>()!
          .borderRadius
          .resolve(TextDirection.ltr)
          .topLeft
          .x;
      expect(radius(), 24);
      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pump();
      await tester.pump(
        EchoMotion.standard.scene - const Duration(milliseconds: 16),
      );
      expect(radius(), closeTo(16, .1));
      await tester.pumpAndSettle();
      expect(radius(), 16);
      final cover = find.byKey(const ValueKey('full_player_cover'));
      final route = ModalRoute.of(tester.element(cover))!;
      final subtitle = find.text('${song.artist} · ${song.album}');
      final paragraphSize = tester.getSize(subtitle);
      expect(tester.widget<Text>(subtitle).overflow, TextOverflow.ellipsis);
      expect(
        tester.getRect(find.bySemanticsLabel('红心')).left -
            tester.getRect(subtitle).right,
        greaterThanOrEqualTo(7.99),
      );
      final gesture = await tester.startGesture(tester.getCenter(cover));
      await gesture.moveBy(const Offset(0, 60));
      await tester.pump();
      expect(route.animation!.value, inExclusiveRange(.8, 1));
      final backdrop = find.byKey(const ValueKey('player-background-flight'));
      final foreground = find.byKey(
        const ValueKey('full_player_foreground_transition'),
      );
      double opacity() =>
          tester.widget<FadeTransition>(foreground).opacity.value;
      expect(tester.getTopLeft(backdrop).dy, closeTo(60, 1));
      expect(opacity(), inExclusiveRange(0, 1));
      expect(find.text('正在播放'), findsOneWidget);

      await gesture.moveBy(const Offset(0, 160));
      await tester.pump();
      expect(radius(), inExclusiveRange(16, 24));
      expect(tester.getTopLeft(backdrop).dy, greaterThan(0));
      expect(opacity(), inExclusiveRange(0, 1));
      // The original line stays readable during a partial retreat.
      expect(tester.getSize(subtitle).height, paragraphSize.height);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(radius(), 16);
      expect(opacity(), 1);
      expect(route.animation!.value, 1);
      expect(route.navigator!.userGestureInProgress, isFalse);
      expect(find.bySemanticsLabel('收起播放器'), findsOneWidget);
      await tester.drag(cover, const Offset(0, 210));
      await tester.pumpAndSettle();
      expect(radius(), 24);
      expect(find.byType(FullPlayerPage), findsNothing);
      expect(find.byKey(const Key('mini-player-track')), findsOneWidget);
      expect(notifier.nextCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Hero lands on the current mini title after a track change', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final notifier = TestPlayerNotifier(initialState());
    await tester.pumpWidget(
      providerApp(
        notifier: notifier,
        disableAnimations: false,
        home: const Scaffold(
          body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
        ),
      ),
    );
    final track = find.byKey(const Key('mini-player-track'));
    final title = find.descendant(
      of: track,
      matching: find.byWidgetPredicate(
        (w) => w is Hero && w.tag == playerTitleHeroTag,
      ),
    );
    final oldWidth = tester.getSize(title).width;
    await tester.tap(track);
    await tester.pumpAndSettle();
    await notifier.skipToQueueItem(1);
    await tester.pumpAndSettle();

    final cover = find.byKey(const ValueKey('full_player_cover'));
    final drag = await tester.startGesture(tester.getCenter(cover));
    await drag.moveBy(const Offset(0, 400));
    await tester.pump();
    final landing = tester.getRect(title);
    expect(landing.width, lessThan(oldWidth));
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerPage), findsNothing);
    expect(tester.getRect(title), landing);
  });

  testWidgets(
    'pressing back or removing FullPlayerRoute mid-drag keeps root touch responsive',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final notifier = TestPlayerNotifier(initialState());
      await tester.pumpWidget(
        providerApp(
          notifier: notifier,
          disableAnimations: false,
          home: const Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pumpAndSettle();

      final cover = find.byKey(const ValueKey('full_player_cover'));
      final route = ModalRoute.of(tester.element(cover))!;
      final navigator = route.navigator!;

      final drag = await tester.startGesture(tester.getCenter(cover));
      await drag.moveBy(const Offset(0, 120));
      await tester.pump();
      expect(route.animation!.value, lessThan(1));
      expect(navigator.userGestureInProgress, isTrue);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await drag.up();
      await tester.pumpAndSettle();

      expect(find.byType(FullPlayerPage), findsNothing);
      expect(navigator.userGestureInProgress, isFalse);

      // Reopen via MiniPlayer to verify root touches still work, then removeRoute mid-settle.
      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pumpAndSettle();
      expect(find.byType(FullPlayerPage), findsOneWidget);

      final cover2 = find.byKey(const ValueKey('full_player_cover'));
      final route2 = ModalRoute.of(tester.element(cover2))!;
      final drag2 = await tester.startGesture(tester.getCenter(cover2));
      await drag2.moveBy(const Offset(0, 450));
      await tester.pump();
      await drag2.cancel();
      await tester.pump(const Duration(milliseconds: 5));
      expect(navigator.userGestureInProgress, isTrue);

      navigator.removeRoute(route2);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(FullPlayerPage), findsNothing);
      expect(navigator.userGestureInProgress, isFalse);

      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pumpAndSettle();
      expect(find.byType(FullPlayerPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'resizing FullPlayerPage mid-drag recovers drag state and keeps controls interactive',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final notifier = TestPlayerNotifier(initialState());
      await tester.pumpWidget(
        providerApp(
          notifier: notifier,
          disableAnimations: false,
          home: const Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pumpAndSettle();

      final cover = find.byKey(const ValueKey('full_player_cover'));
      final route = ModalRoute.of(tester.element(cover))!;
      final navigator = route.navigator!;

      final drag = await tester.startGesture(tester.getCenter(cover));
      await drag.moveBy(const Offset(0, 120));
      await tester.pump();
      expect(navigator.userGestureInProgress, isTrue);

      // Rotating to landscape unmounts the portrait cover dismiss surface mid-drag.
      tester.view.physicalSize = const Size(800, 360);
      await tester.pumpAndSettle();
      await drag.up();
      await tester.pumpAndSettle();

      expect(route.animation!.value, 1.0);
      expect(navigator.userGestureInProgress, isFalse);

      await tester.tap(find.bySemanticsLabel('收起播放器'));
      await tester.pumpAndSettle();
      expect(find.byType(FullPlayerPage), findsNothing);
      expect(find.byKey(const Key('mini-player-track')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cover swipe previews the neighbor and button skips animate identity',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final first = Song(id: 'a', title: 'First track');
      final next = Song(id: 'b', title: 'Second track');
      final notifier = _QueueTransport(
        PlayerState(currentSong: first, queue: [first, next]),
      );
      await tester.pumpWidget(
        providerApp(
          notifier: notifier,
          home: const FullPlayerPage(),
          disableAnimations: false,
        ),
      );
      final cover = find.byKey(const ValueKey('full_player_cover'));
      final slot = find.byKey(const ValueKey('current_cover_slot'));
      final gesture = await tester.startGesture(tester.getCenter(cover));
      await gesture.moveBy(const Offset(-100, 0));
      await tester.pump();
      expect(
        tester.widget<FractionalTranslation>(slot).translation.dx,
        lessThan(0),
      );
      expect(notifier.state.currentSong, first);
      await gesture.up();
      await tester.pump();
      expect(notifier.state.currentSong, next);
      await tester.pumpAndSettle();
      expect(tester.widget<FractionalTranslation>(slot).translation.dx, 0);
      await tester.tap(find.bySemanticsLabel('上一首'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 70));
      expect(notifier.state.currentSong, first);
      expect(
        tester.widget<FractionalTranslation>(slot).translation.dx,
        lessThan(0),
      );
      expect(find.text('First track'), findsWidgets);
      expect(find.text('Second track'), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.text('Second track'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('playback mode cycles in the established three-state order', (
    tester,
  ) async {
    final notifier = TestPlayerNotifier(initialState());
    await tester.pumpWidget(
      providerApp(notifier: notifier, home: const FullPlayerPage()),
    );
    await tester.pump();

    await tester.tap(find.bySemanticsLabel('列表循环，点击切换到单曲循环'));
    await tester.pump();
    expect(find.bySemanticsLabel('单曲循环，点击切换到随机播放'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('单曲循环，点击切换到随机播放'));
    await tester.pump();
    expect(find.bySemanticsLabel('随机播放，点击切换到列表循环'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('随机播放，点击切换到列表循环'));
    await tester.pump();
    expect(find.bySemanticsLabel('列表循环，点击切换到单曲循环'), findsOneWidget);

    final unstarred = find.bySemanticsLabel('红心');
    expect(
      tester
          .getSemantics(unstarred)
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isFalse,
    );
    await tester.tap(unstarred);
    await tester.pump();
    final starred = find.bySemanticsLabel('取消红心');
    expect(starred, findsOneWidget);
    expect(
      tester
          .getSemantics(starred)
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
  });

  testWidgets(
    'quality uses actual metadata and hides unknown and transcoded source details',
    (tester) async {
      final noInfo = Song(id: 'empty', title: 'No metadata');
      final master = Song(
        id: 'master',
        title: 'Studio',
        suffix: 'flac',
        bitDepth: 24,
        samplingRate: 96000,
        bitRate: 2710,
      );
      final notifier = TestPlayerNotifier(PlayerState(currentSong: noInfo));
      await tester.pumpWidget(
        providerApp(notifier: notifier, home: const FullPlayerPage()),
      );
      expect(
        find.byKey(const ValueKey('full_player_quality_metadata')),
        findsNothing,
      );
      expect(find.textContaining('未知'), findsNothing);
      notifier.emit(
        PlayerState(
          currentSong: master,
          currentQuality: AudioQualityLevel.original,
        ),
      );
      await tester.pumpAndSettle();
      final spec = find.text('FLAC · 24bit / 96kHz');
      expect(spec, findsOneWidget);
      expect(
        tester.getCenter(spec).dx,
        closeTo(tester.getCenter(find.byType(EchoPlayerScrubber)).dx, .1),
      );
      notifier.emit(
        PlayerState(
          currentSong: master,
          currentQuality: AudioQualityLevel.high,
          currentBitRateKbps: 320,
        ),
      );
      await tester.pumpAndSettle();
      expect(spec, findsNothing);
      expect(find.text('320 kbps'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('progress remains seekable with buffered state', (tester) async {
    final notifier = TestPlayerNotifier(initialState());
    await tester.pumpWidget(
      providerApp(notifier: notifier, home: const FullPlayerPage()),
    );
    await tester.pump();

    final progressSlider = find.byType(EchoPlayerScrubber);
    expect(progressSlider, findsOneWidget);
    final progressSemantics = find.bySemanticsLabel('播放进度');
    expect(progressSemantics, findsOneWidget);
    final semanticsData = tester
        .getSemantics(progressSemantics)
        .getSemanticsData();
    expect(semanticsData.hasAction(SemanticsAction.increase), isTrue);
    expect(semanticsData.increasedValue, '0:40 / 4:00');
    await tester.drag(progressSlider, const Offset(120, 0));
    await tester.pump();

    expect(notifier.seekTargets, isNotEmpty);
    expect(notifier.seekTargets.last, greaterThan(const Duration(seconds: 30)));
  });

  testWidgets('changing songs cancels an in-flight seek', (tester) async {
    final notifier = TestPlayerNotifier(initialState());
    await tester.pumpWidget(
      providerApp(notifier: notifier, home: const FullPlayerPage()),
    );
    await tester.pump();

    final scrubber = find.byType(EchoPlayerScrubber);
    final gesture = await tester.startGesture(tester.getCenter(scrubber));
    await tester.pumpAndSettle();
    await gesture.moveBy(const Offset(80, 0));
    await tester.pump();
    expect(notifier.seekTargets, isEmpty);

    final nextSong = notifier.state.queue[1];
    notifier.emit(
      initialState().copyWith(
        currentSong: nextSong,
        currentIndex: 1,
        position: const Duration(seconds: 5),
        duration: const Duration(minutes: 3),
        bufferedPosition: const Duration(seconds: 30),
      ),
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(notifier.seekTargets, isEmpty);
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('播放进度'))
          .getSemanticsData()
          .value,
      '0:05 / 3:00',
    );
  });

  testWidgets('bright artwork installs dark player ink and system chrome', (
    tester,
  ) async {
    final visuals = EchoMediaVisuals.fallback(
      brightness: Brightness.light,
      seed: const Color(0xFFFFE36B),
    );
    expect(visuals.foreground.computeLuminance(), lessThan(0.1));

    await tester.pumpWidget(
      providerApp(
        notifier: TestPlayerNotifier(initialState()),
        home: const FullPlayerPage(),
        dark: false,
        visuals: visuals,
      ),
    );
    await tester.pump();

    final titleContext = tester.element(find.text('正在播放'));
    expect(titleContext.echoColors.ink, visuals.foreground);
    expect(titleContext.echoColors.muted, visuals.mutedForeground);
    expect(titleContext.echoColors.canvas, visuals.stageBase);

    final backdrop = tester.widget<EchoPlayerBackdrop>(
      find.byType(EchoPlayerBackdrop),
    );
    expect(backdrop.mode, EchoPlayerBackdropMode.stage);
    expect(backdrop.visuals, visuals);

    final scrubber = tester.widget<EchoPlayerScrubber>(
      find.byType(EchoPlayerScrubber),
    );
    expect(scrubber.activeColor, visuals.controlAccent);
    expect(scrubber.thumbColor, visuals.foreground);

    final overlay = tester
        .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        )
        .firstWhere(
          (region) =>
              region.value.systemNavigationBarColor == visuals.stageBottom,
        )
        .value;
    expect(overlay.statusBarIconBrightness, Brightness.dark);
    expect(overlay.systemNavigationBarIconBrightness, Brightness.dark);
  });

  testWidgets('bright artwork stays subdued with light controls at night', (
    tester,
  ) async {
    final raw = EchoMediaVisuals.fallback(
      brightness: Brightness.dark,
      seed: const Color(0xFFFFE36B),
    );
    await tester.pumpWidget(
      providerApp(
        notifier: TestPlayerNotifier(initialState()),
        home: const FullPlayerPage(),
        visuals: raw,
      ),
    );
    await tester.pump();
    final visuals = tester
        .widget<EchoPlayerBackdrop>(find.byType(EchoPlayerBackdrop))
        .visuals;
    expect(visuals.stageBase.computeLuminance(), lessThan(.1));
    expect(visuals.foreground.computeLuminance(), greaterThan(.85));
    expect(
      tester.element(find.text('正在播放')).echoColors.ink,
      visuals.foreground,
    );
    final overlay = tester
        .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        )
        .firstWhere(
          (region) =>
              region.value.systemNavigationBarColor == visuals.stageBottom,
        )
        .value;
    expect(overlay.statusBarIconBrightness, Brightness.light);
    expect(overlay.systemNavigationBarIconBrightness, Brightness.light);
  });

  testWidgets('full-player song actions use the album-derived panel palette', (
    tester,
  ) async {
    final visuals = EchoMediaVisuals.fallback(
      brightness: Brightness.dark,
      seed: const Color(0xFFBFD7EA),
    );

    await tester.pumpWidget(
      providerApp(
        notifier: TestPlayerNotifier(initialState()),
        home: const FullPlayerPage(),
        visuals: visuals,
      ),
    );
    await tester.pump();

    await tester.tap(find.bySemanticsLabel('${song.title} 操作'));
    await tester.pumpAndSettle();

    final sheet = find.byType(EchoBottomSheet);
    expect(sheet, findsOneWidget);
    final sheetTitle = find.descendant(of: sheet, matching: find.text('歌曲操作'));
    final sheetContext = tester.element(sheetTitle);
    expect(sheetContext.echoColors.surface, visuals.panelSurface);
    expect(sheetContext.echoColors.accent, visuals.controlAccent);
    expect(sheetContext.echoColors.ink, visuals.foreground);
    expect(sheetContext.echoColors.muted, visuals.mutedForeground);

    final heart = tester.widget<Icon>(
      find.descendant(of: sheet, matching: find.byIcon(AppIcons.heartOutline)),
    );
    expect(heart.color, visuals.controlAccent);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sleep timer can be set and managed from the full player', (
    tester,
  ) async {
    final notifier = _TimerTransport(initialState());
    final visuals = EchoMediaVisuals.fallback(
      brightness: Brightness.dark,
      seed: const Color(0xFFBFD7EA),
    );
    await tester.pumpWidget(
      providerApp(
        notifier: notifier,
        home: const FullPlayerPage(),
        visuals: visuals,
      ),
    );
    await tester.tap(find.bySemanticsLabel('${song.title} 操作'));
    await tester.pumpAndSettle();
    final entry = find.text('睡眠定时器');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    final sheetContext = tester.element(find.text('自定义时长（分钟）'));
    expect(sheetContext.echoColors.surface, visuals.panelSurface);
    for (final minutes in [15, 30, 45, 60]) {
      expect(find.text('$minutes 分钟'), findsOneWidget);
    }
    await tester.enterText(find.byType(TextField), '181');
    await tester.pump();
    expect(find.text('请输入 1 到 180 之间的分钟数'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('开始自定义定时'));
    await tester.pumpAndSettle();
    expect(notifier.requested, const Duration(minutes: 1));
    final countdown = find.bySemanticsLabel(RegExp(r'睡眠定时器，剩余 .*调整定时'));
    expect(tester.getSize(countdown).height, greaterThanOrEqualTo(48));
    await tester.tap(countdown);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('延长 15 分钟'));
    await tester.pumpAndSettle();
    expect(notifier.extended, isTrue);
    await tester.tap(countdown);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('本曲结束时'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('睡眠定时器，本曲后暂停，调整定时'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('取消定时'));
    await tester.pumpAndSettle();
    expect(find.text('正在播放'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lyric preview rapid repeat lines and closing full player', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final notifier = _QueueTransport(
      initialState().copyWith(position: const Duration(milliseconds: 500)),
    );
    final lyrics = Lyrics(
      sourceId: 'subsonic',
      entries: [
        StructuredLyrics(
          synced: true,
          lines: [
            LyricsLine(startMs: 0, value: '作词 : Taylor Swift'),
            LyricsLine(startMs: 1000, value: '作曲 : Taylor Swift'),
            LyricsLine(startMs: 2000, value: '作词 : Taylor Swift'),
            LyricsLine(startMs: 3000, value: '第三句歌词'),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          libraryRepositoryProvider.overrideWithValue(
            _EmptyLibraryRepository(),
          ),
          playerProvider.overrideWith((ref) => notifier),
          currentSongPaletteProvider.overrideWith((ref) async => null),
          themedPlayerVisualsProvider(Brightness.dark).overrideWithValue(
            EchoMediaVisuals.fallback(brightness: Brightness.dark),
          ),
          currentLyricsProvider.overrideWith((ref) async => lyrics),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: Align(alignment: Alignment.bottomCenter, child: MiniPlayer()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('mini-player-track')));
    await tester.pumpAndSettle();

    notifier.emit(
      initialState().copyWith(position: const Duration(milliseconds: 500)),
    );
    await tester.pump(const Duration(milliseconds: 30));
    notifier.emit(
      initialState().copyWith(position: const Duration(milliseconds: 1500)),
    );
    await tester.pump(const Duration(milliseconds: 30));
    notifier.emit(
      initialState().copyWith(position: const Duration(milliseconds: 2500)),
    );
    await tester.pump(const Duration(milliseconds: 30));
    notifier.emit(
      initialState().copyWith(position: const Duration(milliseconds: 3500)),
    );
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.text('第三句歌词'), findsOneWidget);

    // Also verify rapid A -> B -> A -> C track switches do not collide keys
    // before closing the route.
    final trackC = Song(id: 'third', title: 'Third song');
    final queue = <Song>[song, initialState().queue[1], trackC];
    for (final index in [1, 0, 2]) {
      notifier.emit(
        initialState().copyWith(
          queue: queue,
          currentSong: queue[index],
          currentIndex: index,
        ),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }

    await tester.tap(find.bySemanticsLabel('收起播放器'));
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'quality badge, lyric preview, and queue title feedback hug visual content within 48dp targets',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final lyrics = Lyrics(
        sourceId: 'subsonic',
        entries: [
          StructuredLyrics(
            synced: true,
            lines: [LyricsLine(startMs: 0, value: 'Hi')],
          ),
        ],
      );
      final notifier = _QueueTransport(
        initialState().copyWith(position: const Duration(milliseconds: 500)),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            libraryRepositoryProvider.overrideWithValue(
              _EmptyLibraryRepository(),
            ),
            playerProvider.overrideWith((ref) => notifier),
            currentSongPaletteProvider.overrideWith((ref) async => null),
            themedPlayerVisualsProvider(Brightness.dark).overrideWithValue(
              EchoMediaVisuals.fallback(brightness: Brightness.dark),
            ),
            currentLyricsProvider.overrideWith((ref) async => lyrics),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: MiniPlayer(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('mini-player-track')));
      await tester.pumpAndSettle();

      final quality = find.byKey(
        const ValueKey('full_player_quality_metadata'),
      );
      final qualityFeedback = find.descendant(
        of: quality,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.position == DecorationPosition.foreground,
        ),
      );
      expect(tester.getSize(quality).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(qualityFeedback).height, lessThan(32));
      expect(
        tester.widget<EchoPressable>(quality).borderRadius,
        BorderRadius.circular(6),
      );

      final lyric = find.ancestor(
        of: find.text('Hi'),
        matching: find.byType(EchoPressable),
      );
      final lyricFeedback = find.descendant(
        of: lyric,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.position == DecorationPosition.foreground,
        ),
      );
      expect(tester.getSize(lyric).height, greaterThanOrEqualTo(48));
      expect(
        tester.getSize(lyricFeedback).width,
        lessThan(tester.getSize(lyric).width - 100),
      );

      final queueTitle = find.ancestor(
        of: find.text('正在播放'),
        matching: find.byType(EchoPressable),
      );
      final queueFeedback = find.descendant(
        of: queueTitle,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox && w.position == DecorationPosition.foreground,
        ),
      );
      expect(tester.getSize(queueTitle).height, greaterThanOrEqualTo(48));
      expect(
        tester.getSize(queueFeedback).width,
        lessThan(tester.getSize(queueTitle).width),
      );
    },
  );
}
