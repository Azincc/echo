import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../echo_context.dart';
import 'echo_glass.dart';
import 'echo_pressable.dart';

/// A short, mutually exclusive choice. The caller supplies the feedback since
/// selecting a haptic preference must use the new level, not the outgoing one.
class EchoSegments extends StatefulWidget {
  const EchoSegments({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.semanticLabels,
  }) : assert(labels.length > 0),
       assert(selected >= 0 && selected < labels.length),
       assert(semanticLabels == null || semanticLabels.length == labels.length);

  final List<String> labels;
  final List<String>? semanticLabels;
  final int selected;
  final ValueChanged<int> onSelected;

  static GlassQuality? glassQualityOf(BuildContext context) {
    if (MediaQuery.accessibleNavigationOf(context) ||
        MediaQuery.textScalerOf(context).scale(1) > 1.3) {
      return null;
    }
    return EchoGlass.qualityOf(context);
  }

  @override
  State<EchoSegments> createState() => _EchoSegmentsState();
}

class _EchoSegmentsState extends State<EchoSegments> {
  // A glass gesture may report an index on press and again on release.
  // Keep the last request across parent rebuilds until the value catches up.
  late int _reported = widget.selected;

  @override
  void didUpdateWidget(EchoSegments oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected ||
        !listEquals(oldWidget.labels, widget.labels)) {
      _reported = widget.selected;
    }
  }

  void _select(int index) {
    if (index == _reported) return;
    _reported = index;
    widget.onSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final labels = widget.labels;
    final selected = widget.selected;
    final colors = context.echoColors;
    final type = context.echoTypography.label.copyWith(
      fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
    );
    final active = type.copyWith(
      color: context.echoColors.ink,
      fontWeight: FontWeight.w700,
    );
    final idle = type.copyWith(
      color: colors.muted,
      fontWeight: FontWeight.w500,
    );
    final selection = EchoGlass.selectionFill(context);
    final quality = EchoSegments.glassQualityOf(context);
    final height = context.echoInteraction.minimumTouchTarget;
    final radius = height / 2;
    final names = widget.semanticLabels ?? labels;
    if (quality != null && labels.length > 1) {
      return EchoGlassSurface(
        color: colors.surface,
        radius: radius,
        child: GlassSegmentedControl(
          segments: [
            for (var i = 0; i < labels.length; i++)
              GlassSegment(label: labels[i], semanticLabel: names[i]),
          ],
          selectedIndex: selected,
          onSegmentSelected: _select,
          height: height,
          padding: const EdgeInsets.all(4),
          borderRadius: radius,
          quality: quality,
          useOwnLayer: false,
          settings: EchoGlass.material(colors.surface, quality: quality),
          interactionBehavior: quality == GlassQuality.minimal
              ? GlassInteractionBehavior.none
              : GlassInteractionBehavior.full,
          backgroundColor: Colors.transparent,
          indicatorColor: selection,
          indicatorShadow: EchoGlass.selectionShadow(context),
          indicatorExpansion: const EdgeInsets.symmetric(
            horizontal: 3,
            vertical: 2,
          ),
          selectedTextStyle: active,
          unselectedTextStyle: idle,
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.raised,
        borderRadius: context.echoRadii.pill,
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: context.echoMotion.resolve(
                context,
                context.echoMotion.state,
              ),
              curve: context.echoMotion.easeOut,
              alignment: AlignmentDirectional(
                labels.length == 1 ? 0 : 2 * selected / (labels.length - 1) - 1,
                0,
              ),
              child: FractionallySizedBox(
                widthFactor: 1 / labels.length,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selection,
                    boxShadow: EchoGlass.selectionShadow(context),
                    borderRadius: context.echoRadii.pill,
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: EchoPressable(
                    semanticLabel: names[i],
                    selected: selected == i,
                    onPressed: () => _select(i),
                    borderRadius: context.echoRadii.pill,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: context.echoSpacing.xxs,
                      ),
                      child: Center(
                        heightFactor: 1,
                        child: Text(
                          labels[i],
                          textAlign: TextAlign.center,
                          style: selected == i ? active : idle,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
