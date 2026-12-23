import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../theme/app_icons.dart';
import '../echo_context.dart';
import '../layout/echo_shell_obstruction.dart';
import 'echo_glass.dart';
import 'echo_icon_button.dart';
import 'echo_refresh_view.dart';

const _headerRevealDistance = 18.0;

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
      body: topBar == null ? body : _HeaderFrame(header: topBar!, body: body),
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

/// Measure the real toolbar (safe area, subtitles, wrapped actions) before
/// laying out the viewport. Painting it last keeps it above the extended
/// scrolling content and keeps pointer hits on the toolbar itself.
class _HeaderFrame extends StatefulWidget {
  const _HeaderFrame({required this.header, required this.body});

  final Widget header;
  final Widget body;

  @override
  State<_HeaderFrame> createState() => _HeaderFrameState();
}

class _HeaderFrameState extends State<_HeaderFrame> {
  final _covered = ValueNotifier(0.0);

  @override
  void dispose() {
    _covered.dispose();
    super.dispose();
  }

  bool _observe(Notification notification) {
    final metrics = switch (notification) {
      ScrollUpdateNotification(depth: 0, :final metrics) ||
      ScrollMetricsNotification(depth: 0, :final metrics) ||
      ScrollEndNotification(depth: 0, :final metrics) => metrics,
      _ => null,
    };
    if (metrics == null || metrics.axis != Axis.vertical) return false;
    _covered.value = (metrics.extentBefore / _headerRevealDistance).clamp(
      0.0,
      1.0,
    );
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final viewport = widget.body;
    final toolbar = ValueListenableBuilder<double>(
      valueListenable: _covered,
      child: widget.header,
      builder: (context, covered, child) =>
          EchoHeaderBackdrop(depth: covered, child: child!),
    );
    return LayoutBuilder(
      builder: (context, page) => Column(
        verticalDirection: VerticalDirection.up,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, remaining) => _HeaderExtent(
                height: page.maxHeight - remaining.maxHeight,
                onNotification: _observe,
                child: viewport,
              ),
            ),
          ),
          toolbar,
        ],
      ),
    );
  }
}

class _HeaderExtent extends InheritedWidget {
  const _HeaderExtent({
    required this.height,
    required this.onNotification,
    required super.child,
  });

  final NotificationListenerCallback<Notification> onNotification;

  final double height;

  @override
  bool updateShouldNotify(_HeaderExtent oldWidget) =>
      height != oldWidget.height;
}

/// Coordinates of a scrollable which paints behind a measured header.
/// Indexed views also need the visible leading edge as a viewport fraction.
typedef EchoScrollGeometry = ({double top, double alignment});

/// Extend only the viewport into the header. Non-scrolling content such as
/// index rails, loading states and forms keeps its usual available height.
/// Reserve [EchoScrollGeometry.top] inside the scrollable, not outside it.
class EchoScrollBody extends StatelessWidget {
  const EchoScrollBody({super.key, required this.builder});

  final Widget Function(BuildContext, EchoScrollGeometry) builder;

  @override
  Widget build(BuildContext context) {
    final header = context.dependOnInheritedWidgetOfExactType<_HeaderExtent>();
    if (header == null) return builder(context, (top: 0.0, alignment: 0.0));
    final top = header.height;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight + top;
        final geometry = (top: top, alignment: height > 0 ? top / height : 0.0);
        return OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: height,
          maxHeight: height,
          // Only this viewport drives the header. A newly mounted inner
          // artist tab can start at zero while the outer page is collapsed.
          child: NotificationListener<Notification>(
            onNotification: header.onNotification,
            child: builder(context, geometry),
          ),
        );
      },
    );
  }
}

/// Keep horizontal paging clipped to its own width while leaving the area
/// behind the toolbar available to each tab's vertical scroller.
class EchoTabBarView extends StatelessWidget {
  const EchoTabBarView({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => EchoScrollBody(
    builder: (_, view) => TabBarView(
      children: [
        for (final child in children)
          Padding(
            padding: EdgeInsets.only(top: view.top),
            child: child,
          ),
      ],
    ),
  );
}

/// Shared by sliver headers, secondary toolbars and pinned section controls.
class EchoHeaderBackdrop extends StatelessWidget {
  const EchoHeaderBackdrop({super.key, required this.child, this.depth = 1});

  final Widget child;
  final double depth;

  // Apply the fade inside the existing backdrop layer. A second translucent
  // canvas over the seam would leave a pale stripe on dark artwork.
  static const _edgeMask = BoxDecoration(
    backgroundBlendMode: BlendMode.dstIn,
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.white,
        Color(0xC0FFFFFF),
        Color(0x40FFFFFF),
        Color(0x00FFFFFF),
      ],
    ),
  );

  Widget _backdrop(BuildContext context, double fade) {
    final canvas = context.echoColors.canvas;
    if (EchoGlass.qualityOf(context) == null || EchoGlass.isMinimal(context)) {
      if (fade == 0) return ColoredBox(color: canvas);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: ColoredBox(color: canvas)),
          SizedBox(
            height: fade,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [canvas, canvas.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ],
      );
    }
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: ColoredBox(
          color: canvas.withValues(alpha: .68 * depth),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: double.infinity,
              height: fade * 1.5,
              child: const DecoratedBox(decoration: _edgeMask),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fade = MediaQuery.highContrastOf(context)
        ? 0.0
        : context.echoSpacing.md;
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        if (depth > 0)
          Positioned.fill(
            bottom: -fade,
            child: IgnorePointer(child: _backdrop(context, fade)),
          ),
        Listener(behavior: HitTestBehavior.opaque, child: child),
      ],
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
    Widget pinned(double depth) => PinnedHeaderSliver(
      child: EchoHeaderBackdrop(depth: depth, child: child),
    );

    // Reuse both resting states. Only the first few pixels under the bar
    // change its tint. The menu anchor and gesture targets never move.
    final clear = pinned(0);
    final covered = pinned(1);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final offset = constraints.scrollOffset + constraints.overlap;
        if (offset <= 0) return clear;
        if (offset >= _headerRevealDistance) return covered;
        return pinned(offset / _headerRevealDistance);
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
    final view = EchoScrollBody(
      builder: (context, view) => CustomScrollView(
        cacheExtent: cacheExtent,
        physics: refresh == null ? null : const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: keyboardDismissBehavior,
        slivers: [
          if (view.top > 0)
            PinnedHeaderSliver(child: SizedBox(height: view.top)),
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
      ),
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
