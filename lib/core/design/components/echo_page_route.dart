import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utils/logger.dart';
import '../echo_context.dart';

/// Echo's spatial page transition for imperative navigation.
///
/// The route resolves its durations before it is pushed, so a system request
/// for reduced motion becomes an actual jump cut instead of an invisible wait.
class EchoPageRoute<T> extends MaterialPageRoute<T> {
  EchoPageRoute({
    required BuildContext context,
    required super.builder,
    super.settings,
    super.fullscreenDialog,
  }) : _android = Theme.of(context).platform == TargetPlatform.android,
       transitionDuration = context.echoMotion.resolve(
         context,
         context.echoMotion.scene,
       ),
       _reverseDuration = context.echoMotion.resolve(
         context,
         context.echoMotion.state,
       );

  @override
  final Duration transitionDuration;

  final Duration _reverseDuration;
  final bool _android;

  @override
  Duration get reverseTransitionDuration =>
      _releasedPageTransform == null ? _reverseDuration : transitionDuration;

  // The route controller is authoritative even on the Hero layout frame,
  // when ModalRoute.animation temporarily reports a completed animation.
  bool _entered = false;

  static bool isEntering(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_EchoEntrance>()?.entering ??
      false;

  bool _hasArtworkFlight = false;
  Matrix4? _releasedPageTransform;
  bool _backGestureActive = false;
  bool _holdsUserGesture = false;
  bool _popping = false;
  bool _deferGestureRelease = false;
  bool _disposed = false;
  int _gestureGeneration = 0;
  bool _startAcceptedInCurrentTurn = false;
  AnimationStatusListener? _userGestureSettleListener;
  _EchoBackGestureObserver? _backGestureObserver;
  ValueListenable<TickerModeData>? _tickerModeNotifier;
  Animation<double>? _parentSecondaryAnimation;

  // Android swaps the entire transition tree for predictive back. Only the
  // route handling that gesture should switch. In particular, dragging the
  // player must not reparent the library underneath it. Cupertino gestures
  // are driven by the Navigator rather than handleStartBackGesture.
  @override
  bool get popGestureInProgress => _android
      ? _holdsUserGesture || _releasedPageTransform != null
      : super.popGestureInProgress;

  void _attachBackGestureGuards() {
    if (_backGestureObserver == null) {
      final observer = _EchoBackGestureObserver(
        onStartBackGesture: _handleBindingStartBackGesture,
        onLifecycleStateChanged: _handleAppLifecycleStateChanged,
      );
      _backGestureObserver = observer;
      WidgetsBinding.instance.addObserver(observer);
    }
    final nav = navigator;
    if (nav != null && nav.mounted) {
      if (_tickerModeNotifier == null) {
        final notifier = TickerMode.getValuesNotifier(nav.context);
        _tickerModeNotifier = notifier;
        notifier.addListener(_handleTickerModeChanged);
      }
      if (_parentSecondaryAnimation == null) {
        final secondary = ModalRoute.of(nav.context)?.secondaryAnimation;
        if (secondary != null) {
          _parentSecondaryAnimation = secondary;
          secondary.addListener(_handleParentSecondaryChanged);
        }
      }
    }
  }

  void _detachBackGestureObserver() {
    final observer = _backGestureObserver;
    if (observer == null) return;
    _backGestureObserver = null;
    WidgetsBinding.instance.removeObserver(observer);
  }

  void _detachNavigationGuards() {
    final notifier = _tickerModeNotifier;
    if (notifier != null) {
      _tickerModeNotifier = null;
      notifier.removeListener(_handleTickerModeChanged);
    }
    final secondary = _parentSecondaryAnimation;
    if (secondary != null) {
      _parentSecondaryAnimation = null;
      secondary.removeListener(_handleParentSecondaryChanged);
    }
  }

  void _detachSettleListener() {
    final listener = _userGestureSettleListener;
    if (listener == null) return;
    _userGestureSettleListener = null;
    controller?.removeStatusListener(listener);
  }

  void _releaseUserGesture() {
    _detachSettleListener();
    _detachNavigationGuards();
    if (!_holdsUserGesture) return;
    _holdsUserGesture = false;
    final nav = navigator;
    if (nav != null && nav.mounted) {
      nav.didStopUserGesture();
    }
  }

  void _releaseOrTrackUserGesture() {
    if (_deferGestureRelease || !_holdsUserGesture) return;
    final anim = controller;
    if (!_disposed && anim != null && anim.isAnimating) {
      _detachSettleListener();
      void settled(AnimationStatus status) {
        if (status.isAnimating) return;
        _releaseUserGesture();
      }

      _userGestureSettleListener = settled;
      anim.addStatusListener(settled);
      return;
    }
    _releaseUserGesture();
  }

  void _handleBindingStartBackGesture(PredictiveBackEvent backEvent) {
    if (_startAcceptedInCurrentTurn) return;
    final seenGeneration = _gestureGeneration;
    scheduleMicrotask(() {
      if (!_disposed &&
          _backGestureActive &&
          _gestureGeneration == seenGeneration &&
          !_startAcceptedInCurrentTurn) {
        _recoverOrphanedBackGesture(snapImmediately: false);
      }
    });
  }

  void _handleAppLifecycleStateChanged(AppLifecycleState state) {
    if (!_backGestureActive) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _recoverOrphanedBackGesture(snapImmediately: false);
    }
  }

  void _handleTickerModeChanged() {
    if (_tickerModeNotifier?.value.enabled ?? true) return;
    _recoverOrphanedBackGesture(snapImmediately: true);
  }

  void _handleParentSecondaryChanged() {
    final nav = navigator;
    if (nav == null || !nav.mounted) return;
    final parent = ModalRoute.of(nav.context);
    if (parent != null && !parent.isCurrent) {
      _recoverOrphanedBackGesture(snapImmediately: true);
    }
  }

  void _recoverOrphanedBackGesture({required bool snapImmediately}) {
    _backGestureActive = false;
    _detachBackGestureObserver();
    final anim = controller;
    var snappedStatic = false;
    if (!_disposed && anim != null) {
      if (snapImmediately || !isCurrent) {
        if (anim.status == AnimationStatus.reverse) {
          anim.value = anim.lowerBound;
        } else if (isActive) {
          anim.value = anim.upperBound;
        }
        snappedStatic = true;
      } else if (isActive) {
        if (!anim.isCompleted) {
          anim.forward();
        } else {
          snappedStatic = true;
        }
      }
    }
    if (snapImmediately || !isCurrent) {
      _releaseUserGesture();
    } else {
      _releaseOrTrackUserGesture();
    }
    if (snappedStatic && !_disposed && isActive) {
      changedInternalState();
    }
  }

  @override
  void handleStartBackGesture({double progress = 0.0}) {
    assert(isCurrent);
    if (_disposed || !isCurrent) return;
    _detachSettleListener();
    _gestureGeneration += 1;
    _startAcceptedInCurrentTurn = true;
    scheduleMicrotask(() => _startAcceptedInCurrentTurn = false);
    controller?.value = progress;
    if (!_holdsUserGesture) {
      final nav = navigator;
      if (nav != null && nav.mounted) {
        _holdsUserGesture = true;
        nav.didStartUserGesture();
      }
    }
    _backGestureActive = true;
    _attachBackGestureGuards();
  }

  @override
  void handleUpdateBackGestureProgress({required double progress}) {
    if (_disposed || !isCurrent || !_backGestureActive) return;
    controller?.value = progress;
  }

  @override
  void handleCancelBackGesture() {
    if (!_backGestureActive) return;
    _backGestureActive = false;
    _detachBackGestureObserver();
    final anim = controller;
    if (!_disposed && anim != null) {
      if (isCurrent) {
        if (!anim.isCompleted) {
          anim.forward();
        }
      } else if (isActive) {
        anim.value = anim.upperBound;
      }
    }
    _releaseOrTrackUserGesture();
  }

  @override
  void handleCommitBackGesture() {
    if (!_backGestureActive) return;
    _backGestureActive = false;
    _detachBackGestureObserver();
    final page = subtreeContext?.findRenderObject();
    final overlay = navigator?.overlay?.context.findRenderObject();
    final anim = controller;
    if (_hasArtworkFlight &&
        isCurrent &&
        _holdsUserGesture &&
        reverseTransitionDuration != Duration.zero &&
        anim != null &&
        page is RenderBox &&
        overlay is RenderBox &&
        page.attached &&
        overlay.attached &&
        page.hasSize &&
        overlay.hasSize) {
      _releasedPageTransform = page.getTransformTo(overlay);
      // The framework skips starting a Hero when a pop is still interactive.
      // Hand off to a full reverse animation, even after a full-width drag.
      final nav = navigator!;
      _releaseUserGesture();
      anim.value = anim.upperBound;
      nav.pop();
      if (isCurrent) {
        _releasedPageTransform = null;
        changedInternalState();
      }
      return;
    }

    if (!_disposed && isCurrent) {
      _deferGestureRelease = true;
      try {
        navigator?.pop();
        if (anim != null && anim.isAnimating) {
          anim.reverse(from: anim.upperBound);
        }
      } finally {
        _deferGestureRelease = false;
      }
    }
    _releaseOrTrackUserGesture();
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    if (nextRoute != null &&
        isActive &&
        (_backGestureActive || _holdsUserGesture)) {
      _recoverOrphanedBackGesture(snapImmediately: true);
    }
    super.didChangeNext(nextRoute);
  }

  @override
  bool didPop(T? result) {
    _backGestureActive = false;
    _detachBackGestureObserver();
    _popping = true;
    final popped = super.didPop(result);
    _popping = false;
    if (!popped && !_disposed && isCurrent) {
      final anim = controller;
      if (anim != null && !anim.isCompleted) {
        anim.forward();
      }
    }
    _releaseOrTrackUserGesture();
    return popped;
  }

  // The builder can run again when inherited state changes. Only record the
  // first presentation, and never include route arguments or media names.
  Type? _pageType;

  @override
  Widget buildContent(BuildContext context) {
    final page = super.buildContent(context);
    if (_pageType == null) {
      _pageType = page.runtimeType;
      Logger.infoWithTag('NAV', 'open page=$_pageType');
    }
    return page;
  }

  @override
  void didComplete(T? result) {
    if (_pageType != null) Logger.infoWithTag('NAV', 'close page=$_pageType');
    _backGestureActive = false;
    _detachBackGestureObserver();
    if (_popping) {
      _releaseOrTrackUserGesture();
    } else {
      _releaseUserGesture();
    }
    super.didComplete(result);
  }

  @override
  void dispose() {
    _disposed = true;
    _backGestureActive = false;
    _detachBackGestureObserver();
    _releaseUserGesture();
    super.dispose();
  }

  // The Hero animation is 0 at the list and 1 at the detail, including during
  // an interactive pop. Interpolate the clip, not the already clipped image.
  static Widget _artworkFrame(
    Animation<double> animation,
    Widget thumbnail,
    Widget detail,
  ) {
    if (thumbnail is! ClipRRect ||
        detail is! ClipRRect ||
        thumbnail.borderRadius == detail.borderRadius) {
      return thumbnail;
    }
    return AnimatedBuilder(
      animation: animation,
      child: thumbnail.child,
      builder: (_, child) => ClipRRect(
        borderRadius: BorderRadiusGeometry.lerp(
          thumbnail.borderRadius,
          detail.borderRadius,
          animation.value,
        )!,
        clipBehavior: thumbnail.clipBehavior,
        child: child,
      ),
    );
  }

  /// Uses the decoded list thumbnail for both legs of a detail artwork flight.
  static Widget artworkFlightShuttle(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) {
    final entering = direction == HeroFlightDirection.push;
    final detail = entering ? to : from;
    final thumbnail = _artworkFrame(
      animation,
      ((entering ? from : to).widget as Hero).child,
      (detail.widget as Hero).child,
    );
    final route = ModalRoute.of(detail);
    if (route is! EchoPageRoute ||
        Theme.of(context).platform != TargetPlatform.android) {
      return thumbnail;
    }
    if (entering) {
      route._hasArtworkFlight = true;
      return thumbnail;
    }
    final transform = route._releasedPageTransform;
    if (transform == null) return thumbnail;

    // Hero measures in page coordinates. Its first frame must also include
    // the outer translation and scale from the last painted preview frame.
    final pageObject = route.subtreeContext?.findRenderObject();
    final box = from.findRenderObject();
    if (pageObject is! RenderBox ||
        box is! RenderBox ||
        !pageObject.attached ||
        !box.attached ||
        !box.hasSize) {
      return thumbnail;
    }
    final bounds = MatrixUtils.transformRect(
      box.getTransformTo(pageObject),
      Offset.zero & box.size,
    );
    if (bounds.isEmpty) return thumbnail;
    final held = MatrixUtils.transformRect(transform, bounds);
    if (!held.isFinite || held.isEmpty) return thumbnail;
    final offset = held.topLeft - bounds.topLeft;
    final scaleDelta = held.width / bounds.width - 1;
    return AnimatedBuilder(
      animation: animation,
      child: thumbnail,
      builder: (_, child) => Transform.translate(
        offset: offset * animation.value,
        child: Transform.scale(
          alignment: Alignment.topLeft,
          scale: 1 + scaleDelta * animation.value,
          child: child,
        ),
      ),
    );
  }

  @override
  bool get popGestureEnabled {
    if (!super.popGestureEnabled) return false;
    final nav = navigator;
    if (nav == null) return false;
    final context = nav.context;
    final parent = ModalRoute.of(context);
    // Android delivers the gesture to observers on retained branch navigators too.
    return TickerMode.getValuesNotifier(context).value.enabled &&
        (parent == null ||
            (parent.isCurrent && !parent.willHandlePopInternally));
  }

  // Echo pages already keep their own cover transition mounted below.
  // Delegating a second wrapper at the first nonzero frame would move the
  // previous page's GlobalKey and rebuild its entire inherited subtree.
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      _android ? null : _coveredPageTransition;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Once revealed, keep the content intact through interactive backs,
    // canceled pops and later pushes.
    if (controller!.isCompleted) _entered = true;
    // Delay the Android fade until the previous page's labels are gone.
    // Interactive back and iOS keep the platform's exact gesture progress.
    final entering =
        Theme.of(context).platform == TargetPlatform.android &&
            !context.echoReduceMotion &&
            !popGestureInProgress
        ? animation.drive(CurveTween(curve: const Interval(.18, 1)))
        : animation;
    return super.buildTransitions(
      context,
      entering,
      kAlwaysDismissedAnimation,
      _coveredPageTransition(
        context,
        animation,
        secondaryAnimation,
        allowSnapshotting,
        _EchoEntrance(
          entering: !_entered && transitionDuration != Duration.zero,
          child: child,
        ),
      ),
    );
  }

  static Widget _coveredPageTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    final content = child ?? const SizedBox.shrink();
    if (context.echoReduceMotion) return content;
    // Android fades the incoming page. Fade the outgoing text into the
    // canvas first, while retaining Echo's shorter parallax and a fully
    // visible destination during an interactive predictive-back gesture.
    if (Theme.of(context).platform == TargetPlatform.android) {
      return ColoredBox(
        color: context.echoColors.canvas,
        child: ValueListenableBuilder<bool>(
          valueListenable: Navigator.of(context).userGestureInProgressNotifier,
          child: SlideTransition(
            position: secondaryAnimation.drive(
              Tween<Offset>(begin: Offset.zero, end: const Offset(-.025, 0)),
            ),
            textDirection: Directionality.of(context),
            child: content,
          ),
          builder: (context, interactive, page) => DualTransitionBuilder(
            animation: ReverseAnimation(secondaryAnimation),
            forwardBuilder: (context, reveal, child) => FadeTransition(
              opacity: interactive
                  ? kAlwaysCompleteAnimation
                  : reveal.drive(
                      CurveTween(
                        curve: const Interval(.22, .82, curve: Curves.easeOut),
                      ),
                    ),
              child: child,
            ),
            reverseBuilder: (context, cover, child) => FadeTransition(
              opacity: interactive
                  ? kAlwaysCompleteAnimation
                  : ReverseAnimation(
                      cover.drive(
                        CurveTween(
                          curve: const Interval(0, .18, curve: Curves.easeOut),
                        ),
                      ),
                    ),
              child: child,
            ),
            child: page,
          ),
        ),
      );
    }
    return SlideTransition(
      position: secondaryAnimation.drive(
        Tween<Offset>(begin: Offset.zero, end: const Offset(-0.025, 0)),
      ),
      textDirection: Directionality.of(context),
      child: DecoratedBoxTransition(
        position: DecorationPosition.foreground,
        decoration: secondaryAnimation.drive(
          DecorationTween(
            begin: const BoxDecoration(color: Color(0x00000000)),
            end: const BoxDecoration(color: Color(0x19000000)),
          ),
        ),
        child: content,
      ),
    );
  }
}

class _EchoEntrance extends InheritedWidget {
  const _EchoEntrance({required this.entering, required super.child});

  final bool entering;

  @override
  bool updateShouldNotify(_EchoEntrance oldWidget) =>
      entering != oldWidget.entering;
}

/// Declarative counterpart used by GoRouter page builders.
class EchoTransitionPage<T> extends Page<T> {
  const EchoTransitionPage({
    required this.child,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  });

  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) {
    return EchoPageRoute<T>(
      context: context,
      settings: this,
      builder: (context) {
        final page = ModalRoute.settingsOf(context)! as EchoTransitionPage<T>;
        return page.child;
      },
    );
  }
}

class _EchoBackGestureObserver with WidgetsBindingObserver {
  _EchoBackGestureObserver({
    required this.onStartBackGesture,
    required this.onLifecycleStateChanged,
  });

  final void Function(PredictiveBackEvent backEvent) onStartBackGesture;
  final void Function(AppLifecycleState state) onLifecycleStateChanged;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    onStartBackGesture(backEvent);
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    onLifecycleStateChanged(state);
  }
}
