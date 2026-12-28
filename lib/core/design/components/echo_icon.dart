import 'package:flutter/material.dart';

import '../../theme/app_icons.dart';
import '../echo_context.dart';

/// Centers the visible glyph without translating its button or hit target.
/// Keep the correction inside the icon so a cross-fading pause symbol or a
/// replacement loading indicator never inherits the play triangle's offset.
class EchoIcon extends Icon {
  const EchoIcon(super.icon, {super.key, required double size, super.color})
    : super(size: size);

  @override
  Widget build(BuildContext context) {
    final glyph = super.build(context);
    if ((icon == AppIcons.back ||
            icon == AppIcons.forward ||
            icon == AppIcons.restorePlayback) &&
        Directionality.of(context) == TextDirection.rtl) {
      return Transform.flip(flipX: true, child: glyph);
    }
    // Fractions of the Remix em. The triangle's ink center is 9.2% left
    // of the advance center. Paired outlines and fills share a baseline.
    final offset = switch (icon) {
      AppIcons.play => const Offset(.09, 0),
      AppIcons.previous => const Offset(-.016, 0),
      AppIcons.next => const Offset(.016, 0),
      AppIcons.heart ||
      AppIcons.heartOutline ||
      AppIcons.lyrics ||
      AppIcons.lyricsFilled => const Offset(0, .04),
      _ => Offset.zero,
    };
    if (offset == Offset.zero) return glyph;
    return Transform.translate(
      offset: offset * size!,
      transformHitTests: false,
      child: glyph,
    );
  }
}

class EchoSpinningIcon extends StatefulWidget {
  const EchoSpinningIcon({
    super.key,
    this.icon = AppIcons.refresh,
    this.size = 20,
    this.color,
  });

  final IconData icon;
  final double size;
  final Color? color;

  @override
  State<EchoSpinningIcon> createState() => _EchoSpinningIconState();
}

class _EchoSpinningIconState extends State<EchoSpinningIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.echoReduceMotion) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(
      widget.icon,
      size: widget.size,
      color: widget.color ?? context.echoColors.accent,
    );
    if (context.echoReduceMotion) return glyph;
    return RotationTransition(turns: _controller, child: glyph);
  }
}
