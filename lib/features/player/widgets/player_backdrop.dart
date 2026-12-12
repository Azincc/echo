import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/echo_design.dart';
import 'player_palette_transition.dart';

/// The two spatial states used by the shared player background Hero.
enum EchoPlayerBackdropMode { mini, stage }

// The shuttle paints above the page. Keep it full-bleed for the short handoff
// to the real stage, so no part of the toolbar can peek out above its edge.
const _stageEdge = .94;
const _stageOverlap = .96;
const playerStageFade = Interval(_stageEdge, 1, curve: Curves.easeOut);

RectTween playerBackgroundRectTween(Rect? begin, Rect? end) =>
    _BackdropRectTween(begin: begin ?? Rect.zero, end: end ?? Rect.zero);

class _BackdropRectTween extends RectTween {
  _BackdropRectTween({super.begin, super.end});

  @override
  Rect? lerp(double t) {
    final expanding = begin!.height < end!.height;
    final stage = expanding ? t : 1 - t;
    final progress = (stage / _stageEdge).clamp(0.0, 1.0);
    return super.lerp(expanding ? progress : 1 - progress);
  }
}

/// Keep the real backdrop below the controls until the overlay is opaque.
Widget playerStagePlaceholder(Animation<double> expansion, Widget backdrop) {
  return FadeTransition(
    opacity: expansion.drive(
      CurveTween(curve: const Interval(_stageEdge, _stageOverlap)),
    ),
    child: backdrop,
  );
}

// Attach system icon contrast to the painted surface, not the transparent
// route. As the card shrinks, the exposed bars belong to the page below it.
Widget _stageChrome(EchoMediaVisuals visuals, Widget child) {
  final lightInk = visuals.foreground.computeLuminance() > .5;
  final icons = lightInk ? Brightness.light : Brightness.dark;
  return AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: lightInk ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: visuals.stageBottom,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: icons,
    ),
    child: child,
  );
}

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
    final palette = PlayerPaletteTransition.paletteOf(context);
    Widget surface(BuildContext context, EchoMediaVisuals frame) {
      final backdrop = DecoratedBox(
        decoration: decorationFor(context, frame),
        child: const SizedBox.expand(),
      );
      return mode == EchoPlayerBackdropMode.stage
          ? _stageChrome(frame, backdrop)
          : backdrop;
    }

    if (palette == null) return surface(context, visuals);
    return ValueListenableBuilder<EchoMediaVisuals>(
      valueListenable: palette,
      builder: (context, frame, _) => surface(context, frame),
    );
  }
}

/// Interpolates the MiniPlayer background into the player stage on the route's
/// single Hero timeline.
///
/// Follow both displayed palettes: an artwork update may still be animating
/// on the departing stage when a drag starts or reverses.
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
  final source = PlayerPaletteTransition.paletteOf(fromHeroContext);
  final destination = PlayerPaletteTransition.paletteOf(toHeroContext);
  final push = flightDirection == HeroFlightDirection.push;
  final stageHero = push ? toHero : fromHero;
  final shuttle = AnimatedBuilder(
    animation: Listenable.merge([animation, source, destination]),
    builder: (context, child) {
      final progress = push ? animation.value : 1 - animation.value;
      final from = source?.value ?? fromBackdrop.visuals;
      final to = destination?.value ?? toBackdrop.visuals;
      final start = _PlayerBackdropSpec(
        visuals: from,
        mode: fromBackdrop.mode,
        radius: fromRadius,
      ).decoration;
      final end = _PlayerBackdropSpec(
        visuals: to,
        mode: toBackdrop.mode,
        radius: toRadius,
      ).decoration;
      return _stageChrome(
        push ? to : from,
        RepaintBoundary(
          child: DecoratedBox(
            key: const ValueKey<String>('player-background-flight'),
            decoration: BoxDecoration.lerp(start, end, progress)!,
            child: const SizedBox.expand(),
          ),
        ),
      );
    },
  );
  if (stageHero.placeholderBuilder == null) return shuttle;
  return FadeTransition(
    opacity: animation.drive(
      Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: const Interval(_stageOverlap, 1))),
    ),
    child: shuttle,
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
