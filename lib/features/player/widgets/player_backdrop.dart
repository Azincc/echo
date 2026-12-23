import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/echo_design.dart';
import '../../../widgets/echo_listening_canvas.dart';
import 'player_hero_helpers.dart' show playerCoverHeroTag;
import 'player_palette_transition.dart';

/// The two spatial states used by the shared player background Hero.
enum EchoPlayerBackdropMode { mini, stage }

// The shuttle paints above the page. Keep it full-bleed for the short handoff
// to the real stage, so no part of the toolbar can peek out above its edge.
const _stageEdge = .94;
const _stageOverlap = .96;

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
/// The pull preview and the route flight share one cover and one expansion
/// value. Solid mode interpolates the accessible fallback palette.
class EchoPlayerBackdrop extends StatelessWidget {
  const EchoPlayerBackdrop({
    super.key,
    required this.visuals,
    required this.mode,
    this.expansion = 0,
    this.artwork,
    this.atmosphere = true,
  });

  final EchoMediaVisuals visuals;
  final EchoPlayerBackdropMode mode;
  final double expansion;
  final String? artwork;
  final bool atmosphere;

  /// Context-free material used when no token scope is available.
  BoxDecoration get decoration => _PlayerBackdropSpec(
    visuals: visuals,
    mode: mode,
    expansion: expansion,
  ).decoration;

  BoxDecoration decorationFor(BuildContext context, EchoMediaVisuals frame) {
    return _PlayerBackdropSpec(
      visuals: frame,
      mode: mode,
      expansion: expansion,
      radius: context.echoRadii.surface.topLeft.x,
    ).decoration;
  }

  @override
  Widget build(BuildContext context) {
    final palette = PlayerPaletteTransition.paletteOf(context);
    Widget surface(BuildContext context, EchoMediaVisuals frame) {
      if (EchoGlass.qualityOf(context) != null) {
        final stage = mode == EchoPlayerBackdropMode.stage;
        if (!stage && expansion == 0) {
          return EchoGlassSurface(color: frame.miniSurface, radius: 30);
        }
        return _stageChrome(
          frame,
          _StageBackground(
            artwork: artwork,
            frame: frame,
            progress: stage ? 1 : expansion,
            moving: stage,
            atmosphere: atmosphere,
          ),
        );
      }
      final backdrop = DecoratedBox(
        decoration: decorationFor(context, frame),
        child:
            atmosphere &&
                (mode == EchoPlayerBackdropMode.stage || expansion > 0)
            ? PlayerAtmosphere(
                visuals: frame,
                moving: false,
                intensity: mode == EchoPlayerBackdropMode.stage ? 1 : expansion,
              )
            : const SizedBox.expand(),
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

// PlayerStage already clips the moving card. Blend the thumbnail and palette
// here without another changing glass lens, clip or full-screen opacity layer.
class _StageBackground extends StatelessWidget {
  const _StageBackground({
    required this.artwork,
    required this.frame,
    required this.progress,
    required this.moving,
    this.atmosphere = true,
  });

  final String? artwork;
  final EchoMediaVisuals frame;
  final double progress;
  final bool moving;
  final bool atmosphere;

  @override
  Widget build(BuildContext context) {
    final reveal = const Interval(
      .01,
      .66,
      curve: Curves.easeInOut,
    ).transform(progress);
    final base = Color.lerp(frame.stageBase, frame.stageBottom, .61);
    return EchoListeningCanvas(
      key: const ValueKey('stage-artwork'),
      heroTag: playerCoverHeroTag,
      artwork: artwork,
      background: Color.lerp(frame.miniSurface, base, reveal)!,
      strength: .16 * reveal,
      child: atmosphere
          ? PlayerAtmosphere(
              visuals: frame,
              moving:
                  moving &&
                  artwork?.isNotEmpty == true &&
                  !EchoGlass.isMinimal(context),
              intensity: reveal,
            )
          : const SizedBox.expand(),
    );
  }
}

/// Pause only the artwork while a finger is on the player. The controls,
/// lyrics and their gesture recognizers must keep ticking normally.
class PlayerAtmosphereScope extends StatefulWidget {
  const PlayerAtmosphereScope({
    super.key,
    required this.enabled,
    required this.child,
  });

  final bool enabled;
  final Widget child;

  @override
  State<PlayerAtmosphereScope> createState() => _PlayerAtmosphereScopeState();
}

class _PlayerAtmosphereScopeState extends State<PlayerAtmosphereScope> {
  final _pointers = <int>{};

  void _release(PointerEvent event) {
    if (_pointers.remove(event.pointer) && _pointers.isEmpty) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) {
      if (_pointers.add(event.pointer) && _pointers.length == 1) {
        setState(() {});
      }
    },
    onPointerUp: _release,
    onPointerCancel: _release,
    child: _AtmosphereMotion(
      enabled: widget.enabled && _pointers.isEmpty,
      child: widget.child,
    ),
  );
}

class _AtmosphereMotion extends InheritedWidget {
  const _AtmosphereMotion({required this.enabled, required super.child});

  final bool enabled;

  @override
  bool updateShouldNotify(_AtmosphereMotion oldWidget) =>
      oldWidget.enabled != enabled;
}

/// Only the three pools of light repaint. The blurred bitmap, controls and
/// text stay outside this layer, even on devices using a software rasterizer.
class PlayerAtmosphere extends StatefulWidget {
  const PlayerAtmosphere({
    super.key,
    required this.visuals,
    required this.moving,
    this.intensity = 1,
  });

  final EchoMediaVisuals visuals;
  final bool moving;
  final double intensity;

  @override
  State<PlayerAtmosphere> createState() => _PlayerAtmosphereState();
}

class _PlayerAtmosphereState extends State<PlayerAtmosphere>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 32),
  );
  ModalRoute<dynamic>? _route;
  bool _allowMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_route != route) {
      _detachRoute();
      _route = route;
      route?.animation?.addStatusListener(_syncMotion);
      route?.secondaryAnimation?.addStatusListener(_syncMotion);
    }
    final idle = context
        .dependOnInheritedWidgetOfExactType<_AtmosphereMotion>();
    _allowMotion =
        idle?.enabled != false &&
        !context.echoReduceMotion &&
        !MediaQuery.highContrastOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _syncMotion();
  }

  @override
  void didUpdateWidget(PlayerAtmosphere oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.moving != widget.moving) _syncMotion();
  }

  void _detachRoute() {
    _route?.animation?.removeStatusListener(_syncMotion);
    _route?.secondaryAnimation?.removeStatusListener(_syncMotion);
  }

  void _syncMotion([AnimationStatus? status]) {
    final animate =
        widget.moving &&
        _allowMotion &&
        _route?.isCurrent != false &&
        _route?.animation?.isCompleted != false &&
        _route?.secondaryAnimation?.isDismissed != false;
    if (animate && !_phase.isAnimating) {
      _phase.repeat();
    } else if (!animate && _phase.isAnimating) {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    _detachRoute();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.visuals;
    final dark = colors.foreground.computeLuminance() > .5;
    final edge = dark ? const Color(0xff07101a) : const Color(0xfffffdf9);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -.2),
          radius: 1.34,
          colors: [
            edge.withValues(alpha: 0),
            edge.withValues(alpha: .24 * widget.intensity),
          ],
          stops: const [.36, 1],
        ),
      ),
      child: RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey('player-atmosphere'),
          painter: _CoverLightPainter(colors, _phase, widget.intensity),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _CoverLightPainter extends CustomPainter {
  _CoverLightPainter(this.colors, this.phase, this.intensity)
    : super(repaint: phase);

  final EchoMediaVisuals colors;
  final Animation<double> phase;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final angle = phase.value * 2 * math.pi;
    final area = Offset.zero & size;
    final paint = Paint();
    void light(double x, double y, double reach, Color hue, double opacity) {
      final center = Offset(size.width * x, size.height * y);
      final radius = size.longestSide * reach;
      final bounds = Rect.fromCircle(center: center, radius: radius);
      paint.shader = RadialGradient(
        radius: .5,
        colors: [
          hue.withValues(alpha: opacity * intensity),
          hue.withValues(alpha: opacity * .52 * intensity),
          hue.withValues(alpha: 0),
        ],
        stops: const [0, .48, 1],
      ).createShader(bounds);
      canvas.drawRect(bounds.intersect(area), paint);
    }

    final a = math.sin(angle);
    final b = math.cos(angle);
    final c = math.sin(2 * angle + .72);
    light(.18 + .29 * a, .17 + .13 * b, .61, colors.stageGlow, .96);
    light(.87 - .23 * b, .50 + .20 * c, .55, colors.stageReflection, .86);
    light(.34 - .36 * c, .90 + .15 * a, .56, colors.stageBottom, .88);
  }

  @override
  bool shouldRepaint(_CoverLightPainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.phase != phase ||
      oldDelegate.intensity != intensity;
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
      final artwork = toBackdrop.artwork ?? fromBackdrop.artwork;
      if (artwork?.isNotEmpty == true && EchoGlass.qualityOf(context) != null) {
        final begin = fromBackdrop.mode == EchoPlayerBackdropMode.stage
            ? 1.0
            : fromBackdrop.expansion;
        final end = toBackdrop.mode == EchoPlayerBackdropMode.stage
            ? 1.0
            : toBackdrop.expansion;
        final t = (begin + (end - begin) * progress).clamp(0.0, 1.0);
        return _stageChrome(
          push ? to : from,
          RepaintBoundary(
            child: ClipRRect(
              key: const ValueKey<String>('player-background-flight'),
              borderRadius: BorderRadius.circular(
                30 * (1 - Curves.easeIn.transform(t)),
              ),
              child: _StageBackground(
                artwork: artwork,
                frame: EchoMediaVisuals.lerp(from, to, progress),
                progress: t,
                moving: false,
                atmosphere: false,
              ),
            ),
          ),
        );
      }
      final start = _PlayerBackdropSpec(
        visuals: from,
        mode: fromBackdrop.mode,
        expansion: fromBackdrop.expansion,
        radius: fromRadius,
      ).decoration;
      final end = _PlayerBackdropSpec(
        visuals: to,
        mode: toBackdrop.mode,
        expansion: toBackdrop.expansion,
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
    this.expansion = 0,
  });

  final EchoMediaVisuals visuals;
  final EchoPlayerBackdropMode mode;

  /// Corner radius of the compact surface, resolved from the corner-style
  /// token so MiniPlayer and its content clip share one shape.
  final double radius;
  final double expansion;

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

  BoxDecoration get decoration {
    final start = BoxDecoration(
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
    if (expansion <= 0) return start;
    final end = _PlayerBackdropSpec(
      visuals: visuals,
      mode: EchoPlayerBackdropMode.stage,
    ).decoration;
    return BoxDecoration.lerp(start, end, expansion)!;
  }
}
