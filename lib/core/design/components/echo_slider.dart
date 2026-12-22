import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../echo_context.dart';
import '../echo_haptics.dart';

class EchoSlider extends StatelessWidget {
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

  double _progress(double candidate) =>
      ((candidate - min) / (max - min)).clamp(0.0, 1.0).toDouble();

  @override
  Widget build(BuildContext context) {
    final step = (max - min) / 20;
    final progress = _progress(value);
    final secondaryProgress = secondaryValue == null
        ? 0.0
        : _progress(secondaryValue!);
    final enabled = onChanged != null;

    final increased = (value + step).clamp(min, max);
    final decreased = (value - step).clamp(min, max);
    String format(double next) =>
        semanticValueFormatter?.call(next) ?? next.toStringAsFixed(0);
    void commit(double next) {
      onChangeStart?.call(value);
      onChanged!(next);
      onChangeEnd?.call(next);
    }

    void increase() {
      if (increased != value) commit(increased);
    }

    void decrease() {
      if (decreased != value) commit(decreased);
    }

    final slider = Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      label: semanticLabel,
      value: semanticValue ?? format(value),
      increasedValue: enabled && increased != value ? format(increased) : null,
      decreasedValue: enabled && decreased != value ? format(decreased) : null,
      onIncrease: enabled && increased != value ? increase : null,
      onDecrease: enabled && decreased != value ? decrease : null,
      child: Focus(
        canRequestFocus: enabled,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const thumbSize = 22.0;
            final width = constraints.maxWidth;
            final travel = (width - thumbSize)
                .clamp(0.0, double.infinity)
                .toDouble();
            final thumbStart = travel * progress;
            final colors = context.echoColors;
            final focused = Focus.of(context).hasPrimaryFocus;
            final resolvedActive = activeColor ?? colors.accent;
            final resolvedSecondary =
                secondaryColor ?? resolvedActive.withValues(alpha: 0.42);
            final resolvedInactive = inactiveColor ?? colors.controlBoundary;
            final resolvedThumb = thumbColor ?? colors.ink;

            double valueAt(double dx) {
              if (travel == 0) return value;
              final direction = Directionality.of(context);
              final local = direction == TextDirection.rtl ? width - dx : dx;
              final nextProgress = ((local - thumbSize / 2) / travel)
                  .clamp(0.0, 1.0)
                  .toDouble();
              return min + (max - min) * nextProgress;
            }

            return GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onTapUp: enabled
                  ? (details) {
                      EchoHaptics.play(context, EchoHaptic.selection);
                      commit(valueAt(details.localPosition.dx));
                    }
                  : null,
              onHorizontalDragStart: enabled
                  ? (details) {
                      EchoHaptics.play(context, EchoHaptic.selection);
                      onChangeStart?.call(value);
                      onChanged!(valueAt(details.localPosition.dx));
                    }
                  : null,
              onHorizontalDragUpdate: enabled
                  ? (details) => onChanged!(valueAt(details.localPosition.dx))
                  : null,
              onHorizontalDragEnd: enabled
                  ? (details) =>
                        onChangeEnd?.call(valueAt(details.localPosition.dx))
                  : null,
              onHorizontalDragCancel: enabled ? onChangeCancel : null,
              child: SizedBox(
                height: context.echoInteraction.minimumTouchTarget,
                child: Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: <Widget>[
                    PositionedDirectional(
                      start: thumbSize / 2,
                      end: thumbSize / 2,
                      child: ClipRRect(
                        borderRadius: context.echoRadii.pill,
                        child: SizedBox(
                          height: 4,
                          child: Stack(
                            fit: StackFit.expand,
                            children: <Widget>[
                              ColoredBox(color: resolvedInactive),
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: FractionallySizedBox(
                                  widthFactor: secondaryProgress,
                                  heightFactor: 1,
                                  child: ColoredBox(color: resolvedSecondary),
                                ),
                              ),
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: FractionallySizedBox(
                                  widthFactor: progress,
                                  heightFactor: 1,
                                  child: ColoredBox(color: resolvedActive),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      start: thumbStart,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: enabled ? resolvedThumb : colors.onDisabled,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: focused ? colors.accent : colors.surface,
                            width: 3,
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: colors.scrim.withValues(alpha: 0.22),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const SizedBox.square(dimension: thumbSize),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    if (!enabled) return slider;
    final rtl = Directionality.of(context) == TextDirection.rtl;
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
}
