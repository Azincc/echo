import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/logger.dart';
import '../providers/navigation_provider.dart';
import '../providers/server_availability_provider.dart';

typedef VisibleRemoteRetryCondition = bool Function(WidgetRef ref);
typedef VisibleRemoteRetryAction = FutureOr<void> Function(WidgetRef ref);

class VisibleRemoteRetryScope extends ConsumerStatefulWidget {
  const VisibleRemoteRetryScope({
    super.key,
    required this.child,
    required this.shouldRetry,
    required this.onRetry,
    required this.debugLabel,
    this.branchIndex,
    this.isLoading = false,
    this.requestKey,
  });

  final Widget child;
  final VisibleRemoteRetryCondition shouldRetry;
  final VisibleRemoteRetryAction onRetry;
  final String debugLabel;
  final int? branchIndex;
  final bool isLoading;
  final Object? requestKey;

  @override
  ConsumerState<VisibleRemoteRetryScope> createState() =>
      _VisibleRemoteRetryScopeState();
}

class _VisibleRemoteRetryScopeState
    extends ConsumerState<VisibleRemoteRetryScope> {
  String? _pendingRetryLibrary;
  bool _checkScheduled = false;
  bool _retryInProgress = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(serverAvailabilityProvider, (previous, current) {
      final libraryId = current.libraryId;
      if (libraryId == null ||
          previous?.libraryId != libraryId ||
          current.status != ServerAvailability.healthy) {
        _pendingRetryLibrary = null;
        return;
      }
      if (previous!.status == ServerAvailability.healthy || !_isPageVisible()) {
        return;
      }
      _pendingRetryLibrary = libraryId;
      _scheduleCheck();
    });
  }

  @override
  void didUpdateWidget(VisibleRemoteRetryScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.requestKey != widget.requestKey) _pendingRetryLibrary = null;
    if (_pendingRetryLibrary != null && !widget.isLoading) _scheduleCheck();
  }

  void _scheduleCheck() {
    if (_checkScheduled) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      final libraryId = _pendingRetryLibrary;
      if (!mounted || libraryId == null) return;
      if (ref.read(serverAvailabilityProvider).libraryId != libraryId ||
          !_isPageVisible()) {
        _pendingRetryLibrary = null;
        return;
      }
      // The request started before recovery may finish after the health probe.
      if (widget.isLoading || _retryInProgress) return;
      _pendingRetryLibrary = null;
      if (widget.shouldRetry(ref)) unawaited(_retry());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _retry() async {
    _retryInProgress = true;
    final label = widget.debugLabel;
    Logger.infoWithTag(
      'PAGE_RETRY',
      'retry visible page $label after server recovery',
    );
    try {
      await widget.onRetry(ref);
    } catch (e, stackTrace) {
      Logger.warnWithTag('PAGE_RETRY', 'retry visible page failed: $label', e);
      Logger.debugWithTag(
        'PAGE_RETRY',
        'retry visible page stackTrace: $label',
        null,
        stackTrace,
      );
    } finally {
      _retryInProgress = false;
      if (mounted && _pendingRetryLibrary != null) _scheduleCheck();
    }
  }

  bool _isPageVisible() {
    final route = ModalRoute.of(context);
    if (!TickerMode.valuesOf(context).enabled ||
        (route != null && !route.isCurrent)) {
      return false;
    }
    final branchIndex = widget.branchIndex;
    if (branchIndex == null) {
      return true;
    }
    return ref.read(currentVisibleBranchIndexProvider) == branchIndex;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
