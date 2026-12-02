import 'package:flutter/material.dart';

import '../echo_context.dart';

class EchoProgressBar extends StatefulWidget {
  const EchoProgressBar({
    super.key,
    required this.value,
    this.color,
    this.trackColor,
    this.height = 4,
    this.animate = true,
    this.semanticLabel,
  });

  final double value;
  final Color? color;
  final Color? trackColor;
  final double height;
  final bool animate;
  final String? semanticLabel;

  double get _fraction => value.isFinite ? value.clamp(0.0, 1.0) : 0.0;

  @override
  State<EchoProgressBar> createState() => _EchoProgressBarState();
}

class _EchoProgressBarState extends State<EchoProgressBar> {
  bool _jumpedBack = false;

  @override
  void didUpdateWidget(EchoProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget._fraction != widget._fraction) {
      _jumpedBack = oldWidget._fraction - widget._fraction > 0.5;
    }
  }

  @override
  Widget build(BuildContext context) {
    final normalized = widget._fraction;
    final colors = context.echoColors;
    final motion = context.echoMotion;
    final radius = BorderRadius.circular(widget.height / 2);
    final percent = (normalized * 100).round();
    final fill = ColoredBox(color: widget.color ?? colors.accent);

    return Semantics(
      label: widget.semanticLabel,
      value: '$percent%',
      child: ExcludeSemantics(
        child: ClipRRect(
          borderRadius: radius,
          child: ColoredBox(
            color: widget.trackColor ?? colors.divider,
            child: SizedBox(
              height: widget.height,
              width: double.infinity,
              child: widget.animate
                  ? AnimatedFractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: normalized,
                      heightFactor: 1,
                      duration: _jumpedBack
                          ? Duration.zero
                          : motion.resolve(context, motion.state),
                      curve: motion.easeOut,
                      child: fill,
                    )
                  : FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: normalized,
                      heightFactor: 1,
                      child: fill,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
