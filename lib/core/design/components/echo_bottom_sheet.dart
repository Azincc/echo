import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/app_icons.dart';
import '../../utils/logger.dart';
import '../echo_context.dart';
import '../media/echo_media_color_scope.dart';
import '../tokens/echo_spacing.dart';
import 'echo_icon_button.dart';
import 'echo_icon.dart';
import 'echo_pressable.dart';
import 'echo_surface.dart';
import 'echo_glass.dart';

Future<T?> showEchoBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  // Static action name only. Sheet titles may contain media or account data.
  String? diagnosticName,
  bool useRootNavigator = false,
  bool isScrollControlled = false,
  bool isDismissible = true,
  bool enableDrag = true,
  Color? barrierColor,
  double maxWidth = 640,
}) async {
  final previousFocus = FocusManager.instance.primaryFocus;
  final motion = context.echoMotion;
  final duration = motion.resolve(context, motion.scene);
  final label = diagnosticName ?? 'from:${context.widget.runtimeType}';
  Logger.infoWithTag('NAV', 'open sheet=$label');
  final result = await showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    // A scroll-controlled sheet can grow to the full viewport. Keep the
    // route below system cut-outs even when large text makes it full-height.
    useSafeArea: true,
    requestFocus: true,
    showDragHandle: false,
    elevation: 0,
    backgroundColor: Colors.transparent,
    barrierColor:
        barrierColor ??
        (EchoGlass.qualityOf(context) == null
            ? context.echoColors.scrim
            : Colors.black.withValues(
                alpha: Theme.of(context).brightness == Brightness.dark
                    ? .32
                    : .18,
              )),
    clipBehavior: Clip.none,
    constraints: BoxConstraints(maxWidth: maxWidth),
    sheetAnimationStyle: duration == Duration.zero
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: duration,
            reverseDuration: motion.resolve(context, motion.state),
          ),
    builder: (sheetContext) => FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: builder(sheetContext),
    ),
  );

  Logger.infoWithTag('NAV', 'close sheet=$label');
  if (context.mounted && previousFocus?.canRequestFocus == true) {
    previousFocus!.requestFocus();
  }
  return result;
}

/// Give the outgoing sheet its first frame before mounting a page. When
/// switching sheets, let the first lens and its barrier leave entirely so
/// neither backdrop samples the other one.
Future<void> openAfterEchoSheet(
  BuildContext sheetContext,
  BuildContext hostContext,
  FutureOr<void> Function() open, {
  bool pushPage = false,
}) async {
  final sheet = ModalRoute.of(sheetContext);
  if (sheet == null || !sheet.isCurrent || !hostContext.mounted) return;
  final host = ModalRoute.of(hostContext);
  Navigator.of(sheetContext).pop();
  if (pushPage && sheet.reverseTransitionDuration != Duration.zero) {
    await WidgetsBinding.instance.endOfFrame;
  } else {
    await sheet.completed;
  }
  if (!hostContext.mounted || host?.isCurrent == false) return;
  await open();
}

/// Floating sheets sample the live route underneath using one optical layer.
class EchoSheetSurface extends StatelessWidget {
  const EchoSheetSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = EchoGlass.qualityOf(context) != null;
    return Padding(
      padding: glass ? const EdgeInsets.fromLTRB(8, 0, 8, 8) : EdgeInsets.zero,
      child: EchoGlassSurface(
        color: context.echoColors.surface,
        kind: EchoGlassKind.sheet,
        radius: 28,
        clip: true,
        // Cache the static foreground while the lens samples its changing
        // position. The backdrop itself must remain outside this boundary.
        child: RepaintBoundary(child: child),
      ),
    );
  }
}

class EchoSheetHandle extends StatelessWidget {
  const EchoSheetHandle({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Center(
      child: Container(
        height: 4,
        width: 36,
        decoration: BoxDecoration(
          color: context.echoColors.ink.withValues(alpha: .24),
          borderRadius: context.echoRadii.pill,
        ),
      ),
    ),
  );
}

class EchoBottomSheet extends StatelessWidget {
  const EchoBottomSheet({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.showCloseButton = true,
    this.constrainToAvailableHeight = false,
    this.compactHeader = false,
    this.padding,
  });

  final String title;
  final String? subtitle;
  final bool showCloseButton;
  final bool constrainToAvailableHeight;
  final bool compactHeader;
  final EdgeInsetsGeometry? padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    return Semantics(
      container: true,
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: title,
      child: EchoSheetSurface(
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(height: spacing.xs),
              const EchoSheetHandle(),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  spacing.md,
                  compactHeader ? spacing.xxs : spacing.sm,
                  spacing.xs,
                  compactHeader || subtitle != null ? spacing.xxs : spacing.sm,
                ),
                child: Row(
                  crossAxisAlignment: compactHeader
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: compactHeader
                              ? context.echoTypography.title
                              : context.echoTypography.headline,
                        ),
                      ),
                    ),
                    if (showCloseButton) ...<Widget>[
                      SizedBox(width: spacing.sm),
                      EchoIconButton(
                        glass: true,
                        icon: AppIcons.close,
                        label: '关闭',
                        onPressed: () => Navigator.maybePop(context),
                      ),
                    ],
                  ],
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    spacing.md,
                    0,
                    spacing.md,
                    spacing.md,
                  ),
                  child: Text(
                    subtitle!,
                    style: context.echoTypography.body.copyWith(
                      color: context.echoColors.muted,
                    ),
                  ),
                ),
              if (constrainToAvailableHeight)
                Flexible(child: _buildBody(spacing))
              else
                _buildBody(spacing),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(EchoSpacing spacing) {
    return Padding(
      padding:
          padding ??
          EdgeInsets.fromLTRB(
            spacing.md,
            subtitle == null ? spacing.xs : 0,
            spacing.md,
            spacing.md,
          ),
      child: child,
    );
  }
}

/// A domain action used inside sheets and menus. It keeps the familiar
/// icon-title-detail structure without falling back to Material [ListTile].
class EchoActionRow extends StatelessWidget {
  const EchoActionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onPressed,
    this.subtitle,
    this.iconColor,
    this.trailing,
    this.selected = false,
    this.destructive = false,
    this.semanticLabel,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? iconColor;
  final Widget? trailing;
  final bool selected;
  final bool destructive;
  final String? semanticLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final enabled = onPressed != null;
    final mediaScoped = EchoMediaColorScope.maybeColorsOf(context) != null;
    final glyphTone = destructive
        ? colors.error
        : (selected || mediaScoped ? colors.accent : colors.ink);
    final foreground = enabled
        ? (destructive ? colors.error : colors.ink)
        : colors.onDisabled;
    final detailColor = enabled ? colors.muted : colors.onDisabled;
    final background = selected
        ? colors.selectionFill
        : enabled
        ? Colors.transparent
        : colors.raised.withValues(alpha: 0.55);
    final label =
        semanticLabel ??
        <String>[
          title,
          if (subtitle != null) subtitle!,
          if (selected) '已选择',
        ].join('，');

    final rowRadius =
        EchoCanvasGroupSlot.borderRadiusOf(context) ??
        context.echoRadii.control;

    return EchoPressable(
      semanticLabel: label,
      selected: selected,
      onPressed: onPressed,
      minimumSize: Size(
        double.infinity,
        context.echoInteraction.expandedSongRowHeight,
      ),
      borderRadius: rowRadius,
      child: DecoratedBox(
        decoration: BoxDecoration(color: background, borderRadius: rowRadius),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.echoSpacing.xs,
            vertical: context.echoSpacing.xs,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              SizedBox.square(
                dimension: context.echoInteraction.minimumTouchTarget,
                child: Center(
                  child: EchoIcon(
                    icon,
                    size: 22,
                    color:
                        iconColor ?? (enabled ? glyphTone : colors.onDisabled),
                  ),
                ),
              ),
              SizedBox(width: context.echoSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      style: context.echoTypography.title.copyWith(
                        color: foreground,
                      ),
                    ),
                    if (subtitle != null) ...<Widget>[
                      SizedBox(height: context.echoSpacing.xxs),
                      Text(
                        subtitle!,
                        style: context.echoTypography.body.copyWith(
                          color: detailColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...<Widget>[
                SizedBox(width: context.echoSpacing.sm),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
