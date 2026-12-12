import 'package:flutter/material.dart';

import '../../core/design/echo_design.dart';
import 'echo_network_status_bar.dart';
import 'echo_shell_navigation.dart';

class EchoAppShell extends StatelessWidget {
  const EchoAppShell({
    super.key,
    required this.body,
    required this.destinations,
    required this.selectedBranchIndex,
    required this.onDestinationSelected,
    required this.miniPlayer,
    required this.showMiniPlayer,
    this.showNavigation = true,
    this.networkStatus = EchoNetworkStatus.online,
    this.networkActionLabel = '重试',
    this.offlineSongCount,
    this.onOpenDownloads,
    this.onNetworkRetry,
    this.onNetworkDismiss,
  });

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
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final windowClass = context.echoBreakpoints.classify(width);
    final colors = context.echoColors;
    final networkStatusBar = EchoNetworkStatusBar(
      status: networkStatus,
      actionLabel: networkActionLabel,
      onOpenDownloads: onOpenDownloads,
      offlineSongCount: offlineSongCount,
      onRetry: onNetworkRetry,
      onDismiss: onNetworkDismiss,
      includeBottomSafeArea:
          (windowClass != EchoWindowClass.compact || !showNavigation) &&
          !showMiniPlayer,
    );

    return Scaffold(
      backgroundColor: colors.canvas,
      extendBody: windowClass == EchoWindowClass.compact,
      body: switch (windowClass) {
        EchoWindowClass.compact => _CompactShellBody(
          color: colors.canvas,
          body: body,
        ),
        EchoWindowClass.medium || EchoWindowClass.expanded => _WideShellBody(
          windowClass: windowClass,
          showNavigation: showNavigation,
          destinations: destinations,
          selectedBranchIndex: selectedBranchIndex,
          onDestinationSelected: onDestinationSelected,
          body: body,
          miniPlayer: miniPlayer,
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
                EchoMiniPlayerSlot(
                  visible: showMiniPlayer,
                  includeBottomSafeArea: !showNavigation,
                  child: miniPlayer,
                ),
                if (showNavigation)
                  EchoCompactNavigation(
                    destinations: destinations,
                    selectedBranchIndex: selectedBranchIndex,
                    onDestinationSelected: onDestinationSelected,
                  ),
              ],
            )
          : null,
    );
  }
}

class _CompactShellBody extends StatelessWidget {
  const _CompactShellBody({required this.color, required this.body});

  final Color color;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    return EchoShellObstructionScope(
      bottom: mediaQuery.padding.bottom,
      child: MediaQuery(
        data: mediaQuery.removePadding(removeBottom: true),
        child: ColoredBox(
          key: const ValueKey<String>('echo-shell-content'),
          color: color,
          child: body,
        ),
      ),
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

    return SizedBox(
      key: const ValueKey<String>('echo-mini-player-slot'),
      width: double.infinity,
      // AnimatedSize clips while revealing the slot. Once open, the card
      // can paint above its layout bounds during an upward drag.
      child: AnimatedSize(
        alignment: Alignment.topCenter,
        duration: motion.resolve(context, motion.state),
        curve: motion.easeOut,
        child: visible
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
            : const SizedBox.shrink(),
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
          )
        else if (showNavigation)
          EchoExpandedNavigationSidebar(
            destinations: destinations,
            selectedBranchIndex: selectedBranchIndex,
            onDestinationSelected: onDestinationSelected,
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
                    child: EchoShellObstructionScope(bottom: 0, child: body),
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
