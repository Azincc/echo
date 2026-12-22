import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/design/echo_context.dart';

/// Three bars painted independently of the rest of the current song row.
class PlayingIndicator extends StatefulWidget {
  const PlayingIndicator({
    super.key,
    required this.isPlaying,
    required this.size,
    required this.color,
  });

  final bool isPlaying;
  final double size;
  final Color color;

  @override
  State<PlayingIndicator> createState() => _PlayingIndicatorState();
}

class _PlayingIndicatorState extends State<PlayingIndicator>
    with TickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1680),
  );
  late final _level = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status == AnimationStatus.dismissed) _phase.stop();
    });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPlayback();
  }

  @override
  void didUpdateWidget(PlayingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) _syncPlayback();
  }

  void _syncPlayback() {
    final motion = context.echoMotion;
    _level.duration = motion.resolve(context, motion.feedback);
    if (_level.duration == Duration.zero ||
        !TickerMode.valuesOf(context).enabled) {
      _phase.stop();
      _level.value = widget.isPlaying ? 1 : 0;
    } else if (widget.isPlaying) {
      if (!_phase.isAnimating) _phase.repeat();
      _level.forward();
    } else {
      _level.reverse();
    }
  }

  @override
  void dispose() {
    _level.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.square(widget.size),
      painter: _BarsPainter(_phase, _level, widget.color),
    ),
  );
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.phase, this.level, this.color)
    : super(repaint: Listenable.merge([phase, level]));

  final Animation<double> phase;
  final Animation<double> level;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * 0.17;
    final bottom = size.height * 0.88;
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final x = size.width * (0.22 + 0.28 * i);
      final wave = math.sin(
        phase.value * 2 * math.pi * (i == 1 ? 2 : 1) + i * 2,
      );
      final height = size.height * (0.12 + level.value * (0.36 + 0.32 * wave));
      canvas.drawLine(Offset(x, bottom), Offset(x, bottom - height), paint);
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.color != color || old.level != level || old.phase != phase;
}
