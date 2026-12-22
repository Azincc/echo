import 'package:flutter/material.dart';

import '../echo_context.dart';
import 'echo_icon.dart';
import 'echo_pressable.dart';

enum EchoButtonVariant { primary, secondary, ghost, destructive }

class EchoButton extends StatelessWidget {
  const EchoButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = EchoButtonVariant.primary,
    this.pill = false,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.enableHaptics = false,
    this.semanticLabel,
  });

  const EchoButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.enableHaptics = false,
    this.semanticLabel,
  }) : pill = true,
       variant = EchoButtonVariant.primary;

  const EchoButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.enableHaptics = false,
    this.semanticLabel,
  }) : pill = true,
       variant = EchoButtonVariant.secondary;

  const EchoButton.ghost({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.enableHaptics = false,
    this.semanticLabel,
    this.pill = false,
  }) : variant = EchoButtonVariant.ghost;

  const EchoButton.destructive({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.trailingIcon,
    this.expand = false,
    this.enableHaptics = false,
    this.semanticLabel,
  }) : pill = true,
       variant = EchoButtonVariant.destructive;

  final String label;
  final VoidCallback? onPressed;
  final EchoButtonVariant variant;
  final IconData? leadingIcon;
  final IconData? trailingIcon;

  /// Match the shared capsule when a ghost action sits inside one.
  final bool pill;
  final bool expand;
  final bool enableHaptics;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final enabled = onPressed != null;
    final background = enabled
        ? switch (variant) {
            EchoButtonVariant.primary => colors.accent,
            EchoButtonVariant.secondary => colors.raised,
            EchoButtonVariant.ghost => Colors.transparent,
            EchoButtonVariant.destructive => colors.error,
          }
        : switch (variant) {
            EchoButtonVariant.ghost => Colors.transparent,
            EchoButtonVariant.primary ||
            EchoButtonVariant.secondary ||
            EchoButtonVariant.destructive => colors.raised,
          };
    final foreground = enabled
        ? switch (variant) {
            EchoButtonVariant.primary => colors.onAccent,
            EchoButtonVariant.secondary => colors.ink,
            EchoButtonVariant.ghost => colors.ink,
            EchoButtonVariant.destructive => _foregroundOn(colors.error),
          }
        : colors.onDisabled;
    final horizontalPadding = variant == EchoButtonVariant.ghost
        ? context.echoSpacing.sm
        : 20.0;

    final radius = variant == EchoButtonVariant.ghost && !pill
        ? context.echoRadii.control
        : context.echoRadii.pill;
    Widget surface(Widget child) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: radius,
          border: variant == EchoButtonVariant.secondary
              ? Border.all(
                  color: MediaQuery.highContrastOf(context)
                      ? colors.controlBoundary
                      : colors.divider,
                )
              : null,
        ),
        child: child,
      );
    }

    return EchoPressable(
      semanticLabel: semanticLabel ?? label,
      onPressed: onPressed,
      minimumSize: Size(
        expand ? double.infinity : context.echoInteraction.minimumTouchTarget,
        context.echoInteraction.buttonHeight,
      ),
      borderRadius: radius,
      enableHaptics: enableHaptics,
      scaleOnPress: true,
      child: surface(
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: context.echoSpacing.sm,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final text = Text(
                label,
                textAlign: TextAlign.center,
                style: context.echoTypography.label.copyWith(color: foreground),
              );
              final children = <Widget>[
                if (leadingIcon != null) ...<Widget>[
                  EchoIcon(leadingIcon, size: 20, color: foreground),
                  SizedBox(width: context.echoSpacing.xs),
                ],
                if (constraints.hasBoundedWidth)
                  Flexible(child: text)
                else
                  text,
                if (trailingIcon != null) ...<Widget>[
                  SizedBox(width: context.echoSpacing.xs),
                  EchoIcon(trailingIcon, size: 20, color: foreground),
                ],
              ];
              return Row(
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: children,
              );
            },
          ),
        ),
      ),
    );
  }

  static Color _foregroundOn(Color background) {
    final whiteContrast = _contrastRatio(Colors.white, background);
    final blackContrast = _contrastRatio(Colors.black, background);
    return whiteContrast >= blackContrast ? Colors.white : Colors.black;
  }

  static double _contrastRatio(Color foreground, Color background) {
    final lighter =
        foreground.computeLuminance() >= background.computeLuminance()
        ? foreground.computeLuminance()
        : background.computeLuminance();
    final darker = foreground.computeLuminance() < background.computeLuminance()
        ? foreground.computeLuminance()
        : background.computeLuminance();
    return (lighter + 0.05) / (darker + 0.05);
  }
}
