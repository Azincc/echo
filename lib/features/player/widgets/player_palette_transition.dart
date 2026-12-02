import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/echo_design.dart';

/// Shares one displayed palette between the scene, its system bars and any
/// background Hero in the overlay. Playback state is outside the animation.
class PlayerPaletteTransition extends StatefulWidget {
  const PlayerPaletteTransition({
    super.key,
    required this.visuals,
    required this.role,
    required this.child,
  });

  final EchoMediaVisuals visuals;
  final EchoMediaSurfaceRole role;
  final Widget child;

  static ValueListenable<EchoMediaVisuals>? paletteOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PlayerPalette>()?.displayed;

  @override
  State<PlayerPaletteTransition> createState() =>
      _PlayerPaletteTransitionState();
}

class _PlayerPaletteTransitionState extends State<PlayerPaletteTransition>
    with SingleTickerProviderStateMixin {
  late final _displayed = ValueNotifier(widget.visuals);
  late final _controller = AnimationController(vsync: this)
    ..addListener(_sample);
  late EchoMediaVisuals _begin = widget.visuals;
  late Curve _curve;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = context.echoMotion;
    _curve = motion.sceneCurve;
    _controller.duration = motion.resolve(context, motion.scene);
    if (_controller.duration == Duration.zero) {
      _controller.stop();
      _displayed.value = widget.visuals;
    }
  }

  void _sample() {
    _displayed.value = EchoMediaVisuals.lerp(
      _begin,
      widget.visuals,
      _curve.transform(_controller.value),
    );
  }

  @override
  void didUpdateWidget(PlayerPaletteTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visuals == oldWidget.visuals) return;
    _begin = _displayed.value;
    if (_controller.duration == Duration.zero) {
      _displayed.value = widget.visuals;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _displayed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _PlayerPalette(
      displayed: _displayed,
      child: ValueListenableBuilder<EchoMediaVisuals>(
        valueListenable: _displayed,
        child: widget.child,
        builder: (context, visuals, child) {
          final themed = EchoMediaColorScope(
            visuals: visuals,
            role: widget.role,
            child: child!,
          );
          if (widget.role != EchoMediaSurfaceRole.stage) return themed;
          final lightInk = visuals.foreground.computeLuminance() > 0.5;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: lightInk
                  ? Brightness.light
                  : Brightness.dark,
              statusBarBrightness: lightInk
                  ? Brightness.dark
                  : Brightness.light,
              systemNavigationBarColor: visuals.stageBottom,
              systemNavigationBarDividerColor: Colors.transparent,
              systemNavigationBarIconBrightness: lightInk
                  ? Brightness.light
                  : Brightness.dark,
            ),
            child: themed,
          );
        },
      ),
    );
  }
}

class _PlayerPalette extends InheritedWidget {
  const _PlayerPalette({required this.displayed, required super.child});
  final ValueListenable<EchoMediaVisuals> displayed;
  @override
  bool updateShouldNotify(_PlayerPalette oldWidget) =>
      oldWidget.displayed != displayed;
}
