import 'package:flutter/material.dart';

import '../core/design/echo_design.dart';

/// A short, non-scrolling shelf. Let each row grow with its longest caption
/// instead of forcing the text into a fixed grid aspect ratio.
class CoverGrid extends StatelessWidget {
  const CoverGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = context.echoSpacing.sm;
        final minWidth = MediaQuery.textScalerOf(context).scale(1) > 1.3
            ? 208
            : 130;
        final columns = ((constraints.maxWidth + gap) / (minWidth + gap))
            .floor()
            .clamp(1, 8);
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}
