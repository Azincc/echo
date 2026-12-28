import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design/echo_design.dart';
import '../core/utils/logger.dart';
import '../features/player/widgets/mini_player.dart';
import '../features/discover/pages/search_page.dart';
import '../features/download/pages/download_manager_page.dart';
import '../providers/api_provider.dart';
import '../providers/download_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/home_layout_provider.dart';
import '../providers/library_provider.dart';
import '../providers/offline_download_provider.dart';
import '../providers/player_provider.dart';
import 'echo_app_shell/echo_app_shell.dart';
import 'echo_app_shell/echo_network_status_bar.dart';
import 'echo_app_shell/echo_shell_navigation.dart';
import 'echo_app_shell/network_banner_provider.dart';

enum EchoBackAction {
  popRootNavigator,
  popBranchNavigator,
  switchToDiscover,
  moveAppToBackground,
}

@visibleForTesting
EchoBackAction resolveEchoBackAction({
  required bool rootCanPop,
  required bool branchCanPop,
  required int currentBranchIndex,
}) {
  if (rootCanPop) return EchoBackAction.popRootNavigator;
  if (branchCanPop) return EchoBackAction.popBranchNavigator;
  if (currentBranchIndex != discoverBranchIndex) {
    return EchoBackAction.switchToDiscover;
  }
  return EchoBackAction.moveAppToBackground;
}

const EchoShellDestination _discoverDestination = EchoShellDestination(
  branchIndex: discoverBranchIndex,
  label: '音乐流',
  icon: AppIcons.home,
  selectedIcon: AppIcons.homeFilled,
);

final _downloadsInProgressProvider = Provider.autoDispose<bool>((ref) {
  final deviceTasks = ref.watch(activeDownloadCountProvider).valueOrNull ?? 0;
  final serverTasks = ref.watch(
    offlineDownloadSummaryProvider.select((summary) => summary.active),
  );
  return deviceTasks > 0 || serverTasks > 0;
});

class MainScaffold extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;
  final List<GlobalKey<NavigatorState>> branchNavigatorKeys;

  const MainScaffold({
    super.key,
    required this.navigationShell,
    required this.branchNavigatorKeys,
    this.miniPlayerOverride,
    this.showMiniPlayerOverride,
    this.networkStatusOverride,
  });

  @visibleForTesting
  final Widget? miniPlayerOverride;

  @visibleForTesting
  final bool? showMiniPlayerOverride;

  @visibleForTesting
  final EchoNetworkStatus? networkStatusOverride;

  @override
  ConsumerState<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends ConsumerState<MainScaffold> {
  static const _logTag = 'BACK';
  static const MethodChannel _appLifecycleChannel = MethodChannel(
    'com.az1n.echoes/app_lifecycle',
  );
  late final AppLifecycleListener _backLifecycle;
  int? _lastSyncedBranchIndex;
  bool _branchFallbackScheduled = false;

  @override
  void initState() {
    super.initState();
    // AudioService can start the shared Flutter engine before an Activity
    // attaches. Android then misses the shell's initial PopScope notification.
    // Re-advertise it to each foreground Activity, even with a detail open.
    _backLifecycle = AppLifecycleListener(
      onResume: () =>
          const NavigationNotification(canHandlePop: true).dispatch(context),
    );
    _scheduleVisibleBranchSync();
  }

  @override
  void dispose() {
    _backLifecycle.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MainScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleVisibleBranchSync();
  }

  Future<void> _retryNetwork() async {
    final library = ref.read(activeLibraryProvider);
    if (library == null) {
      await context.push<void>('/login?add=true');
    } else if (library.addresses.isEmpty) {
      await context.push<void>(
        '/library/edit/${Uri.encodeComponent(library.id)}',
      );
    } else {
      await ref.read(addressPoolProvider).probeAll();
    }
  }

  void _scheduleVisibleBranchSync() {
    final currentIndex = widget.navigationShell.currentIndex;
    if (_lastSyncedBranchIndex == currentIndex) {
      return;
    }
    _lastSyncedBranchIndex = currentIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.navigationShell.currentIndex != currentIndex) return;
      _syncVisibleBranch(currentIndex);
    });
  }

  void _syncVisibleBranch(int branchIndex) {
    Logger.infoWithTag('NAV', 'branch=$branchIndex');
    _lastSyncedBranchIndex = branchIndex;
    ref.read(currentVisibleBranchIndexProvider.notifier).state = branchIndex;
  }

  void _goToBranch(int branchIndex, {bool initialLocation = false}) {
    _syncVisibleBranch(branchIndex);
    widget.navigationShell.goBranch(
      branchIndex,
      initialLocation: initialLocation,
    );
  }

  void _scheduleHiddenBranchFallback() {
    if (_branchFallbackScheduled) return;
    _branchFallbackScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _branchFallbackScheduled = false;
      if (!mounted) return;
      if (widget.navigationShell.currentIndex == libraryBranchIndex &&
          ref.read(homeLayoutProvider).libraryMerged) {
        _goToBranch(discoverBranchIndex, initialLocation: true);
      }
    });
  }

  Future<void> _handleBackPressed() async {
    final index = widget.navigationShell.currentIndex;
    final branchCount = widget.branchNavigatorKeys.length;
    Logger.infoWithTag(
      _logTag,
      'back pressed, branchIndex=$index, branchCount=$branchCount',
    );

    final rootNavigator = Navigator.of(context);
    NavigatorState? branchNavigator;
    if (index >= 0 && index < branchCount) {
      final navigatorKey = widget.branchNavigatorKeys[index];
      branchNavigator = navigatorKey.currentState;
      Logger.infoWithTag(
        _logTag,
        'navigator for branch $index: '
        'key=$navigatorKey, '
        'state=${branchNavigator != null ? "present" : "null"}, '
        'canPop=${branchNavigator?.canPop()}',
      );
    } else {
      Logger.warnWithTag(
        _logTag,
        'index $index out of range [0, $branchCount)',
      );
    }

    final action = resolveEchoBackAction(
      rootCanPop: rootNavigator.canPop(),
      branchCanPop: branchNavigator?.canPop() ?? false,
      currentBranchIndex: index,
    );

    switch (action) {
      case EchoBackAction.popRootNavigator:
        Logger.infoWithTag(_logTag, 'root navigator can pop, popping');
        await rootNavigator.maybePop();
      case EchoBackAction.popBranchNavigator:
        Logger.infoWithTag(_logTag, 'branch $index can pop, popping');
        await branchNavigator?.maybePop();
      case EchoBackAction.switchToDiscover:
        Logger.infoWithTag(
          _logTag,
          'non-home branch root reached (index=$index), switching to home tab',
        );
        _goToBranch(discoverBranchIndex);
      case EchoBackAction.moveAppToBackground:
        Logger.infoWithTag(
          _logTag,
          'home branch root reached (index=0), move app to background',
        );
        await _moveAppToBackground();
    }
  }

  Future<void> _moveAppToBackground() async {
    try {
      await _appLifecycleChannel.invokeMethod<void>('moveTaskToBack');
      Logger.infoWithTag(_logTag, 'moveTaskToBack invoked');
    } on MissingPluginException {
      // Ignore on non-Android platforms where this channel is not implemented.
      Logger.warnWithTag(_logTag, 'moveTaskToBack channel missing');
    } on PlatformException {
      // Keep app state unchanged if moving to background fails.
      Logger.warnWithTag(_logTag, 'moveTaskToBack invoke failed');
    }
  }

  @override
  Widget build(BuildContext context) {
    _scheduleVisibleBranchSync();
    final bool hasMiniPlayer = widget.showMiniPlayerOverride != null
        ? widget.showMiniPlayerOverride!
        : ref.watch(
            playerProvider.select((state) => state.currentSong != null),
          );
    final libraryMerged = ref.watch(
      homeLayoutProvider.select((layout) => layout.libraryMerged),
    );
    final showNavigation =
        ref.watch(homeLayoutReadyProvider).hasValue && !libraryMerged;
    final hasDownloads =
        showNavigation && ref.watch(_downloadsInProgressProvider);
    final EchoNetworkStatus networkStatus =
        widget.networkStatusOverride ?? ref.watch(networkBannerProvider);

    final liveStatus = widget.networkStatusOverride == null;
    final library = liveStatus && networkStatus != EchoNetworkStatus.online
        ? ref.watch(activeLibraryProvider)
        : null;
    final localCount =
        library != null && networkStatus == EchoNetworkStatus.offline
        ? ref.watch(
            playableDownloadsProvider(
              library.id,
            ).select((songs) => songs.valueOrNull?.length),
          )
        : null;
    final actionLabel = switch (library) {
      null => '设置音乐库',
      _ when library.addresses.isEmpty => '配置线路',
      _ => '重试',
    };
    final currentBranchIndex = widget.navigationShell.currentIndex;
    if (libraryMerged && currentBranchIndex == libraryBranchIndex) {
      _scheduleHiddenBranchFallback();
    }

    return PopScope<void>(
      // Even on a branch root, the shell handles back (switch tab or background).
      // Advertise this ahead of time to Android's OnBackInvokedDispatcher.
      canPop: false,
      child: BackButtonListener(
        onBackButtonPressed: () async {
          await _handleBackPressed();
          return true;
        },
        child: EchoAppShell(
          // Let a detail push reaffirm back handling. A retained branch
          // with just its root must never turn off the shell's back handler.
          body: NotificationListener<NavigationNotification>(
            onNotification: (notification) => !notification.canHandlePop,
            child: widget.navigationShell,
          ),
          onSearch: () {
            final branch =
                widget.branchNavigatorKeys[currentBranchIndex].currentState;
            (branch ?? Navigator.of(context)).push<void>(
              EchoPageRoute<void>(
                context: context,
                builder: (_) => const SearchPage(),
              ),
            );
          },
          destinations: [
            _discoverDestination,
            EchoShellDestination(
              branchIndex: libraryBranchIndex,
              label: '我的',
              icon: AppIcons.library,
              selectedIcon: AppIcons.libraryFilled,
              activityLabel: hasDownloads ? '有下载任务进行中' : null,
            ),
          ],
          showNavigation: showNavigation,
          selectedBranchIndex: currentBranchIndex,
          onDestinationSelected: (branchIndex) {
            _goToBranch(
              branchIndex,
              initialLocation: branchIndex == currentBranchIndex,
            );
          },
          miniPlayer: widget.miniPlayerOverride ?? const MiniPlayer(),
          showMiniPlayer: hasMiniPlayer,
          networkStatus: networkStatus,
          networkActionLabel: actionLabel,
          offlineSongCount: localCount,
          onOpenDownloads: localCount == null || localCount == 0
              ? null
              : () {
                  ref.read(networkBannerProvider.notifier).dismiss();
                  final branch = widget
                      .branchNavigatorKeys[currentBranchIndex]
                      .currentState;
                  (branch ?? Navigator.of(context)).push<void>(
                    EchoPageRoute<void>(
                      context: context,
                      builder: (_) => const DownloadManagerPage(),
                    ),
                  );
                },
          onNetworkRetry: liveStatus ? _retryNetwork : null,
          onNetworkDismiss: liveStatus
              ? () => ref.read(networkBannerProvider.notifier).dismiss()
              : null,
        ),
      ),
    );
  }
}
