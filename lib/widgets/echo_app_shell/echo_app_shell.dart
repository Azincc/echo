import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../core/design/echo_design.dart';
import '../../features/player/widgets/player_motion.dart';
import 'echo_network_status_bar.dart';
import 'echo_shell_navigation.dart';

class EchoAppShell extends StatefulWidget {
  const EchoAppShell({
    super.key,
    required this.body,
    required this.destinations,
    required this.selectedBranchIndex,
    required this.onDestinationSelected,
    required this.miniPlayer,
    required this.showMiniPlayer,
    this.showNavigation = true,
    this.onSearch,
    this.networkStatus = EchoNetworkStatus.online,
    this.networkActionLabel = '重试',
    this.offlineSongCount,
    this.onOpenDownloads,
    this.onNetworkRetry,
    this.onNetworkDismiss,
  });

  final VoidCallback? onSearch;
  final Widget body;
  final List<EchoShellDestination> destinations;
  final int selectedBranchIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget miniPlayer;
  final bool showMiniPlayer;
  final bool showNavigation;
  final EchoNetworkStatus networkStatus;
  final String networkActionLabel;
  final int? offlineSongCount;
  final VoidCallback? onOpenDownloads;
  final VoidCallback? onNetworkRetry;
  final VoidCallback? onNetworkDismiss;

  @override
  State<EchoAppShell> createState() => _EchoAppShellState();
}

class _EchoAppShellState extends State<EchoAppShell> {
  final _depth = PlayerDepthController();

  bool _needsBaseline = true;
  final _minimize = GlassTabBarMinimizeController(
    behavior: GlassBarMinimizeBehavior.onScrollDown,
  );

  @override
  void didUpdateWidget(EchoAppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedBranchIndex != widget.selectedBranchIndex ||
        !widget.showNavigation ||
        !widget.showMiniPlayer ||
        widget.networkStatus != EchoNetworkStatus.online) {
      _needsBaseline = true;
      _minimize.expand();
    }
  }

  @override
  void dispose() {
    _minimize.dispose();
    _depth.dispose();
    super.dispose();
  }

  void _trackScroll(ScrollNotification notice) {
    final metrics = notice.metrics;
    if (metrics.axis != Axis.vertical) return;
    // expand() clears the travel accumulator, but retains the previous tab's
    // pixels. Seed from this list before counting its very first drag delta.
    if (_needsBaseline &&
        (notice is ScrollStartNotification ||
            notice is ScrollUpdateNotification)) {
      final delta = notice is ScrollUpdateNotification
          ? notice.scrollDelta
          : null;
      _minimize.handleSample(
        GlassTabBarScrollSample(
          pixels: metrics.pixels - (delta ?? 0),
          minScrollExtent: metrics.minScrollExtent,
          maxScrollExtent: metrics.maxScrollExtent,
          viewportDimension: metrics.viewportDimension,
          direction: ScrollDirection.idle,
          outOfRange: metrics.outOfRange,
        ),
      );
      _needsBaseline = false;
    }
    _minimize.handleNotification(notice);
  }

  void _select(int branch) {
    if (branch != widget.selectedBranchIndex) {
      EchoHaptics.play(context, EchoHaptic.selection);
    }
    _minimize.expand();
    widget.onDestinationSelected(branch);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final windowClass = context.echoBreakpoints.classify(width);
    final colors = context.echoColors;
    final showNavigation = widget.showNavigation;
    final showMiniPlayer = widget.showMiniPlayer;
    final compactPlayer = PlayerDepthScope(
      controller: _depth,
      child: widget.miniPlayer,
    );
    final quality =
        windowClass == EchoWindowClass.compact &&
            showNavigation &&
            width >= 320 &&
            MediaQuery.textScalerOf(context).scale(12) <= 16 &&
            !MediaQuery.accessibleNavigationOf(context) &&
            widget.destinations.any(
              (d) => d.branchIndex == widget.selectedBranchIndex,
            )
        ? EchoGlass.qualityOf(context)
        : null;
    final networkStatusBar = EchoNetworkStatusBar(
      status: widget.networkStatus,
      actionLabel: widget.networkActionLabel,
      onOpenDownloads: widget.onOpenDownloads,
      offlineSongCount: widget.offlineSongCount,
      onRetry: widget.onNetworkRetry,
      onDismiss: widget.onNetworkDismiss,
      includeBottomSafeArea:
          (windowClass != EchoWindowClass.compact || !showNavigation) &&
          !showMiniPlayer,
    );

    final floating = quality != null;
    // The scaffold measures the largest dock once. A changing glass pill
    // must never translate into 60 Hz relayouts of the scrollable beneath.
    final scaffold = Scaffold(
      backgroundColor: colors.canvas,
      extendBody: windowClass == EchoWindowClass.compact,
      body: switch (windowClass) {
        EchoWindowClass.compact => _CompactShellBody(
          color: colors.canvas,
          minimize: floating ? _minimize : null,
          fadePlayerEdge: !showNavigation && showMiniPlayer,
          hasDockSearch: floating && widget.onSearch != null,
          body: NotificationListener<ScrollNotification>(
            onNotification: (notice) {
              if (notice.depth == 0 &&
                  quality != null &&
                  showMiniPlayer &&
                  widget.networkStatus == EchoNetworkStatus.online &&
                  EchoGlassDock.canFold(
                    context,
                    widget.destinations.length,
                    hasSearch: widget.onSearch != null,
                  )) {
                _trackScroll(notice);
              }
              return false;
            },
            child: ValueListenableBuilder<double>(
              valueListenable: _depth,
              child: widget.body,
              builder: (context, t, child) => Transform.scale(
                scale: context.echoReduceMotion ? 1 : 1 - .04 * t,
                child: child,
              ),
            ),
          ),
        ),
        EchoWindowClass.medium || EchoWindowClass.expanded => _WideShellBody(
          windowClass: windowClass,
          showNavigation: showNavigation,
          destinations: widget.destinations,
          selectedBranchIndex: widget.selectedBranchIndex,
          onDestinationSelected: _select,
          onSearch: showNavigation ? widget.onSearch : null,
          body: widget.body,
          miniPlayer: widget.miniPlayer,
          showMiniPlayer: showMiniPlayer,
          networkStatusBar: networkStatusBar,
        ),
      },
      bottomNavigationBar: windowClass == EchoWindowClass.compact
          ? Column(
              key: const ValueKey<String>('echo-compact-bottom-chrome'),
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                networkStatusBar,
                if (quality != null)
                  SizedBox(
                    height: EchoGlassDock.reservedHeight(
                      context,
                      showMiniPlayer,
                    ),
                  )
                else ...[
                  EchoMiniPlayerSlot(
                    visible: showMiniPlayer,
                    includeBottomSafeArea: !showNavigation,
                    child: compactPlayer,
                  ),
                  if (showNavigation)
                    EchoDockRetreat(
                      depth: _depth,
                      child: EchoCompactNavigation(
                        destinations: widget.destinations,
                        selectedBranchIndex: widget.selectedBranchIndex,
                        onDestinationSelected: _select,
                      ),
                    ),
                ],
              ],
            )
          : null,
    );
    if (quality == null) return scaffold;
    return Stack(
      fit: StackFit.expand,
      children: [
        scaffold,
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Material(
            type: MaterialType.transparency,
            child: EchoGlassDock(
              playerDepth: _depth,
              quality: quality,
              onSearch: widget.onSearch,
              destinations: widget.destinations,
              selectedBranchIndex: widget.selectedBranchIndex,
              onDestinationSelected: _select,
              miniPlayer: showMiniPlayer ? compactPlayer : null,
              minimize: _minimize,
            ),
          ),
        ),
      ],
    );
  }
}

class _CompactShellBody extends StatelessWidget {
  const _CompactShellBody({
    required this.color,
    required this.body,
    required this.hasDockSearch,
    required this.fadePlayerEdge,
    required this.minimize,
  });

  final bool hasDockSearch;
  final bool fadePlayerEdge;
  final GlassTabBarMinimizeController? minimize;

  final Color color;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    return EchoShellObstructionScope(
      bottom: mediaQuery.padding.bottom,
      hasDockSearch: hasDockSearch,
      child: MediaQuery(
        data: mediaQuery.removePadding(removeBottom: true),
        child: ColoredBox(
          key: const ValueKey<String>('echo-shell-content'),
          color: color,
          child: minimize == null
              ? _DockEdge(
                  bottom: fadePlayerEdge ? mediaQuery.padding.bottom : 0,
                  child: body,
                )
              : ListenableBuilder(
                  listenable: minimize!,
                  child: body,
                  builder: (context, child) => TweenAnimationBuilder<double>(
                    tween: Tween(end: minimize!.minimized ? 1.0 : 0.0),
                    duration: context.echoMotion.resolve(
                      context,
                      context.echoMotion.scene,
                    ),
                    curve: Curves.easeInOutCubic,
                    child: child,
                    builder: (context, fold, child) => _DockEdge(
                      bottom:
                          mediaQuery.padding.bottom -
                          EchoGlassDock.railTop(fold: 0) +
                          EchoGlassDock.railTop(fold: fold),
                      child: child!,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Alpha only. Let a trace of moving artwork reach the glass while fading
/// labels before they pass under any playback or navigation controls.
class _DockEdge extends StatelessWidget {
  const _DockEdge({required this.bottom, required this.child});

  final double bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (bottom <= 0) return child;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) {
        final edge = bounds.bottom - bottom;
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0x55ffffff), Color(0x00ffffff)],
          stops: [0, .36, 1],
        ).createShader(Rect.fromLTWH(0, edge - 26, bounds.width, 82));
      },
      child: child,
    );
  }
}

class EchoMiniPlayerSlot extends StatelessWidget {
  const EchoMiniPlayerSlot({
    super.key,
    required this.visible,
    required this.child,
    this.includeBottomSafeArea = true,
  });

  final bool visible;
  final Widget child;
  final bool includeBottomSafeArea;

  @override
  Widget build(BuildContext context) {
    final motion = context.echoMotion;
    final spacing = context.echoSpacing;

    final duration = motion.resolve(context, motion.state);
    final content = visible
        ? Listener(
            key: const ValueKey<String>('echo-mini-player-pointer-shield'),
            behavior: HitTestBehavior.opaque,
            child: SafeArea(
              top: false,
              bottom: includeBottomSafeArea,
              child: Padding(
                key: const ValueKey<String>('echo-mini-player-chrome'),
                padding: EdgeInsets.fromLTRB(
                  spacing.sm,
                  spacing.xs,
                  spacing.sm,
                  spacing.xxs,
                ),
                child: child,
              ),
            ),
          )
        : const SizedBox.shrink();
    return SizedBox(
      key: const ValueKey<String>('echo-mini-player-slot'),
      width: double.infinity,
      // Zero-duration size animations can request a relayout while measuring.
      child: duration == Duration.zero
          ? content
          : AnimatedSize(
              alignment: Alignment.topCenter,
              duration: duration,
              curve: motion.easeOut,
              child: content,
            ),
    );
  }
}

class _WideShellBody extends StatelessWidget {
  const _WideShellBody({
    required this.windowClass,
    required this.showNavigation,
    required this.destinations,
    required this.selectedBranchIndex,
    required this.onDestinationSelected,
    required this.onSearch,
    required this.body,
    required this.miniPlayer,
    required this.showMiniPlayer,
    required this.networkStatusBar,
  });

  final EchoWindowClass windowClass;
  final bool showNavigation;
  final List<EchoShellDestination> destinations;
  final int selectedBranchIndex;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback? onSearch;
  final Widget body;
  final Widget miniPlayer;
  final bool showMiniPlayer;
  final Widget networkStatusBar;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        if (showNavigation && windowClass == EchoWindowClass.medium)
          EchoMediumNavigationRail(
            destinations: destinations,
            selectedBranchIndex: selectedBranchIndex,
            onDestinationSelected: onDestinationSelected,
            onSearch: onSearch,
          )
        else if (showNavigation)
          EchoExpandedNavigationSidebar(
            destinations: destinations,
            selectedBranchIndex: selectedBranchIndex,
            onDestinationSelected: onDestinationSelected,
            onSearch: onSearch,
          ),
        Expanded(
          child: Column(
            children: <Widget>[
              Expanded(
                child: ColoredBox(
                  key: const ValueKey<String>('echo-shell-content'),
                  color: context.echoColors.canvas,
                  // Keep a branch Navigator's modal barrier from hiding the
                  // navigation rail that paints before it in the same row.
                  child: Semantics(
                    container: true,
                    explicitChildNodes: true,
                    child: EchoShellObstructionScope(
                      bottom: 0,
                      hasDockSearch: onSearch != null,
                      child: body,
                    ),
                  ),
                ),
              ),
              networkStatusBar,
              EchoMiniPlayerSlot(visible: showMiniPlayer, child: miniPlayer),
            ],
          ),
        ),
      ],
    );
  }
}
