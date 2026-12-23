import 'package:flutter/foundation.dart' show kIsWeb;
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
  final _underlay = SnapshotController();
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _depth.addListener(_syncUnderlay);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _syncUnderlay();
  }

  // Only freeze the stationary library, never the dock or the live portal.
  // The route can still paint one frame at depth 1. Use the Navigator's
  // actual visibility to release the texture once covered, and capture the
  // current library on the first reverse frame, before the spring moves.
  void _syncUnderlay() {
    _underlay.allowSnapshotting = !kIsWeb && _visible && _depth.value > 0;
  }

  Widget _library(Widget child) => SnapshotWidget(
    controller: _underlay,
    mode: SnapshotMode.permissive,
    autoresize: true,
    child: child,
  );

  // The edge mask may be inserted or removed as the adaptive quality changes.
  // Reparent the existing branch, including its navigator and scroll position.
  final _contentKey = GlobalKey();
  // Keep the active full-player route and its measured return target alive
  // when the mini player moves between the floating and fixed slots.
  final _compactPlayerKey = GlobalKey();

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
    _underlay.dispose();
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
      key: _compactPlayerKey,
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
        EchoWindowClass.compact => _library(
          _CompactShellBody(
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
              child: RepaintBoundary(key: _contentKey, child: widget.body),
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
          body: _library(widget.body),
          miniPlayer: compactPlayer,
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
    return Stack(
      fit: StackFit.expand,
      children: [
        scaffold,
        if (quality != null)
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

/// Source-over with the opaque canvas gives the same fade as masking the
/// entire page against the canvas, without a screen-sized offscreen pass.
class _DockEdge extends StatelessWidget {
  const _DockEdge({required this.bottom, required this.child});

  final double bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    key: const ValueKey('echo-dock-edge'),
    foregroundPainter: bottom > 0
        ? _DockFade(bottom, context.echoColors.canvas)
        : null,
    child: child,
  );
}

class _DockFade extends CustomPainter {
  const _DockFade(this.bottom, this.color);

  final double bottom;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final top = size.height - bottom - 26;
    final area = Rect.fromLTWH(0, top, size.width, 82);
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [color.withAlpha(0), color.withAlpha(0xaa), color],
      stops: const [0, .36, 1],
    ).createShader(area);
    canvas.drawRect(
      Rect.fromLTRB(0, top.clamp(0.0, size.height), size.width, size.height),
      Paint()..shader = shader,
    );
  }

  @override
  bool? hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_DockFade oldDelegate) =>
      oldDelegate.bottom != bottom || oldDelegate.color != color;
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
        if (showNavigation)
          EchoWideNavigation(
            layout: windowClass,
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
