import 'package:flutter/material.dart';

import '../echo_context.dart';
import '../echo_haptics.dart';
import 'echo_segments.dart';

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
    assert(tabs.length == labels.length);
    return ListenableBuilder(
      listenable: tabs,
      builder: (context, _) => EchoSegments(
        labels: labels,
        semanticLabels: semanticLabels,
        selected: tabs.index,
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
      ),
    );
  }
}
