import 'package:flutter/material.dart';

/// Switches [child] with a monotonic key whenever [token] changes so rapid
/// `A -> B -> A -> C` transitions never leave duplicate keys inside
/// [AnimatedSwitcher]'s outgoing stack.
class EchoKeyedSwitcher extends StatefulWidget {
  const EchoKeyedSwitcher({
    super.key,
    required this.token,
    required this.duration,
    required this.child,
    this.switchInCurve = Curves.linear,
    this.switchOutCurve = Curves.linear,
    this.transitionBuilder = AnimatedSwitcher.defaultTransitionBuilder,
    this.layoutBuilder = AnimatedSwitcher.defaultLayoutBuilder,
  });

  final Object? token;
  final Duration duration;
  final Widget child;
  final Curve switchInCurve;
  final Curve switchOutCurve;
  final AnimatedSwitcherTransitionBuilder transitionBuilder;
  final AnimatedSwitcherLayoutBuilder layoutBuilder;

  @override
  State<EchoKeyedSwitcher> createState() => _EchoKeyedSwitcherState();
}

class _EchoKeyedSwitcherState extends State<EchoKeyedSwitcher> {
  int _epoch = 0;

  @override
  void didUpdateWidget(EchoKeyedSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.token != oldWidget.token) {
      _epoch += 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = KeyedSubtree(key: ValueKey<int>(_epoch), child: widget.child);
    if (widget.duration == Duration.zero) return child;
    return AnimatedSwitcher(
      duration: widget.duration,
      switchInCurve: widget.switchInCurve,
      switchOutCurve: widget.switchOutCurve,
      transitionBuilder: widget.transitionBuilder,
      layoutBuilder: widget.layoutBuilder,
      child: child,
    );
  }
}
