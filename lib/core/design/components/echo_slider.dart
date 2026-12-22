import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../echo_context.dart';
import '../echo_haptics.dart';

class EchoSlider extends StatefulWidget {
  const EchoSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.semanticLabel,
    this.semanticValue,
    this.semanticValueFormatter,
    this.secondaryValue,
    this.onChangeStart,
    this.onChangeEnd,
    this.onChangeCancel,
    this.activeColor,
    this.secondaryColor,
    this.inactiveColor,
    this.thumbColor,
  }) : assert(max > min);

  final double value;
  final double min;
  final double max;
  final ValueChanged<double>? onChanged;
  final String semanticLabel;
  final String? semanticValue;
  final String Function(double)? semanticValueFormatter;
  final double? secondaryValue;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final VoidCallback? onChangeCancel;
  final Color? activeColor;
  final Color? secondaryColor;
  final Color? inactiveColor;
  final Color? thumbColor;

  @override
  State<EchoSlider> createState() => _EchoSliderState();
}

class _EchoSliderState extends State<EchoSlider> {
  static const double _thumbWidth = 28;
  bool _dragging = false;

  @override
  void didUpdateWidget(EchoSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onChanged == null) _dragging = false;
  }

  double _progress(double value) =>
      ((value - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0);

  void _commit(double value) {
    if (widget.onChanged == null || _dragging) return;
    EchoHaptics.play(context, EchoHaptic.selection);
    widget.onChangeStart?.call(widget.value);
    widget.onChanged!(value);
    widget.onChangeEnd?.call(value);
  }

  void _cancel() {
    if (!_dragging) return;
    setState(() => _dragging = false);
    widget.onChangeCancel?.call();
  }

  @override
  Widget build(BuildContext context) {
    final step = (widget.max - widget.min) / 20;
    final value = widget.value;
    final enabled = widget.onChanged != null;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final increased = (value + step).clamp(widget.min, widget.max);
    final decreased = (value - step).clamp(widget.min, widget.max);
    String format(double next) =>
        widget.semanticValueFormatter?.call(next) ?? next.toStringAsFixed(0);
    void increase() {
      if (increased != value) _commit(increased);
    }

    void decrease() {
      if (decreased != value) _commit(decreased);
    }

    final slider = Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      label: widget.semanticLabel,
      value: widget.semanticValue ?? format(value),
      increasedValue: enabled && increased != value ? format(increased) : null,
      decreasedValue: enabled && decreased != value ? format(decreased) : null,
      onIncrease: enabled && increased != value ? increase : null,
      onDecrease: enabled && decreased != value ? decrease : null,
      child: Focus(
        canRequestFocus: enabled,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            // Keep the thumb centre and value mapping fixed as the track grows.
            final travel = (width - _thumbWidth).clamp(0.0, width);
            double valueAt(double dx) {
              if (travel == 0) return value;
              final local = rtl ? width - dx : dx;
              final progress = ((local - _thumbWidth / 2) / travel).clamp(
                0.0,
                1.0,
              );
              return widget.min + (widget.max - widget.min) * progress;
            }

            return GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTapUp: enabled
                  ? (d) => _commit(valueAt(d.localPosition.dx))
                  : null,
              onHorizontalDragStart: enabled
                  ? (d) {
                      setState(() => _dragging = true);
                      EchoHaptics.play(context, EchoHaptic.selection);
                      widget.onChangeStart?.call(value);
                      widget.onChanged!(valueAt(d.localPosition.dx));
                    }
                  : null,
              onHorizontalDragUpdate: enabled
                  ? (d) {
                      if (!_dragging) return;
                      widget.onChanged!(valueAt(d.localPosition.dx));
                    }
                  : null,
              onHorizontalDragEnd: enabled
                  ? (d) {
                      if (!_dragging) return;
                      setState(() => _dragging = false);
                      widget.onChangeEnd?.call(valueAt(d.localPosition.dx));
                    }
                  : null,
              onHorizontalDragCancel: enabled ? _cancel : null,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerCancel: (_) => _cancel(),
                child: SizedBox(
                  height: context.echoInteraction.minimumTouchTarget,
                  child: _track(
                    context,
                    enabled,
                    travel,
                    Focus.of(context).hasPrimaryFocus,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    if (!enabled) return slider;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): rtl
            ? decrease
            : increase,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): rtl
            ? increase
            : decrease,
        const SingleActivator(LogicalKeyboardKey.arrowUp): increase,
        const SingleActivator(LogicalKeyboardKey.arrowDown): decrease,
      },
      child: slider,
    );
  }

  Widget _track(
    BuildContext context,
    bool enabled,
    double travel,
    bool focused,
  ) {
    final colors = context.echoColors;
    final motion = context.echoMotion;
    final radius = context.echoRadii.pill;
    final contrast = MediaQuery.highContrastOf(context);
    final progress = _progress(widget.value);
    final active = enabled
        ? widget.activeColor ?? colors.accent
        : colors.onDisabled;
    final inactive =
        widget.inactiveColor ??
        (contrast ? colors.controlBoundary : colors.ink.withValues(alpha: .18));
    final thumb = enabled ? widget.thumbColor ?? colors.ink : colors.onDisabled;
    Widget fill(double fraction, Color color) => Align(
      alignment: AlignmentDirectional.centerStart,
      child: FractionallySizedBox(
        widthFactor: fraction,
        heightFactor: 1,
        child: ColoredBox(color: color),
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _dragging ? 1 : 0),
      duration: motion.resolve(context, motion.feedback),
      curve: motion.easeOut,
      builder: (context, amount, _) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          Center(
            child: ClipRRect(
              borderRadius: radius,
              child: SizedBox(
                key: const ValueKey('echo-slider-track'),
                width: travel,
                height: 5 + amount * 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: inactive),
                    if (widget.secondaryValue case final buffered?)
                      fill(
                        _progress(buffered),
                        widget.secondaryColor ?? active.withValues(alpha: .42),
                      ),
                    fill(progress, active),
                  ],
                ),
              ),
            ),
          ),
          PositionedDirectional(
            start: travel * progress,
            width: _thumbWidth,
            child: Center(
              child: Container(
                width: 24 + 4 * amount,
                height: 18 + 4 * amount,
                decoration: BoxDecoration(
                  color: thumb,
                  borderRadius: radius,
                  border: focused || contrast
                      ? Border.all(
                          color: focused ? colors.accent : colors.surface,
                          width: 2,
                        )
                      : null,
                  boxShadow: enabled && !contrast
                      ? [
                          BoxShadow(
                            color: colors.scrim.withValues(
                              alpha: .16 + .08 * amount,
                            ),
                            blurRadius: 4 + 4 * amount,
                            offset: Offset(0, 1 + amount),
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
