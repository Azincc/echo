import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/design/echo_design.dart';
import 'dart:math' as math;

@immutable
class EchoShellDestination {
  const EchoShellDestination({
    required this.branchIndex,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.activityLabel,
  });

  final int branchIndex;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String? activityLabel;

  String get semanticLabel =>
      activityLabel == null ? label : '$label，$activityLabel';
}

/// Contract the pair of tabs into an icon switcher. Both destinations and
/// search remain actionable while the live player moves into the space between.
class EchoGlassDock extends StatelessWidget {
  const EchoGlassDock({
    super.key,
    required this.quality,
    required this.destinations,
    required this.selectedBranchIndex,
    required this.onDestinationSelected,
    required this.miniPlayer,
    required this.minimize,
    this.onSearch,
    this.playerDepth,
  });

  final GlassQuality quality;
  final List<EchoShellDestination> destinations;
  final int selectedBranchIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget? miniPlayer;
  final GlassTabBarMinimizeController minimize;
  final VoidCallback? onSearch;
  final ValueListenable<double>? playerDepth;

  static const height = 60.0;
  static const gap = 8.0;
  static const _side = 12.0;
  static const _top = 8.0;
  static const _bottom = 10.0;

  static double railTop({required double fold}) =>
      (height + gap) * (1 - ((fold - .54) / .46).clamp(0.0, 1.0));

  static double reservedHeight(BuildContext context, bool hasPlayer) =>
      math.max(_bottom, MediaQuery.paddingOf(context).bottom) +
      _top +
      height +
      (hasPlayer ? height + gap : 0);

  static bool canFold(
    BuildContext context,
    int count, {
    required bool hasSearch,
  }) {
    final padding = MediaQuery.paddingOf(context);
    final width =
        MediaQuery.sizeOf(context).width -
        math.max(_side, padding.left) -
        math.max(_side, padding.right);
    return fitsInline(math.min(468.0, width), count, hasSearch: hasSearch);
  }

  static bool fitsInline(double width, int count, {required bool hasSearch}) {
    final remaining =
        width - (count * 48 + 8) - gap - (hasSearch ? height + gap : 0);
    // 42 dp for the cover, 23 dp of insets and at least 110 dp of title.
    return remaining >= 175;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final motion = context.echoMotion;
    final selected = destinations.indexWhere(
      (d) => d.branchIndex == selectedBranchIndex,
    );
    Widget icon(EchoShellDestination item, {required bool active}) {
      final glyph = Icon(active ? item.selectedIcon : item.icon);
      if (item.activityLabel == null) return glyph;
      return Badge(
        key: ValueKey('echo-navigation-activity-${item.branchIndex}'),
        backgroundColor: colors.accent,
        child: glyph,
      );
    }

    final search = onSearch == null
        ? null
        : EchoGlassOrb(
            key: const ValueKey('echo-dock-search'),
            label: '搜索音乐库',
            icon: AppIcons.search,
            iconSize: 25,
            size: height,
            onPressed: () {
              minimize.expand();
              onSearch!();
            },
            haptic: EchoHaptic.control,
          );
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(_side, _top, _side, _bottom),
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 468),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final searchSpace = search == null ? 0.0 : height + gap;
              final expandedWidth = math.min(
                width - searchSpace,
                destinations.length * 96.0 + 8,
              );
              final denseWidth = destinations.length * 48.0 + 8;
              final offset = (width - expandedWidth - searchSpace) / 2;
              final canFold =
                  miniPlayer != null &&
                  fitsInline(
                    width,
                    destinations.length,
                    hasSearch: search != null,
                  );
              return ListenableBuilder(
                listenable: minimize,
                builder: (context, _) => TweenAnimationBuilder<double>(
                  tween: Tween(end: canFold && minimize.minimized ? 1.0 : 0.0),
                  duration: motion.resolve(context, motion.scene),
                  curve: Curves.easeInOutCubic,
                  child: miniPlayer,
                  builder: (context, value, player) {
                    // Make room horizontally before the two rails meet. Preserve
                    // the MiniPlayer element (and the drag/hero state) throughout.
                    final fold = (value / .62).clamp(0.0, 1.0);
                    final railTop = player == null
                        ? 0.0
                        : EchoGlassDock.railTop(fold: value);
                    final inset = offset * (1 - fold);
                    final tabsWidth =
                        expandedWidth + (denseWidth - expandedWidth) * fold;
                    final condensed = fold > .65;
                    return SizedBox(
                      height: height + railTop,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          if (player != null)
                            PositionedDirectional(
                              key: const ValueKey('echo-dock-player'),
                              start: (denseWidth + gap) * fold,
                              end: searchSpace * fold,
                              top: 0,
                              height: height,
                              child: player,
                            ),
                          PositionedDirectional(
                            start: inset,
                            top: railTop,
                            width: tabsWidth,
                            height: height,
                            child: EchoDockRetreat(
                              depth: playerDepth,
                              child: DecoratedBox(
                                position: DecorationPosition.foreground,
                                decoration: EchoGlass.rim(
                                  colors.surface,
                                  height / 2,
                                ),
                                child: GlassTabBar.bottom(
                                  key: const ValueKey('echo-glass-navigation'),
                                  tabs: [
                                    for (final item in destinations)
                                      GlassTab(
                                        label: condensed ? null : item.label,
                                        semanticLabel: item.semanticLabel,
                                        icon: icon(item, active: false),
                                        activeIcon: icon(item, active: true),
                                      ),
                                  ],
                                  selectedIndex: selected,
                                  onTabSelected: (i) {
                                    if (minimize.minimized && selected == i) {
                                      minimize.expand();
                                    } else {
                                      onDestinationSelected(
                                        destinations[i].branchIndex,
                                      );
                                    }
                                  },
                                  horizontalPadding: 0,
                                  verticalPadding: 0,
                                  barHeight: height,
                                  barBorderRadius: height / 2,
                                  tabPadding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                  ),
                                  iconLabelSpacing: 1.5,
                                  iconSize: condensed ? 23 : 21,
                                  labelFontSize: 12,
                                  selectedIconColor: colors.accent,
                                  selectedLabelColor: context.echoColors.ink,
                                  unselectedIconColor: colors.muted,
                                  unselectedLabelColor: colors.muted,
                                  indicatorColor: EchoGlass.selectionFill(
                                    context,
                                  ),
                                  indicatorExpansion:
                                      const EdgeInsets.symmetric(
                                        horizontal: 3,
                                        vertical: 3,
                                      ),
                                  magnification: 1.08,
                                  pressScale: 1.035,
                                  quality: quality,
                                  backgroundQuality: quality,
                                  settings: EchoGlass.material(colors.surface),
                                ),
                              ),
                            ),
                          ),
                          if (search != null)
                            PositionedDirectional(
                              end: inset,
                              top: railTop,
                              width: height,
                              height: height,
                              child: EchoDockRetreat(
                                depth: playerDepth,
                                child: search,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Keep the dock's measured position fixed. Only the tabs and search leave
/// the frame, so the MiniPlayer has an invariant origin throughout the pull.
class EchoDockRetreat extends StatelessWidget {
  const EchoDockRetreat({super.key, required this.depth, required this.child});
  final ValueListenable<double>? depth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final driver = depth;
    if (driver == null || context.echoReduceMotion) return child;
    return ValueListenableBuilder<double>(
      valueListenable: driver,
      child: child,
      builder: (context, value, chrome) {
        final t = const Interval(
          0,
          .46,
          curve: Curves.easeOut,
        ).transform(value);
        return IgnorePointer(
          ignoring: t > 0,
          child: Transform.translate(
            offset: Offset(0, 86 * t),
            child: Opacity(opacity: 1 - t, child: chrome),
          ),
        );
      },
    );
  }
}

class EchoCompactNavigation extends StatelessWidget {
  const EchoCompactNavigation({
    super.key,
    required this.destinations,
    required this.selectedBranchIndex,
    required this.onDestinationSelected,
  });

  final List<EchoShellDestination> destinations;
  final int selectedBranchIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '主导航',
      child: ColoredBox(
        key: const ValueKey<String>('echo-compact-navigation'),
        color: colors.surface,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 64,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: spacing.xxs),
              child: Row(
                children: <Widget>[
                  for (final destination in destinations)
                    Expanded(
                      child: _CompactDestination(
                        destination: destination,
                        selected:
                            destination.branchIndex == selectedBranchIndex,
                        onPressed: () =>
                            onDestinationSelected(destination.branchIndex),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EchoMediumNavigationRail extends StatelessWidget {
  const EchoMediumNavigationRail({
    super.key,
    this.onSearch,
    required this.destinations,
    required this.selectedBranchIndex,
    required this.onDestinationSelected,
  });

  final VoidCallback? onSearch;
  final List<EchoShellDestination> destinations;
  final int selectedBranchIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '主导航',
      child: ColoredBox(
        key: const ValueKey<String>('echo-medium-navigation'),
        color: context.echoColors.surface,
        child: SafeArea(
          right: false,
          child: SizedBox(
            width: 96,
            child: ListView(
              padding: EdgeInsets.symmetric(vertical: spacing.sm),
              children: [
                if (onSearch != null)
                  Padding(
                    padding: EdgeInsets.only(bottom: spacing.sm),
                    child: Center(
                      child: Tooltip(
                        message: '搜索音乐库',
                        excludeFromSemantics: true,
                        child: EchoGlassOrb(
                          label: '搜索音乐库',
                          icon: AppIcons.search,
                          onPressed: onSearch,
                          haptic: EchoHaptic.control,
                        ),
                      ),
                    ),
                  ),
                for (final destination in destinations)
                  Padding(
                    padding: EdgeInsets.only(bottom: spacing.xxs),
                    child: _RailDestination(
                      destination: destination,
                      selected: destination.branchIndex == selectedBranchIndex,
                      onPressed: () =>
                          onDestinationSelected(destination.branchIndex),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class EchoExpandedNavigationSidebar extends StatelessWidget {
  const EchoExpandedNavigationSidebar({
    super.key,
    this.onSearch,
    required this.destinations,
    required this.selectedBranchIndex,
    required this.onDestinationSelected,
  });

  final VoidCallback? onSearch;
  final List<EchoShellDestination> destinations;
  final int selectedBranchIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '主导航',
      child: ColoredBox(
        key: const ValueKey<String>('echo-expanded-navigation'),
        color: context.echoColors.surface,
        child: SafeArea(
          right: false,
          child: SizedBox(
            width: 232,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.all(spacing.md),
                  child: Semantics(
                    header: true,
                    child: Text('Echo', style: context.echoTypography.title),
                  ),
                ),
                EchoDivider(inset: spacing.md, endInset: spacing.md),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.symmetric(
                      horizontal: spacing.sm,
                      vertical: spacing.md,
                    ),
                    children: [
                      if (onSearch != null)
                        Padding(
                          padding: EdgeInsets.only(bottom: spacing.sm),
                          child: EchoGlassSurface(
                            color: context.echoColors.surface,
                            radius: context.echoInteraction.buttonHeight / 2,
                            clip: true,
                            child: EchoButton.ghost(
                              pill: true,
                              label: '搜索音乐库',
                              leadingIcon: AppIcons.search,
                              onPressed: onSearch,
                              enableHaptics: true,
                              expand: true,
                            ),
                          ),
                        ),
                      for (final destination in destinations)
                        Padding(
                          padding: EdgeInsets.only(bottom: spacing.xxs),
                          child: _SidebarDestination(
                            destination: destination,
                            selected:
                                destination.branchIndex == selectedBranchIndex,
                            onPressed: () =>
                                onDestinationSelected(destination.branchIndex),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactDestination extends StatelessWidget {
  const _CompactDestination({
    required this.destination,
    required this.selected,
    required this.onPressed,
  });

  final EchoShellDestination destination;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final foreground = selected ? colors.accent : colors.muted;

    return EchoPressable(
      semanticLabel: destination.semanticLabel,
      selected: selected,
      onPressed: onPressed,
      minimumSize: const Size(double.infinity, 64),
      borderRadius: context.echoRadii.detail,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Align(
            alignment: Alignment.topCenter,
            child: _SelectionMarker(
              markerKey: ValueKey<String>(
                'echo-compact-selection-indicator-'
                '${destination.branchIndex}',
              ),
              selected: selected,
              axis: Axis.horizontal,
            ),
          ),
          Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: spacing.xxs),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  _AnimatedDestinationIcon(
                    destination: destination,
                    selected: selected,
                    color: foreground,
                    size: context.echoInteraction.smallIconSize,
                  ),
                  SizedBox(height: spacing.xxs),
                  _AnimatedDestinationLabel(
                    label: destination.label,
                    color: foreground,
                    selected: selected,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RailDestination extends StatelessWidget {
  const _RailDestination({
    required this.destination,
    required this.selected,
    required this.onPressed,
  });

  final EchoShellDestination destination;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final foreground = selected ? colors.accent : colors.muted;

    return EchoPressable(
      semanticLabel: destination.semanticLabel,
      selected: selected,
      onPressed: onPressed,
      minimumSize: const Size(double.infinity, 80),
      borderRadius: context.echoRadii.detail,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          spacing.xxs,
          spacing.xs,
          spacing.xxs,
          spacing.xs,
        ),
        child: Row(
          children: <Widget>[
            _SelectionMarker(
              markerKey: ValueKey<String>(
                'echo-medium-selection-indicator-'
                '${destination.branchIndex}',
              ),
              selected: selected,
              axis: Axis.vertical,
            ),
            SizedBox(width: spacing.xxs),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  _AnimatedDestinationIcon(
                    destination: destination,
                    selected: selected,
                    color: foreground,
                    size: context.echoInteraction.iconSize,
                  ),
                  SizedBox(height: spacing.xxs),
                  _AnimatedDestinationLabel(
                    label: destination.label,
                    color: foreground,
                    selected: selected,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarDestination extends StatelessWidget {
  const _SidebarDestination({
    required this.destination,
    required this.selected,
    required this.onPressed,
  });

  final EchoShellDestination destination;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final foreground = selected ? colors.accent : colors.muted;

    return EchoPressable(
      semanticLabel: destination.semanticLabel,
      selected: selected,
      onPressed: onPressed,
      minimumSize: const Size(double.infinity, 64),
      borderRadius: context.echoRadii.detail,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          spacing.xxs,
          spacing.xs,
          spacing.xs,
          spacing.xs,
        ),
        child: Row(
          children: <Widget>[
            _SelectionMarker(
              markerKey: ValueKey<String>(
                'echo-expanded-selection-indicator-'
                '${destination.branchIndex}',
              ),
              selected: selected,
              axis: Axis.vertical,
            ),
            SizedBox(width: spacing.xs),
            SizedBox.square(
              dimension: context.echoInteraction.minimumTouchTarget,
              child: Center(
                child: _AnimatedDestinationIcon(
                  destination: destination,
                  selected: selected,
                  color: foreground,
                  size: context.echoInteraction.iconSize,
                ),
              ),
            ),
            SizedBox(width: spacing.xxs),
            Expanded(
              child: _AnimatedDestinationLabel(
                label: destination.label,
                color: foreground,
                selected: selected,
                style: context.echoTypography.title,
                maxLines: 2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionMarker extends StatelessWidget {
  const _SelectionMarker({
    required this.markerKey,
    required this.selected,
    required this.axis,
  });

  final Key markerKey;
  final bool selected;
  final Axis axis;

  @override
  Widget build(BuildContext context) {
    final motion = context.echoMotion;
    final duration = motion.resolve(context, motion.state);
    final horizontal = axis == Axis.horizontal;

    return SizedBox(
      width: horizontal ? 24 : 3,
      height: horizontal ? 3 : 28,
      child: AnimatedOpacity(
        key: markerKey,
        duration: duration,
        curve: motion.easeOut,
        opacity: selected ? 1 : 0,
        child: AnimatedScale(
          duration: duration,
          curve: motion.easeOut,
          scale: selected ? 1 : 0.68,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: context.echoColors.accent,
              borderRadius: context.echoRadii.detail,
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedDestinationIcon extends StatelessWidget {
  const _AnimatedDestinationIcon({
    required this.destination,
    required this.selected,
    required this.color,
    required this.size,
  });

  final EchoShellDestination destination;
  final bool selected;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final motion = context.echoMotion;
    final icon = selected ? destination.selectedIcon : destination.icon;
    final glyph = AnimatedSwitcher(
      duration: motion.resolve(context, motion.state),
      switchInCurve: motion.easeOut,
      switchOutCurve: motion.easeOut,
      child: Icon(
        icon,
        key: ValueKey<String>(
          '${icon.codePoint}-${icon.fontFamily}-${icon.fontPackage}',
        ),
        size: size,
        color: color,
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        glyph,
        if (destination.activityLabel != null)
          PositionedDirectional(
            top: -2,
            end: -4,
            width: 6,
            height: 6,
            child: DecoratedBox(
              key: ValueKey(
                'echo-navigation-activity-${destination.branchIndex}',
              ),
              decoration: BoxDecoration(
                color: context.echoColors.accent,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );
  }
}

class _AnimatedDestinationLabel extends StatelessWidget {
  const _AnimatedDestinationLabel({
    required this.label,
    required this.color,
    required this.selected,
    this.style,
    this.textAlign = TextAlign.start,
    this.maxLines = 1,
  });

  final String label;
  final Color color;
  final bool selected;
  final TextStyle? style;
  final TextAlign textAlign;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final motion = context.echoMotion;
    return AnimatedDefaultTextStyle(
      duration: motion.resolve(context, motion.state),
      curve: motion.easeOut,
      style: (style ?? context.echoTypography.label).copyWith(
        color: color,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
      ),
      child: Text(
        label,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlign,
      ),
    );
  }
}
