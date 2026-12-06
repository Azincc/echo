import 'package:flutter/material.dart';

import '../../../core/design/echo_design.dart';
import 'player_palette_transition.dart';

/// The two spatial states used by the shared player background Hero.
enum EchoPlayerBackdropMode { mini, stage }

/// Artwork-derived background shared by MiniPlayer and the full player.
///
/// Both modes use a three-stop gradient so the Hero shuttle can interpolate
/// one stable material instead of cross-fading unrelated widgets.
class EchoPlayerBackdrop extends StatelessWidget {
  const EchoPlayerBackdrop({
    super.key,
    required this.visuals,
    required this.mode,
  });

  final EchoMediaVisuals visuals;
  final EchoPlayerBackdropMode mode;

  /// Context-free material used when no token scope is available.
  BoxDecoration get decoration =>
      _PlayerBackdropSpec(visuals: visuals, mode: mode).decoration;

  BoxDecoration decorationFor(BuildContext context, EchoMediaVisuals frame) {
    return _PlayerBackdropSpec(
      visuals: frame,
      mode: mode,
      radius: context.echoRadii.surface.topLeft.x,
    ).decoration;
  }

  @override
  Widget build(BuildContext context) {
    final radius = context.echoRadii.surface.topLeft.x;
    final palette = PlayerPaletteTransition.paletteOf(context);
    if (palette == null) {
      return DecoratedBox(
        decoration: _PlayerBackdropSpec(
          visuals: visuals,
          mode: mode,
          radius: radius,
        ).decoration,
        child: const SizedBox.expand(),
      );
    }
    return ValueListenableBuilder<EchoMediaVisuals>(
      valueListenable: palette,
      child: const SizedBox.expand(),
      builder: (_, frame, child) => DecoratedBox(
        decoration: _PlayerBackdropSpec(
          visuals: frame,
          mode: mode,
          radius: radius,
        ).decoration,
        child: child,
      ),
    );
  }
}

/// Interpolates the MiniPlayer background into the player stage on the route's
/// single Hero timeline.
///
/// Start at the actual departing colour, including an interrupted palette
/// fade, and converge on the destination's displayed gradient as it evolves.
Widget playerBackgroundFlightShuttleBuilder(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final fromHero = fromHeroContext.widget as Hero;
  final toHero = toHeroContext.widget as Hero;
  final fromChild = fromHero.child;
  final toChild = toHero.child;

  if (_reduceMotion(flightContext)) return toChild;

  final fromBackdrop = fromChild is EchoPlayerBackdrop ? fromChild : null;
  final toBackdrop = toChild is EchoPlayerBackdrop ? toChild : null;
  if (fromBackdrop == null || toBackdrop == null) return toChild;

  final fromRadius = fromHeroContext.echoRadii.surface.topLeft.x;
  final toRadius = toHeroContext.echoRadii.surface.topLeft.x;
  final startPalette =
      PlayerPaletteTransition.paletteOf(fromHeroContext)?.value ??
      fromBackdrop.visuals;
  final destination = PlayerPaletteTransition.paletteOf(toHeroContext);
  final start = _PlayerBackdropSpec(
    visuals: startPalette,
    mode: fromBackdrop.mode,
    radius: fromRadius,
  ).decoration;
  var targetPalette = destination?.value ?? toBackdrop.visuals;
  var end = _PlayerBackdropSpec(
    visuals: targetPalette,
    mode: toBackdrop.mode,
    radius: toRadius,
  ).decoration;

  return AnimatedBuilder(
    animation: Listenable.merge([animation, destination]),
    builder: (context, child) {
      final progress = flightDirection == HeroFlightDirection.push
          ? animation.value
          : 1 - animation.value;
      // A new palette may arrive before landing. Its surfaces already carry
      // the foreground and control contrast resolved by EchoMediaVisuals.
      final palette = destination?.value ?? toBackdrop.visuals;
      if (!identical(palette, targetPalette)) {
        targetPalette = palette;
        end = _PlayerBackdropSpec(
          visuals: palette,
          mode: toBackdrop.mode,
          radius: toRadius,
        ).decoration;
      }
      return RepaintBoundary(
        child: DecoratedBox(
          key: const ValueKey<String>('player-background-flight'),
          decoration: BoxDecoration.lerp(start, end, progress)!,
          child: const SizedBox.expand(),
        ),
      );
    },
  );
}

bool _reduceMotion(BuildContext context) {
  final mediaQuery = MediaQuery.maybeOf(context);
  return mediaQuery?.disableAnimations ??
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .disableAnimations;
}

class _PlayerBackdropSpec {
  const _PlayerBackdropSpec({
    required this.visuals,
    required this.mode,
    this.radius = 16,
  });

  final EchoMediaVisuals visuals;
  final EchoPlayerBackdropMode mode;

  /// Corner radius of the compact surface, resolved from the corner-style
  /// token so MiniPlayer and its content clip share one shape.
  final double radius;

  static const List<double> _gradientStops = <double>[0, 0.48, 1];

  List<Color> get colors => switch (mode) {
    EchoPlayerBackdropMode.mini => <Color>[
      visuals.miniSurface,
      visuals.miniSurface,
      visuals.miniSurface,
    ],
    EchoPlayerBackdropMode.stage => <Color>[
      visuals.stageGlow,
      visuals.stageBase,
      visuals.stageBottom,
    ],
  };

  BorderRadius get borderRadius => switch (mode) {
    EchoPlayerBackdropMode.mini => BorderRadius.all(Radius.circular(radius)),
    EchoPlayerBackdropMode.stage => BorderRadius.zero,
  };

  BoxBorder? get border => switch (mode) {
    EchoPlayerBackdropMode.mini => Border.all(color: visuals.controlAccent),
    EchoPlayerBackdropMode.stage => null,
  };

  BoxDecoration get decoration => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
      stops: _gradientStops,
    ),
    borderRadius: borderRadius,
    border: border,
    boxShadow: const <BoxShadow>[],
  );
}
