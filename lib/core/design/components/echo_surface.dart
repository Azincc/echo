import 'package:flutter/material.dart';

import '../echo_context.dart';
import 'echo_divider.dart';
import 'echo_icon.dart';
import 'echo_pressable.dart';

enum EchoSurfaceLevel { canvas, surface, raised, floating, modal }

/// A semantic Echo surface. Ordinary content remains flat; shadows are reserved
/// for floating and modal layers.
class EchoSurface extends StatelessWidget {
  const EchoSurface({
    super.key,
    required this.child,
    this.level = EchoSurfaceLevel.surface,
    this.color,
    this.padding,
    this.margin,
    this.borderRadius,
    this.borderColor,
    this.clipBehavior = Clip.none,
  });

  const EchoSurface.canvas({
    super.key,
    required this.child,
    this.color,
    this.padding,
    this.margin,
    this.borderRadius = BorderRadius.zero,
    this.borderColor,
    this.clipBehavior = Clip.none,
  }) : level = EchoSurfaceLevel.canvas;

  final Widget child;
  final EchoSurfaceLevel level;
  final Color? color;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadiusGeometry? borderRadius;
  final Color? borderColor;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final radii = context.echoRadii;
    final resolvedColor =
        color ??
        switch (level) {
          EchoSurfaceLevel.canvas => colors.canvas,
          EchoSurfaceLevel.surface => colors.surface,
          EchoSurfaceLevel.raised => colors.raised,
          EchoSurfaceLevel.floating => colors.surface,
          EchoSurfaceLevel.modal => colors.surface,
        };
    final resolvedRadius =
        borderRadius ??
        switch (level) {
          EchoSurfaceLevel.canvas => BorderRadius.zero,
          EchoSurfaceLevel.surface => radii.surface,
          EchoSurfaceLevel.raised => radii.control,
          EchoSurfaceLevel.floating => radii.surface,
          EchoSurfaceLevel.modal => radii.scene,
        };
    final shadows = switch (level) {
      EchoSurfaceLevel.floating => <BoxShadow>[
        BoxShadow(
          color: const Color(0xFF04080C).withValues(alpha: 0.18),
          offset: const Offset(0, 8),
          blurRadius: 24,
        ),
      ],
      EchoSurfaceLevel.modal => <BoxShadow>[
        BoxShadow(
          color: const Color(0xFF04080C).withValues(alpha: 0.28),
          offset: const Offset(0, 18),
          blurRadius: 48,
        ),
      ],
      EchoSurfaceLevel.canvas ||
      EchoSurfaceLevel.surface ||
      EchoSurfaceLevel.raised => const <BoxShadow>[],
    };

    return Container(
      margin: margin,
      padding: padding,
      clipBehavior: clipBehavior,
      decoration: BoxDecoration(
        color: resolvedColor,
        borderRadius: resolvedRadius,
        border: borderColor == null ? null : Border.all(color: borderColor!),
        boxShadow: shadows,
      ),
      child: child,
    );
  }
}

/// Describes a row's slot inside an [EchoCanvasGroup] so press highlights and
/// selection fills align cleanly with the card's outer corners and inner seams.
class EchoCanvasGroupSlot extends InheritedWidget {
  const EchoCanvasGroupSlot({
    super.key,
    this.isFirst = false,
    this.isLast = false,
    this.borderRadius,
    required super.child,
  });

  final bool isFirst;
  final bool isLast;
  final BorderRadius? borderRadius;

  static EchoCanvasGroupSlot? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EchoCanvasGroupSlot>();

  /// Resolves the corner radius that matches this slot (`scene` on outer
  /// corners, square on internal seams), or `null` outside an
  /// [EchoCanvasGroup].
  static BorderRadius? borderRadiusOf(BuildContext context) {
    final slot = maybeOf(context);
    if (slot == null) return null;
    if (slot.borderRadius != null) return slot.borderRadius;
    final corner = context.echoRadii.scene.topLeft;
    return BorderRadius.vertical(
      top: slot.isFirst ? corner : Radius.zero,
      bottom: slot.isLast ? corner : Radius.zero,
    );
  }

  @override
  bool updateShouldNotify(EchoCanvasGroupSlot oldWidget) =>
      isFirst != oldWidget.isFirst ||
      isLast != oldWidget.isLast ||
      borderRadius != oldWidget.borderRadius;
}

/// Flat, opaque group on the canvas. Rows share the same background and
/// clipping, even when the floating controls above them use liquid glass.
class EchoCanvasGroup extends StatelessWidget {
  const EchoCanvasGroup({super.key, required this.child, this.padding});

  /// Arranges [children] as flush rows, tagging each row's slot so outer
  /// highlights curve seamlessly into the enclosing card's `scene` corners.
  factory EchoCanvasGroup.column({
    Key? key,
    EdgeInsetsGeometry? padding,
    required List<Widget> children,
  }) => EchoCanvasGroup(
    key: key,
    padding: padding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: wrapChildren(children),
    ),
  );

  /// Wraps each item in [children] with its [EchoCanvasGroupSlot].
  static List<Widget> wrapChildren(List<Widget> children) => <Widget>[
    for (var i = 0; i < children.length; i++)
      EchoCanvasGroupSlot(
        isFirst: i == 0,
        isLast: i == children.length - 1,
        child: children[i],
      ),
  ];

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final content = padding == null
        ? EchoCanvasGroupSlot(isFirst: true, isLast: true, child: child)
        : child;
    return EchoSurface(
      borderRadius: context.echoRadii.scene,
      clipBehavior: Clip.antiAlias,
      padding: padding,
      child: content,
    );
  }
}

/// Full-width bottom action row that fits seamlessly inside an
/// [EchoCanvasGroup] beneath flush list rows.
class EchoCanvasGroupFooterAction extends StatelessWidget {
  const EchoCanvasGroupFooterAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const EchoDivider(),
        EchoCanvasGroupSlot(
          isFirst: false,
          isLast: true,
          child: Builder(
            builder: (slotContext) {
              final colors = slotContext.echoColors;
              final spacing = slotContext.echoSpacing;
              return EchoPressable(
                semanticLabel: label,
                onPressed: onPressed,
                minimumSize: Size(
                  double.infinity,
                  slotContext.echoInteraction.buttonHeight,
                ),
                borderRadius: EchoCanvasGroupSlot.borderRadiusOf(slotContext),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: spacing.sm,
                    vertical: spacing.sm,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      EchoIcon(icon, size: 20, color: colors.ink),
                      SizedBox(width: spacing.xs),
                      Text(
                        label,
                        style: slotContext.echoTypography.label.copyWith(
                          color: colors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
