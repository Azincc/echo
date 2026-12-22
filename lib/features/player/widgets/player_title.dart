import 'dart:async';

import 'package:flutter/material.dart';
import 'package:marquee/marquee.dart';

import '../../../core/design/echo_design.dart';

/// A single-line title that also exposes its text and style to the Hero flight.
class PlayerTitle extends Text {
  const PlayerTitle(
    super.data, {
    super.key,
    required super.style,
    super.textAlign,
  }) : super(maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis);

  @override
  Widget build(BuildContext context) {
    final stillTitle = super.build(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final direction = Directionality.of(context);
        final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
        final painter = TextPainter(
          text: TextSpan(text: data, style: effectiveStyle),
          textDirection: direction,
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: 1,
        )..layout();
        final overflows = painter.width > constraints.maxWidth;
        final height = painter.height;
        painter.dispose();
        if (!overflows) return stillTitle;
        if (context.echoReduceMotion || !TickerMode.valuesOf(context).enabled) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            primary: false,
            child: stillTitle,
          );
        }
        return SizedBox(
          width: constraints.maxWidth,
          height: height,
          child: Semantics(
            label: data,
            excludeSemantics: true,
            child: _ScrollingTitle(
              key: ValueKey(data),
              title: data!,
              style: effectiveStyle,
            ),
          ),
        );
      },
    );
  }
}

class _ScrollingTitle extends StatefulWidget {
  const _ScrollingTitle({super.key, required this.title, required this.style});

  final String title;
  final TextStyle style;

  @override
  State<_ScrollingTitle> createState() => _ScrollingTitleState();
}

class _ScrollingTitleState extends State<_ScrollingTitle> {
  late final Timer _delay;
  bool _scroll = false;

  @override
  void initState() {
    super.initState();
    _delay = Timer(
      const Duration(seconds: 2),
      () => setState(() => _scroll = true),
    );
  }

  @override
  void dispose() {
    _delay.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_scroll) {
      return _FadeEdges(
        leading: false,
        child: Text(
          widget.title,
          style: widget.style,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.clip,
        ),
      );
    }
    return _FadeEdges(
      child: Marquee(
        text: widget.title,
        style: widget.style,
        textDirection: Directionality.of(context),
        velocity: 22,
        blankSpace: context.echoSpacing.xl,
        numberOfRounds: 1,
        onDone: () {
          if (mounted) setState(() => _scroll = false);
        },
      ),
    );
  }
}

class _FadeEdges extends StatelessWidget {
  const _FadeEdges({required this.child, this.leading = true});
  final Widget child;
  final bool leading;

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) {
        final edge = (15 / bounds.width).clamp(0.0, .18);
        return LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          colors: [
            leading ? Colors.transparent : Colors.white,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0, edge, 1 - edge, 1],
        ).createShader(bounds, textDirection: direction);
      },
      child: child,
    );
  }
}
