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
       reverseTransitionDuration = context.echoMotion.resolve(
         context,
         context.echoMotion.state,
       );

  @override
  final Duration transitionDuration;

  @override
  final Duration reverseTransitionDuration;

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
