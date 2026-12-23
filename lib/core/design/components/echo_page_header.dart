import 'package:flutter/material.dart';

import '../echo_context.dart';
import 'echo_glass.dart';

class EchoPageHeader extends StatelessWidget {
  const EchoPageHeader({
    super.key,
    required this.title,
    this.description,
    this.leading,
    this.trailing,
    this.primaryAction,
    this.inlinePrimaryAction = false,
    this.padding,
  });

  final String title;
  final String? description;
  final Widget? leading;

  /// The caller owns the trailing material in glass and solid modes alike.
  final Widget? trailing;
  final Widget? primaryAction;
  final bool inlinePrimaryAction;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final inline =
        primaryAction != null &&
        inlinePrimaryAction &&
        scale <= 1.18 &&
        MediaQuery.sizeOf(context).width >= 355;
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Semantics(
          header: true,
          namesRoute: true,
          child: Text(title, style: context.echoTypography.display),
        ),
        if (description != null) ...<Widget>[
          SizedBox(height: spacing.xxs),
          Text(
            description!,
            style: context.echoTypography.body.copyWith(
              color: context.echoColors.muted,
            ),
          ),
        ],
      ],
    );

    return Padding(
      padding:
          padding ??
          EdgeInsets.fromLTRB(
            context.echoPageHorizontalPadding,
            spacing.sm,
            context.echoPageHorizontalPadding,
            spacing.sm,
          ),
      child: EchoGlassCluster(
        enabled: trailing != null || leading != null,
        // This header scrolls with its canvas. Pinned variants already
        // receive their scrolling content through EchoHeaderBackdrop.
        blurBackdrop: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  if (leading != null) ...<Widget>[
                    leading!,
                    SizedBox(width: spacing.sm),
                  ],
                  Expanded(
                    child: inline
                        ? Row(
                            children: [
                              titleBlock,
                              SizedBox(width: spacing.sm),
                              Flexible(child: primaryAction!),
                            ],
                          )
                        : titleBlock,
                  ),
                  if (trailing != null) ...<Widget>[
                    SizedBox(width: spacing.xs),
                    trailing!,
                  ],
                ],
              ),
            ),
            if (primaryAction != null && !inline) ...<Widget>[
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: primaryAction!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
