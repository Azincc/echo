import 'package:flutter/material.dart';

import '../echo_context.dart';
import '../echo_haptics.dart';
import 'echo_segments.dart';
import 'echo_glass.dart';

/// Equal-width tabs whose pill follows the enclosing [DefaultTabController].
class EchoSegmentedControl extends StatelessWidget {
  const EchoSegmentedControl({
    super.key,
    required this.labels,
    this.semanticLabels,
  });

  final List<String> labels;
  final List<String>? semanticLabels;

  @override
  Widget build(BuildContext context) {
    assert(labels.isNotEmpty);
    assert(semanticLabels == null || semanticLabels!.length == labels.length);
    final tabs = DefaultTabController.of(context);
    return ListenableBuilder(
      listenable: tabs,
      builder: (context, _) {
        final selected = tabs.index;
        if (labels.length > 1 && EchoSegments.glassQualityOf(context) != null) {
          return EchoSegments(
            labels: labels,
            semanticLabels: semanticLabels,
            selected: selected,
            onSelected: (index) {
              if (index == tabs.index) return;
              EchoHaptics.play(context, EchoHaptic.selection);
              tabs.animateTo(
                index,
                duration: context.echoMotion.resolve(
                  context,
                  context.echoMotion.state,
                ),
                curve: context.echoMotion.easeOut,
              );
            },
          );
        }
        return _buildTabs(context, selected);
      },
    );
  }

  Widget _buildTabs(BuildContext context, int selected) {
    final colors = context.echoColors;
    final radius = context.echoRadii.pill;
    return Material(
      color: colors.raised,
      borderRadius: radius,
      child: TabBar(
        // TabBar changes the controller before invoking onTap. Compare with
        // the rendered selection so a re-tap or a programmatic change is quiet.
        enableFeedback: false,
        onTap: (index) {
          if (index != selected) {
            EchoHaptics.play(context, EchoHaptic.selection);
          }
        },
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorAnimation: TabIndicatorAnimation.linear,
        indicator: BoxDecoration(
          color: EchoGlass.selectionFill(context),
          boxShadow: EchoGlass.selectionShadow(context),
          borderRadius: radius,
        ),
        splashBorderRadius: radius,
        indicatorWeight: 0,
        dividerHeight: 0,
        labelColor: context.echoColors.ink,
        unselectedLabelColor: colors.muted,
        labelStyle: context.echoTypography.label.copyWith(
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: context.echoTypography.label,
        labelPadding: EdgeInsets.symmetric(horizontal: context.echoSpacing.xs),
        tabs: [
          for (var i = 0; i < labels.length; i++)
            Tab(
              height: context.echoInteraction.minimumTouchTarget,
              child: Text(labels[i], semanticsLabel: semanticLabels?[i]),
            ),
        ],
      ),
    );
  }
}
