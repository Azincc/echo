import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../echo_haptics.dart';
import 'echo_glass.dart';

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
            EchoButtonVariant.primary => colors.primaryFill,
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
            EchoButtonVariant.primary => colors.onPrimaryFill,
            EchoButtonVariant.secondary => colors.ink,
            EchoButtonVariant.ghost => colors.ink,
            EchoButtonVariant.destructive => colors.onError,
          }
        : colors.onDisabled;
    final horizontalPadding = variant == EchoButtonVariant.ghost
        ? context.echoSpacing.sm
        : 20.0;

    final radius = variant == EchoButtonVariant.ghost && !pill
        ? context.echoRadii.control
        : context.echoRadii.pill;
    final content = Padding(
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
            if (constraints.hasBoundedWidth) Flexible(child: text) else text,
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
    );
    final title = semanticLabel ?? label;
    final size = Size(
      expand ? double.infinity : context.echoInteraction.minimumTouchTarget,
      context.echoInteraction.buttonHeight,
    );
    final quality = EchoGlass.qualityOf(context);
    if (quality != null &&
        enabled &&
        variant != EchoButtonVariant.ghost &&
        !MediaQuery.accessibleNavigationOf(context)) {
      // The canvas or sheet already supplies the background. Vibrancy keeps
      // the spring, specular edge and glow without reading it a second time.
      final primary = variant == EchoButtonVariant.primary;
      final secondary = variant == EchoButtonVariant.secondary;
      final staticGlass = quality == GlassQuality.minimal;
      final glassAlpha = staticGlass
          ? .94
          : secondary
          ? .58
          : primary
          ? colors.primaryGlassAlpha
          : .84;
      final settings = EchoGlass.material(background, quality: quality)
          .copyWith(
            bodyMode: GlassBodyMode.clear,
            glassColor: background.withValues(alpha: glassAlpha),
          );
      return InheritedLiquidGlass(
        settings: settings,
        quality: quality,
        avoidsRefraction: true,
        child: GlassButton.custom(
          quality: quality,
          label: title,
          onTap: () {
            if (enableHaptics) EchoHaptics.play(context, EchoHaptic.control);
            onPressed!();
          },
          settings: settings,
          useOwnLayer: false,
          shape: LiquidRoundedRectangle(borderRadius: size.height / 2),
          interactionScale: staticGlass ? 1.0 : 1.035,
          stretch: staticGlass ? 0.0 : .23,
          width: expand ? double.infinity : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: size.height,
              minHeight: size.height,
            ),
            child: content,
          ),
        ),
      );
    }
    return EchoPressable(
      semanticLabel: title,
      onPressed: onPressed,
      minimumSize: size,
      borderRadius: radius,
      enableHaptics: enableHaptics,
      scaleOnPress: true,
      decoration: BoxDecoration(
        color: background,
        border: variant == EchoButtonVariant.secondary
            ? Border.all(
                color: MediaQuery.highContrastOf(context)
                    ? colors.controlBoundary
                    : colors.divider,
              )
            : null,
      ),
      child: content,
    );
  }
}
