import 'package:flutter/material.dart';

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
  }) : transitionDuration = context.echoMotion.resolve(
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

  @override
  Duration get reverseTransitionDuration =>
      _releasedPageTransform == null ? _reverseDuration : transitionDuration;

  bool _hasArtworkFlight = false;
  Matrix4? _releasedPageTransform;

  // Keep Android's commit fade on the outgoing page while the Navigator
  // runs the confirmed pop (and its ordinary Hero flights).
  @override
  bool get popGestureInProgress =>
      _releasedPageTransform != null || super.popGestureInProgress;

  @override
  void handleCommitBackGesture() {
    final page = subtreeContext?.findRenderObject();
    final overlay = navigator?.overlay?.context.findRenderObject();
    if (!_hasArtworkFlight ||
        !isCurrent ||
        !super.popGestureInProgress ||
        reverseTransitionDuration == Duration.zero ||
        page is! RenderBox ||
        overlay is! RenderBox ||
        !page.attached) {
      super.handleCommitBackGesture();
      return;
    }

    _releasedPageTransform = page.getTransformTo(overlay);
    // The framework skips starting a Hero when a pop is still interactive.
    // Hand off to a full reverse animation, even after a full-width drag.
    final nav = navigator!;
    nav.didStopUserGesture();
    controller!.value = controller!.upperBound;
    nav.pop();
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
    final thumbnail = ((entering ? from : to).widget as Hero).child;
    final route = ModalRoute.of(entering ? to : from);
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
    final box = from.findRenderObject()! as RenderBox;
    final bounds = MatrixUtils.transformRect(
      box.getTransformTo(route.subtreeContext!.findRenderObject()),
      Offset.zero & box.size,
    );
    if (bounds.isEmpty) return thumbnail;
    final held = MatrixUtils.transformRect(transform, bounds);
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
    final context = navigator!.context;
    final parent = ModalRoute.of(context);
    // Android delivers the gesture to observers on retained branch navigators too.
    return TickerMode.getNotifier(context).value &&
        (parent == null ||
            (parent.isCurrent && !parent.willHandlePopInternally));
  }

  @override
  DelegatedTransitionBuilder get delegatedTransition => _coveredPageTransition;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // The platform builder owns the incoming page and the interactive gesture.
    // Only replace its outgoing animation with Echo's smaller parallax.
    return super.buildTransitions(
      context,
      animation,
      kAlwaysDismissedAnimation,
      _coveredPageTransition(
        context,
        animation,
        secondaryAnimation,
        allowSnapshotting,
        child,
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
