import 'package:flutter/material.dart';

import '../echo_context.dart';
import '../echo_haptics.dart';
import 'echo_button.dart';
import 'echo_glass.dart';
import 'echo_icon.dart';
import 'echo_pressable.dart';

/// Icon hit targets are always circular. Only a standalone chrome action
/// requests its own glass layer. Rows and shared capsules stay unshaded.
class EchoIconButton extends StatelessWidget {
  const EchoIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.foregroundColor,
    this.backgroundColor,
    this.iconSize = 22,
    this.iconBuilder,
    this.enableHaptics = false,
    this.glass = false,
    this.embedded = false,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;
  final Color? foregroundColor;
  final Color? backgroundColor;
  final double iconSize;
  final Widget Function(Icon icon)? iconBuilder;
  final bool enableHaptics;
  final bool glass;

  /// Add stretch and glow without sampling another backdrop.
  final bool embedded;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final enabled = onPressed != null;
    final foreground = enabled
        ? foregroundColor ?? (selected ? colors.accent : colors.ink)
        : colors.onDisabled;
    final group = context
        .dependOnInheritedWidgetOfExactType<_HeaderIconStyle>();
    final background =
        backgroundColor ??
        (selected
            ? colors.selectionFill
            : enabled || group != null
            ? Colors.transparent
            : colors.raised.withValues(alpha: 0.7));

    if (group?.standalone ??
        (glass || (embedded && EchoGlass.qualityOf(context) != null))) {
      return EchoGlassOrb(
        embedded: embedded && group == null,
        label: label,
        icon: icon,
        iconSize: iconSize,
        selected: selected,
        onPressed: onPressed,
        autofocus: autofocus,
        foreground: foreground,
        fill: embedded && group == null && selected
            ? background
            : backgroundColor,
        iconBuilder: iconBuilder,
        haptic: enableHaptics ? EchoHaptic.control : null,
      );
    }
    final glyph = EchoIcon(icon, size: iconSize, color: foreground);
    final radius = context.echoRadii.pill;
    return EchoPressable(
      semanticLabel: label,
      selected: selected,
      onPressed: onPressed,
      minimumSize: context.echoInteraction.minimumTouchSize,
      borderRadius: radius,
      enableHaptics: enableHaptics,
      scaleOnPress: true,
      autofocus: autofocus,
      decoration: BoxDecoration(
        color: background,
        boxShadow:
            backgroundColor != null &&
                backgroundColor == EchoGlass.selectionFill(context)
            ? EchoGlass.selectionShadow(context)
            : null,
      ),
      child: SizedBox.square(
        dimension: context.echoInteraction.minimumTouchTarget,
        child: Center(child: iconBuilder?.call(glyph) ?? glyph),
      ),
    );
  }
}

/// Header actions share a single material, including buttons built below
/// Builder or Consumer (for example the pin action on artist pages).
class EchoHeaderActions extends StatelessWidget {
  const EchoHeaderActions({super.key, required this.actions});

  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    final standalone = actions.length == 1 && actions.single is! EchoButton;
    final gap = context.echoSpacing.xxs;
    return _HeaderIconStyle(
      standalone: standalone,
      child: standalone
          ? actions.single
          : EchoGlassSurface(
              interactive: true,
              color: context.echoColors.surface,
              radius: context.echoInteraction.minimumTouchTarget / 2,
              clip: true,
              child: Wrap(
                spacing: gap,
                runSpacing: gap,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
            ),
    );
  }
}

class _HeaderIconStyle extends InheritedWidget {
  const _HeaderIconStyle({required this.standalone, required super.child});

  final bool standalone;

  @override
  bool updateShouldNotify(_HeaderIconStyle oldWidget) =>
      standalone != oldWidget.standalone;
}
