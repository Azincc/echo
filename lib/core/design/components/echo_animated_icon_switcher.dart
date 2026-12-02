import 'package:flutter/material.dart';

import '../echo_context.dart';

/// Switches the glyph inside a stable, independently labelled touch target.
class EchoAnimatedIconSwitcher extends StatelessWidget {
  const EchoAnimatedIconSwitcher.playback(this.icon, {super.key})
    : _favorite = false;

  const EchoAnimatedIconSwitcher.favorite(this.icon, {super.key})
    : _favorite = true;

  final Icon icon;
  final bool _favorite;

  @override
  Widget build(BuildContext context) {
    final duration = context.echoMotion.resolve(
      context,
      _favorite ? context.echoMotion.state : const Duration(milliseconds: 140),
    );
    if (duration == Duration.zero) return icon;
    return AnimatedSwitcher(
      duration: duration,
      transitionBuilder: _favorite ? _bounce : _rotate,
      child: KeyedSubtree(key: ValueKey(icon.icon), child: icon),
    );
  }

  static Widget _rotate(Widget child, Animation<double> animation) {
    final eased = animation.drive(CurveTween(curve: Curves.easeOut));
    return FadeTransition(
      opacity: eased,
      child: RotationTransition(
        turns: eased.drive(Tween<double>(begin: -0.04, end: 0)),
        child: ScaleTransition(
          scale: eased.drive(Tween<double>(begin: 0.82, end: 1)),
          child: child,
        ),
      ),
    );
  }

  static Widget _bounce(Widget child, Animation<double> animation) {
    return FadeTransition(
      opacity: animation,
      child: ScaleTransition(
        scale: animation
            .drive(CurveTween(curve: Curves.easeOutBack))
            .drive(Tween<double>(begin: 0.62, end: 1)),
        child: child,
      ),
    );
  }
}
