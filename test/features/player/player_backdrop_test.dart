import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/utils/cover_ref_security.dart';
import 'package:echoes/features/player/widgets/player_hero_helpers.dart';
import 'package:echoes/features/player/widgets/player_palette_transition.dart';
import 'package:echoes/widgets/cover_art_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassAdaptiveScope, GlassQuality;
import 'package:palette_generator/palette_generator.dart';

void main() {
  final visuals = EchoMediaVisuals.fromPalette(
    PaletteGenerator.fromColors(<PaletteColor>[
      PaletteColor(const Color(0xFFFFE36B), 120),
      PaletteColor(const Color(0xFF4E77C8), 30),
      PaletteColor(const Color(0xFFD9B43C), 24),
    ]),
    brightness: Brightness.light,
  );

  testWidgets('pull reuses one 64px texture from the foreground frame', (
    tester,
  ) async {
    const url = 'https://example.test/player-cover';
    final artwork = toTrustedCoverUrlRef(url);
    const key = CachedNetworkImageProvider(url);
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
    final picture = recorder.endRecording();
    final frame = ImageInfo(image: picture.toImageSync(180, 120));
    picture.dispose();
    imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(SynchronousFuture(frame)),
    );
    addTearDown(() => imageCache.evict(key));
    final progress = ValueNotifier(.23);
    addTearDown(progress.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: GlassAdaptiveScope(
            minQuality: GlassQuality.standard,
            maxQuality: GlassQuality.standard,
            initialQuality: GlassQuality.standard,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ValueListenableBuilder(
                  valueListenable: progress,
                  builder: (_, t, _) => EchoPlayerBackdrop(
                    visuals: visuals,
                    mode: EchoPlayerBackdropMode.mini,
                    expansion: t,
                    artwork: artwork,
                  ),
                ),
                CoverArtImage(coverArtId: artwork, heroTag: playerCoverHeroTag),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    ui.Image texture() => tester
        .widget<RawImage>(
          find.descendant(
            of: find.byType(EchoPlayerBackdrop),
            matching: find.byType(RawImage),
          ),
        )
        .image!;
    final cached = texture();
    expect((cached.width, cached.height), (64, 64));
    expect(find.byType(CoverArtImage), findsOneWidget);
    expect(find.byType(EchoGlassSurface), findsNothing);
    expect(find.byType(ImageFiltered), findsNothing);
    progress.value = .81;
    await tester.pump();
    expect(texture(), same(cached));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(cached.debugDisposed, isTrue);
  });

  testWidgets('atmosphere ticks only when the stage is idle and uncovered', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerAtmosphereScope(
          enabled: true,
          child: PlayerAtmosphere(visuals: visuals, moving: true),
        ),
      ),
    );
    final stage = find.byKey(const ValueKey('player-atmosphere'));
    final painter = tester.widget<CustomPaint>(stage).painter!;
    var ticks = 0;
    void count() => ticks++;
    painter.addListener(count);
    const step = Duration(milliseconds: 32);
    await tester.pump(step);
    expect(ticks, greaterThan(0));
    final gesture = await tester.startGesture(tester.getCenter(stage));
    await tester.pump();
    final held = ticks;
    await tester.pump(step);
    expect(ticks, held);
    await gesture.cancel();
    await tester.pump();
    await tester.pump(step);
    expect(ticks, greaterThan(held));
    final context = tester.element(stage);
    final navigator = Navigator.of(context);
    final sheet = showModalBottomSheet<void>(
      context: context,
      builder: (_) => const SizedBox(height: 240),
    );
    await tester.pump();
    final covered = ticks;
    await tester.pump(const Duration(seconds: 1));
    expect(ticks, covered);
    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await sheet;
    expect(ticks, greaterThan(covered));
    painter.removeListener(count);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only the backdrop animates until high contrast is enabled', (
    tester,
  ) async {
    final next = EchoMediaVisuals.fallback(
      brightness: Brightness.light,
      seed: const Color(0xff20668f),
    );
    final foregroundBuilds = <EchoColors>[];
    const childKey = Key('player-controls');
    final controls = Builder(
      key: childKey,
      builder: (context) {
        foregroundBuilds.add(context.echoColors);
        return const SizedBox.shrink();
      },
    );
    Widget player(EchoMediaVisuals target, {bool highContrast = false}) =>
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(highContrast: highContrast),
            child: PlayerPaletteTransition(
              visuals: target,
              role: EchoMediaSurfaceRole.stage,
              child: controls,
            ),
          ),
        );

    await tester.pumpWidget(player(visuals));
    final displayed = PlayerPaletteTransition.paletteOf(
      tester.element(find.byKey(childKey)),
    )!;
    await tester.pumpWidget(player(next));
    expect(foregroundBuilds.last.surface, next.stageBase);
    await tester.pump(const Duration(milliseconds: 40));
    final frame = displayed.value;
    expect(frame, isNot(visuals));
    expect(frame, isNot(next));
    await tester.pump(const Duration(milliseconds: 40));
    expect(displayed.value, isNot(frame));
    expect(foregroundBuilds, hasLength(2));

    await tester.pumpWidget(player(next, highContrast: true));
    expect(displayed.value, next);
    expect(foregroundBuilds.last.muted, next.foreground);
    await tester.pumpWidget(player(visuals, highContrast: true));
    expect(displayed.value, visuals);
  });

  testWidgets('mini and stage expose the intended backdrop materials', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Row(
          children: <Widget>[
            SizedBox(
              width: 220,
              height: 72,
              child: EchoPlayerBackdrop(
                key: const Key('mini-backdrop'),
                visuals: visuals,
                mode: EchoPlayerBackdropMode.mini,
              ),
            ),
            Expanded(
              child: EchoPlayerBackdrop(
                key: const Key('stage-backdrop'),
                visuals: visuals,
                mode: EchoPlayerBackdropMode.stage,
              ),
            ),
          ],
        ),
      ),
    );

    final miniDecoration = _backdropDecoration(
      tester,
      const Key('mini-backdrop'),
    );
    expect(visuals.foreground.computeLuminance(), lessThan(0.05));
    final miniGradient = miniDecoration.gradient! as LinearGradient;
    expect(miniGradient.colors, <Color>[
      visuals.miniSurface,
      visuals.miniSurface,
      visuals.miniSurface,
    ]);
    expect(
      miniDecoration.borderRadius,
      const BorderRadius.all(Radius.circular(16)),
    );
    expect(miniDecoration.border, isA<Border>());
    expect((miniDecoration.border! as Border).top.color, visuals.controlAccent);
    expect(miniDecoration.boxShadow, isEmpty);

    final stageDecoration = _backdropDecoration(
      tester,
      const Key('stage-backdrop'),
    );
    final stageGradient = stageDecoration.gradient! as LinearGradient;
    expect(stageGradient.colors, <Color>[
      visuals.stageGlow,
      visuals.stageBase,
      visuals.stageBottom,
    ]);
    expect(stageDecoration.borderRadius, BorderRadius.zero);
    expect(stageDecoration.border, isNull);
    expect(stageDecoration.boxShadow, isEmpty);
    expect(
      find.descendant(
        of: find.byKey(const Key('stage-backdrop')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).gradient is RadialGradient,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('stage keeps contrast-safe stops for varied seeds', (
    tester,
  ) async {
    final seeds = <Color>[
      const Color(0xFF2F6F8F),
      const Color(0xFFFFE36B),
      const Color(0xFF172039),
      const Color(0xFF415938),
    ];

    for (final seed in seeds) {
      final frame = EchoMediaVisuals.fallback(
        brightness: ThemeData.estimateBrightnessForColor(seed),
        seed: seed,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: EchoPlayerBackdrop(
            key: const Key('seeded-backdrop'),
            visuals: frame,
            mode: EchoPlayerBackdropMode.stage,
          ),
        ),
      );

      final decoration = _backdropDecoration(
        tester,
        const Key('seeded-backdrop'),
      );
      final gradient = decoration.gradient! as LinearGradient;
      expect(gradient.colors, hasLength(3), reason: '$seed');
      for (final color in gradient.colors) {
        expect(
          EchoColors.contrastRatio(frame.foreground, color),
          greaterThanOrEqualTo(4.5),
          reason: 'foreground on $color for $seed',
        );
        expect(
          EchoColors.contrastRatio(frame.controlAccent, color),
          greaterThanOrEqualTo(3),
          reason: 'control accent on $color for $seed',
        );
      }
    }
  });

  testWidgets(
    'background Hero uses one contrast-safe material flight in both directions',
    (tester) async {
      await tester.pumpWidget(_heroApp(visuals: visuals));

      await tester.tap(find.byKey(const Key('open-player')));
      await tester.pump();

      var previousRadius = 16.0;
      for (var step = 1; step <= 3; step += 1) {
        await tester.pump(const Duration(milliseconds: 75));
        final decoration = _flightDecoration(tester);
        _expectContrastSafe(decoration, visuals);
        final radius = _radiusOf(decoration);
        expect(radius, lessThan(previousRadius));
        expect(radius, greaterThan(0));
        expect(decoration.boxShadow, isEmpty);
        previousRadius = radius;

        if (step == 2) {
          final border = decoration.border! as Border;
          expect(border.top.width, greaterThan(0));
          expect(border.top.width, lessThan(1));
        }
      }

      await tester.pump(const Duration(milliseconds: 75));
      final landedStage = _flightDecoration(tester);
      _expectRadiusValue(landedStage, 0);
      expect((landedStage.gradient! as LinearGradient).colors, <Color>[
        visuals.stageGlow,
        visuals.stageBase,
        visuals.stageBottom,
      ]);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('player-background-flight')),
        findsNothing,
      );
      final stageDecoration = _backdropDecoration(
        tester,
        const Key('target-backdrop'),
      );
      expect((stageDecoration.gradient! as LinearGradient).colors, <Color>[
        visuals.stageGlow,
        visuals.stageBase,
        visuals.stageBottom,
      ]);

      await tester.tap(find.byKey(const Key('close-player')));
      await tester.pump();

      previousRadius = 0;
      for (var step = 1; step <= 3; step += 1) {
        await tester.pump(const Duration(milliseconds: 75));
        final decoration = _flightDecoration(tester);
        _expectContrastSafe(decoration, visuals);
        final radius = _radiusOf(decoration);
        expect(radius, greaterThan(previousRadius));
        expect(radius, lessThan(16));
        previousRadius = radius;
      }

      await tester.pump(const Duration(milliseconds: 75));
      final landedMini = _flightDecoration(tester);
      _expectRadiusValue(landedMini, 16);
      expect((landedMini.gradient! as LinearGradient).colors, <Color>[
        visuals.miniSurface,
        visuals.miniSurface,
        visuals.miniSurface,
      ]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('source-backdrop')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('player-background-flight')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'a palette arriving in flight carries through landing and retargets from the visible colour',
    (tester) async {
      final destination = ValueNotifier(visuals);
      addTearDown(destination.dispose);
      await tester.pumpWidget(
        _heroApp(visuals: visuals, destination: destination),
      );
      await tester.tap(find.byKey(const Key('open-player')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      final dark = EchoMediaVisuals.fallback(
        brightness: Brightness.dark,
        seed: const Color(0xff172039),
      );
      destination.value = dark;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final targetContext = tester.element(
        find.byKey(const Key('close-player')),
      );
      final displayed = PlayerPaletteTransition.paletteOf(targetContext)!;
      final inFlight = displayed.value;
      expect(inFlight, isNot(equals(dark)));
      expect(inFlight, isNot(equals(visuals)));
      expect(
        (_flightDecoration(tester).gradient! as LinearGradient).colors.first,
        inFlight.stageGlow,
      );
      await tester.pump();
      final next = EchoMediaVisuals.fallback(
        brightness: Brightness.dark,
        seed: const Color(0xff415938),
      );
      destination.value = next;
      await tester.pump();
      expect(displayed.value, inFlight);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        final decoration = _backdropDecoration(
          tester,
          const Key('target-backdrop'),
        );
        _expectContrastSafe(decoration, displayed.value);
      }
      expect(displayed.value, next);
    },
  );

  testWidgets('reduced motion uses the target backdrop without interpolation', (
    tester,
  ) async {
    await tester.pumpWidget(
      _heroApp(visuals: visuals, disableAnimations: true),
    );

    await tester.tap(find.byKey(const Key('open-player')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 75));

    expect(
      find.byKey(const ValueKey<String>('player-background-flight')),
      findsNothing,
    );
    expect(
      tester
          .widgetList<EchoPlayerBackdrop>(find.byType(EchoPlayerBackdrop))
          .map((backdrop) => backdrop.mode),
      contains(EchoPlayerBackdropMode.stage),
    );
  });

  testWidgets(
    'enabling reduced motion settles an ongoing palette change immediately',
    (tester) async {
      const key = Key('palette-target');
      Widget surface(EchoMediaVisuals target, {bool reduceMotion = false}) {
        return MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduceMotion),
            child: PlayerPaletteTransition(
              visuals: target,
              role: EchoMediaSurfaceRole.stage,
              child: EchoPlayerBackdrop(
                key: key,
                visuals: target,
                mode: EchoPlayerBackdropMode.stage,
              ),
            ),
          ),
        );
      }

      final next = EchoMediaVisuals.fallback(
        brightness: Brightness.dark,
        seed: const Color(0xff273541),
      );
      await tester.pumpWidget(surface(visuals));
      await tester.pumpWidget(surface(next));
      await tester.pump(const Duration(milliseconds: 40));
      final displayed = PlayerPaletteTransition.paletteOf(
        tester.element(find.byKey(key)),
      )!;
      expect(displayed.value, isNot(equals(next)));
      await tester.pumpWidget(surface(next, reduceMotion: true));
      expect(displayed.value, next);
      await tester.pumpWidget(surface(visuals, reduceMotion: true));
      expect(displayed.value, visuals);
    },
  );
}

Widget _heroApp({
  required EchoMediaVisuals visuals,
  ValueNotifier<EchoMediaVisuals>? destination,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    builder: (context, child) {
      final mediaQuery = MediaQuery.of(context);
      return MediaQuery(
        data: mediaQuery.copyWith(disableAnimations: disableAnimations),
        child: child!,
      );
    },
    home: _BackdropHeroSource(visuals: visuals, destination: destination),
  );
}

class _BackdropHeroSource extends StatelessWidget {
  const _BackdropHeroSource({required this.visuals, this.destination});

  final EchoMediaVisuals visuals;
  final ValueNotifier<EchoMediaVisuals>? destination;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 280,
              height: 72,
              child: Hero(
                tag: playerBackgroundHeroTag,
                createRectTween: playerLinearRectTween,
                flightShuttleBuilder: playerBackgroundFlightShuttleBuilder,
                child: EchoPlayerBackdrop(
                  key: const Key('source-backdrop'),
                  visuals: visuals,
                  mode: EchoPlayerBackdropMode.mini,
                ),
              ),
            ),
            const SizedBox(height: 24),
            TextButton(
              key: const Key('open-player'),
              onPressed: () => Navigator.of(context).push<void>(
                PageRouteBuilder<void>(
                  transitionDuration: const Duration(milliseconds: 300),
                  reverseTransitionDuration: const Duration(milliseconds: 300),
                  transitionsBuilder:
                      (context, animation, secondaryAnimation, child) => child,
                  pageBuilder: (context, animation, secondaryAnimation) {
                    if (destination != null) {
                      return ValueListenableBuilder<EchoMediaVisuals>(
                        valueListenable: destination!,
                        builder: (context, colors, _) =>
                            PlayerPaletteTransition(
                              visuals: colors,
                              role: EchoMediaSurfaceRole.stage,
                              child: _BackdropHeroTarget(visuals: colors),
                            ),
                      );
                    }
                    return _BackdropHeroTarget(visuals: visuals);
                  },
                ),
              ),
              child: const Text('Open'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BackdropHeroTarget extends StatelessWidget {
  const _BackdropHeroTarget({required this.visuals});

  final EchoMediaVisuals visuals;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Hero(
              tag: playerBackgroundHeroTag,
              createRectTween: playerLinearRectTween,
              flightShuttleBuilder: playerBackgroundFlightShuttleBuilder,
              child: EchoPlayerBackdrop(
                key: const Key('target-backdrop'),
                visuals: visuals,
                mode: EchoPlayerBackdropMode.stage,
              ),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: TextButton(
                key: const Key('close-player'),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

BoxDecoration _backdropDecoration(WidgetTester tester, Key backdropKey) {
  final decoratedBox = find.descendant(
    of: find.byKey(backdropKey),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is DecoratedBox &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).gradient is LinearGradient,
    ),
  );
  return tester.widget<DecoratedBox>(decoratedBox).decoration as BoxDecoration;
}

BoxDecoration _flightDecoration(WidgetTester tester) {
  final decoratedBox = find.byKey(
    const ValueKey<String>('player-background-flight'),
  );
  expect(decoratedBox, findsOneWidget);
  return tester.widget<DecoratedBox>(decoratedBox).decoration as BoxDecoration;
}

double _radiusOf(BoxDecoration decoration) {
  final radius = decoration.borderRadius! as BorderRadius;
  expect(radius.topRight.x, closeTo(radius.topLeft.x, 0.001));
  expect(radius.bottomLeft.x, closeTo(radius.topLeft.x, 0.001));
  expect(radius.bottomRight.x, closeTo(radius.topLeft.x, 0.001));
  return radius.topLeft.x;
}

void _expectRadiusValue(BoxDecoration decoration, double expected) {
  expect(_radiusOf(decoration), closeTo(expected, 0.001));
}

void _expectContrastSafe(BoxDecoration decoration, EchoMediaVisuals visuals) {
  final gradient = decoration.gradient! as LinearGradient;
  for (final color in gradient.colors) {
    expect(
      EchoColors.contrastRatio(visuals.foreground, color),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      EchoColors.contrastRatio(visuals.controlAccent, color),
      greaterThanOrEqualTo(3),
    );
  }
}
