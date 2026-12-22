import 'package:echoes/core/design/echo_design.dart';
import 'package:flutter/widgets.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Flutter's test renderer reports no Impeller support and the static probe
/// settles on minimal. Pin the lightweight path for tests exercising glass.
class StandardGlassHost extends StatelessWidget {
  const StandardGlassHost({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => EchoGlassHost(
    child: GlassAdaptiveScope(
      minQuality: GlassQuality.standard,
      maxQuality: GlassQuality.standard,
      initialQuality: GlassQuality.standard,
      child: child,
    ),
  );
}
