import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/app_icons.dart';
import '../echo_context.dart';
import '../tokens/echo_colors.dart';
import 'echo_icon_button.dart';
import 'echo_pressable.dart';
import 'echo_glass.dart';

enum EchoMessageKind { info, success, warning, error }

class EchoMessage extends StatelessWidget {
  const EchoMessage({
    super.key,
    required this.message,
    this.kind = EchoMessageKind.info,
    this.onDismiss,
    this.actionLabel,
    this.onAction,
  }) : assert((actionLabel == null) == (onAction == null));

  final String message;
  final EchoMessageKind kind;
  final VoidCallback? onDismiss;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final accent = switch (kind) {
      EchoMessageKind.info => colors.accent,
      EchoMessageKind.success => colors.accent,
      EchoMessageKind.warning => colors.warning,
      EchoMessageKind.error => colors.error,
    };
    final icon = switch (kind) {
      EchoMessageKind.info => AppIcons.info,
      EchoMessageKind.success => AppIcons.checkCircle,
      EchoMessageKind.warning => AppIcons.warning,
      EchoMessageKind.error => AppIcons.error,
    };
    final background = colors.surface;
    final messageAccent = EchoColors.ensureColorContrast(
      accent,
      background: background,
      minimumRatio: 3,
    );
    final foreground = colors.ink;

    return Semantics(
      container: true,
      liveRegion: true,
      label: message,
      child: EchoGlassSurface(
        color: background,
        radius: context.echoRadii.scene.topLeft.x,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: context.echoSpacing.sm,
            top: context.echoSpacing.xs,
            bottom: context.echoSpacing.xs,
            end: context.echoSpacing.xs,
          ),
          child: Row(
            children: <Widget>[
              SizedBox.square(
                dimension: context.echoInteraction.minimumTouchTarget,
                child: Center(
                  child: Icon(icon, size: 22, color: messageAccent),
                ),
              ),
              SizedBox(width: context.echoSpacing.xs),
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    message,
                    maxLines: onAction == null ? null : 3,
                    overflow: onAction == null ? null : TextOverflow.ellipsis,
                    style: context.echoTypography.body.copyWith(
                      color: foreground,
                    ),
                  ),
                ),
              ),
              if (actionLabel != null) ...<Widget>[
                SizedBox(width: context.echoSpacing.xs),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.36,
                  ),
                  child: EchoPressable(
                    semanticLabel: actionLabel!,
                    borderRadius: context.echoRadii.pill,
                    decoration: BoxDecoration(color: colors.selectionFill),
                    onPressed: onAction,
                    minimumSize: Size.square(
                      context.echoInteraction.minimumTouchTarget,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.echoSpacing.xs,
                      ),
                      child: Center(
                        widthFactor: 1,
                        child: Text(
                          actionLabel!,
                          textAlign: TextAlign.center,
                          style: context.echoTypography.label.copyWith(
                            color: foreground,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ] else if (onDismiss != null) ...<Widget>[
                SizedBox(width: context.echoSpacing.xs),
                EchoIconButton(
                  icon: AppIcons.close,
                  label: '关闭通知',
                  foregroundColor: foreground,
                  backgroundColor: Colors.transparent,
                  onPressed: onDismiss,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showEchoMessage(
  BuildContext context,
  String message, {
  EchoMessageKind kind = EchoMessageKind.info,
  ScaffoldMessengerState? messenger,
  Duration? duration,
  String? actionLabel,
  VoidCallback? onAction,
  ValueListenable<bool>? dismissSignal,
}) {
  final messengerState = messenger ?? ScaffoldMessenger.of(context);
  final animationsDisabled =
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  final motion = context.echoMotion;
  messengerState.hideCurrentSnackBar();

  var actionHandled = false;
  final content = EchoMessage(
    message: message,
    kind: kind,
    onDismiss: messengerState.hideCurrentSnackBar,
    actionLabel: actionLabel,
    onAction: onAction == null
        ? null
        : () {
            if (actionHandled) return;
            actionHandled = true;
            messengerState.hideCurrentSnackBar(
              reason: SnackBarClosedReason.action,
            );
            onAction();
          },
  );
  var dismissalScheduled = false;
  final snackBar = SnackBar(
    showCloseIcon: false,
    clipBehavior: Clip.none,
    backgroundColor: Colors.transparent,
    elevation: 0,
    padding: EdgeInsets.zero,
    margin: EdgeInsets.fromLTRB(
      context.echoSpacing.md,
      context.echoSpacing.xs,
      context.echoSpacing.md,
      context.echoSpacing.md,
    ),
    behavior: SnackBarBehavior.floating,
    dismissDirection: DismissDirection.horizontal,
    duration:
        duration ??
        (kind == EchoMessageKind.error || onAction != null
            ? const Duration(seconds: 5)
            : const Duration(seconds: 3)),
    content: dismissSignal == null
        ? content
        : ValueListenableBuilder<bool>(
            valueListenable: dismissSignal,
            child: content,
            builder: (context, dismiss, child) {
              if (!dismiss) return child!;
              // A queued message can be cancelled before it first appears.
              // Only the Scaffold currently presenting this message may close it.
              if (!dismissalScheduled) {
                dismissalScheduled = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted) messengerState.removeCurrentSnackBar();
                });
              }
              return const SizedBox.shrink();
            },
          ),
  );

  return messengerState.showSnackBar(
    snackBar,
    snackBarAnimationStyle: animationsDisabled
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: motion.resolve(context, motion.feedback),
            reverseDuration: motion.resolve(context, motion.feedback),
          ),
  );
}
