import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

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
  Brightness? _brightness;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = context.echoMotion;
    _curve = motion.sceneCurve;
    _controller.duration = MediaQuery.highContrastOf(context)
        ? Duration.zero
        : motion.resolve(context, motion.scene);
    final brightness = Theme.of(context).brightness;
    if (_brightness != brightness || _controller.duration == Duration.zero) {
      _settle();
    }
    _brightness = brightness;
  }

  void _settle() {
    _controller.stop();
    _displayed.value = widget.visuals;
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
    if (widget.visuals == oldWidget.visuals && widget.role == oldWidget.role) {
      return;
    }
    if (widget.role == EchoMediaSurfaceRole.panel ||
        widget.role != oldWidget.role ||
        _controller.duration == Duration.zero) {
      _settle();
      return;
    }
    _begin = _displayed.value;
    _controller.forward(from: 0);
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
      // Only the backdrop and Hero flights sample intermediate colours.
      // Text, controls and sheets resolve their tokens once per palette.
      child: EchoMediaColorScope(
        visuals: widget.visuals,
        role: widget.role,
        child: widget.child,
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
