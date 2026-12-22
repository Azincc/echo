import 'package:flutter/material.dart';

import '../../theme/app_icons.dart';
import '../echo_context.dart';
import '../layout/echo_shell_obstruction.dart';
import 'echo_icon_button.dart';

/// Stable page frame for Echo feature surfaces.
///
/// Flutter's [Scaffold] remains the route, keyboard and messenger
/// infrastructure; every visible surface is supplied by Echo tokens.
class EchoScaffold extends StatelessWidget {
  const EchoScaffold({
    super.key,
    required this.body,
    this.topBar,
    this.bottomBar,
    this.floatingAction,
    this.resizeToAvoidBottomInset = true,
  });

  final Widget body;
  final Widget? topBar;
  final Widget? bottomBar;
  final Widget? floatingAction;
  final bool resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.echoColors.canvas,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (topBar != null) topBar!,
          Expanded(child: body),
        ],
      ),
      bottomNavigationBar: bottomBar == null
          ? null
          : Padding(
              padding: EdgeInsets.only(
                bottom: context.echoShellBottomObstruction,
              ),
              child: bottomBar,
            ),
      floatingActionButton: floatingAction,
    );
  }
}

/// Leading and single trailing icons are matching glass orbs. Two or more
/// trailing actions share one glass capsule with bare circular hit targets.
/// Text actions keep their label in a pill. On small screens the action row
/// can move below the title rather than shrinking the 48dp targets.
class EchoTopBar extends StatelessWidget {
  const EchoTopBar({
    super.key,
    required this.title,
    this.titleWidget,
    this.subtitle,
    this.leading,
    this.actions = const <Widget>[],
    this.showDivider = false,
  });

  final String title;
  final Widget? titleWidget;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final bool showDivider;

  factory EchoTopBar.back({
    Key? key,
    required BuildContext context,
    required String title,
    Widget? titleWidget,
    String? subtitle,
    List<Widget> actions = const <Widget>[],
  }) {
    return EchoTopBar(
      key: key,
      title: title,
      titleWidget: titleWidget,
      subtitle: subtitle,
      leading: EchoIconButton(
        icon: AppIcons.back,
        label: '返回',
        iconSize: 20,
        onPressed: () => Navigator.maybePop(context),
      ),
      actions: actions,
    );
  }

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final colors = context.echoColors;

    final target = context.echoInteraction.minimumTouchTarget;
    final heading = Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child:
                titleWidget ??
                Text(title, style: context.echoTypography.headline),
          ),
          if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
            SizedBox(height: spacing.xxs),
            Text(
              subtitle!,
              style: context.echoTypography.metadata.copyWith(
                color: colors.muted,
              ),
            ),
          ],
        ],
      ),
    );
    final controls = EchoHeaderActions(actions: actions);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.transparent,
        border: showDivider
            ? Border(bottom: BorderSide(color: colors.divider))
            : null,
      ),
      child: SafeArea(
        bottom: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              leading == null ? spacing.md : spacing.sm,
              spacing.xs,
              actions.isEmpty ? spacing.md : spacing.sm,
              spacing.xs,
            ),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final buttons =
                    actions.length * target +
                    (actions.length - 1) * spacing.xxs;
                final remaining =
                    bounds.maxWidth -
                    buttons -
                    spacing.xs -
                    (leading == null ? 0 : target + spacing.xs);
                final titleFloor = MediaQuery.textScalerOf(
                  context,
                ).scale(context.echoTypography.headline.fontSize! * 2.5);
                final stack = actions.length > 1 && remaining < titleFloor;
                final row = Row(
                  spacing: spacing.xs,
                  children: [
                    if (leading != null) EchoHeaderActions(actions: [leading!]),
                    heading,
                    if (actions.isNotEmpty && !stack) controls,
                  ],
                );
                if (!stack) return row;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    row,
                    SizedBox(height: spacing.xxs),
                    controls,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
