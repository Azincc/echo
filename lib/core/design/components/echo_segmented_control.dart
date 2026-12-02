import 'package:flutter/material.dart';

import '../echo_context.dart';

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
    final colors = context.echoColors;
    final radius = context.echoRadii.pill;
    return Material(
      color: colors.raised,
      borderRadius: radius,
      child: TabBar(
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorAnimation: TabIndicatorAnimation.linear,
        indicator: BoxDecoration(
          color: colors.accent.withValues(alpha: 0.14),
          borderRadius: radius,
        ),
        splashBorderRadius: radius,
        indicatorWeight: 0,
        dividerHeight: 0,
        labelColor: colors.accent,
        unselectedLabelColor: colors.muted,
        labelStyle: context.echoTypography.label,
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
