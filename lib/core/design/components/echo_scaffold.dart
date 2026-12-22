import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../theme/app_icons.dart';
import '../echo_context.dart';
import '../layout/echo_shell_obstruction.dart';
import 'echo_glass.dart';
import 'echo_icon_button.dart';
import 'echo_refresh_view.dart';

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
      body: topBar == null
          ? body
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                topBar!,
                Expanded(child: _ScrollEdge(child: body)),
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

/// Indexed lists, forms and nested tab views own their scroll coordinates.
/// Soften only the edge where their content meets a fixed toolbar. Never
/// insert a leading item or change the offsets used for A–Z jumps.
class _ScrollEdge extends StatefulWidget {
  const _ScrollEdge({required this.child});

  final Widget child;

  @override
  State<_ScrollEdge> createState() => _ScrollEdgeState();
}

class _ScrollEdgeState extends State<_ScrollEdge> {
  bool _scrolled = false;

  bool _observe(Notification notification) {
    final metrics = switch (notification) {
      ScrollUpdateNotification(depth: 0, :final metrics) ||
      ScrollMetricsNotification(depth: 0, :final metrics) => metrics,
      _ => null,
    };
    if (metrics == null || metrics.axis != Axis.vertical) return false;
    final before = metrics.axisDirection == AxisDirection.up
        ? metrics.extentAfter
        : metrics.extentBefore;
    final scrolled = before > 0;
    if (_scrolled != scrolled) setState(() => _scrolled = scrolled);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<Notification>(
          onNotification: _observe,
          child: widget.child,
        ),
        if (!MediaQuery.highContrastOf(context))
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: context.echoSpacing.md,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _scrolled ? 1 : 0,
                duration: context.echoMotion.resolve(
                  context,
                  context.echoMotion.feedback,
                ),
                child: const _HeaderFade(),
              ),
            ),
          ),
      ],
    );
  }
}

/// A short neutral fade at the boundary, outside the measured toolbar.
/// When there is a blurred area above, taper into it too, so dark covers
/// and half-scrolled lines never end on a sharp horizontal seam.
class _HeaderFade extends StatelessWidget {
  const _HeaderFade({this.strength = 1, this.blendAbove = false});

  final double strength;
  final bool blendAbove;

  @override
  Widget build(BuildContext context) {
    final canvas = context.echoColors.canvas;
    final clear = canvas.withValues(alpha: 0);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            if (blendAbove) clear,
            canvas.withValues(alpha: strength),
            clear,
          ],
        ),
      ),
    );
  }
}

/// A measured header. Its natural height is also the viewport's scroll
/// obstruction, including the safe area and additional lines at large type.
class EchoPinnedHeader extends StatelessWidget {
  const EchoPinnedHeader({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final canvas = context.echoColors.canvas;
    final glass = EchoGlass.qualityOf(context) != null;
    final fade = context.echoSpacing.md;
    final highContrast = MediaQuery.highContrastOf(context);
    final foreground = Listener(behavior: HitTestBehavior.opaque, child: child);
    final blur = ImageFilter.blur(sigmaX: 16, sigmaY: 16);

    Widget pinned(double depth) => PinnedHeaderSliver(
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: depth == 0
                ? const SizedBox.shrink()
                : !glass
                ? ColoredBox(color: canvas)
                : ClipRect(
                    child: BackdropFilter(
                      filter: blur,
                      child: ColoredBox(
                        color: canvas.withValues(alpha: .68 * depth),
                      ),
                    ),
                  ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: -fade,
            height: fade * 2,
            child: IgnorePointer(
              child: highContrast || depth == 0
                  ? const SizedBox.shrink()
                  : _HeaderFade(strength: depth, blendAbove: true),
            ),
          ),
          foreground,
        ],
      ),
    );

    // Reuse both resting states. Only the first few pixels under the bar
    // change its tint. The menu anchor and gesture targets never move.
    final clear = pinned(0);
    final covered = pinned(1);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final offset = constraints.scrollOffset;
        if (offset <= 0) return clear;
        if (offset >= 18) return covered;
        return pinned(offset / 18);
      },
    );
  }
}

/// The toolbar and list share one viewport. A pull-to-refresh indicator
/// follows the actual lower edge of the toolbar, including wrapped actions.
class EchoPageList extends StatelessWidget {
  const EchoPageList({
    super.key,
    required this.header,
    required this.padding,
    required this.children,
    this.onRefresh,
    this.keyboardDismissBehavior,
    this.cacheExtent,
  });

  final Widget header;
  final EdgeInsetsGeometry padding;
  final List<Widget> children;
  final RefreshCallback? onRefresh;
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;
  final double? cacheExtent;

  @override
  Widget build(BuildContext context) {
    final refresh = onRefresh;
    final anchor = refresh == null ? null : LayerLink();
    final view = CustomScrollView(
      cacheExtent: cacheExtent,
      physics: refresh == null ? null : const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: keyboardDismissBehavior,
      slivers: [
        EchoPinnedHeader(
          child: anchor == null
              ? header
              : CompositedTransformTarget(link: anchor, child: header),
        ),
        SliverPadding(
          padding: padding,
          sliver: SliverList.list(children: children),
        ),
      ],
    );
    return refresh == null
        ? view
        : EchoRefreshView(onRefresh: refresh, headerLink: anchor, child: view);
  }
}

/// Leading and single trailing icons are matching glass orbs. Two or more
/// trailing actions share one spring and backdrop with circular hit targets.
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
        iconSize: 26,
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
            child: EchoGlassCluster(
              enabled: leading != null && actions.isNotEmpty,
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
                      if (leading != null)
                        EchoHeaderActions(actions: [leading!]),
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
      ),
    );
  }
}
