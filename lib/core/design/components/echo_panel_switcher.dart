import 'package:animations/animations.dart';
import 'package:flutter/material.dart';

import '../echo_context.dart';

/// Transitions between two panels using one reversible animation. Each panel
/// occupies a stable slot, including when a switch is reversed mid-flight.
class EchoPanelSwitcher extends StatefulWidget {
  const EchoPanelSwitcher({
    super.key,
    required this.showSecond,
    required this.first,
    required this.second,
    this.keepFirstAlive = false,
    this.sharedAxis,
  }) : assert(!showSecond || second != null);

  final bool showSecond;
  final Widget first;

  /// Removing the second panel dismisses it immediately, even mid-transition.
  final Widget? second;
  final bool keepFirstAlive;
  final SharedAxisTransitionType? sharedAxis;

  @override
  State<EchoPanelSwitcher> createState() => _EchoPanelSwitcherState();
}

class _EchoPanelSwitcherState extends State<EchoPanelSwitcher>
    with SingleTickerProviderStateMixin {
  Widget? _outgoing;
  late final _position = AnimationController(
    vsync: this,
    value: widget.showSecond ? 1 : 0,
  )..addStatusListener(_onStatusChanged);

  void _onStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      setState(() => _outgoing = null);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = context.echoMotion;
    _position.duration = motion.resolve(context, motion.state);
    if (_position.duration == Duration.zero) {
      _position.value = widget.showSecond ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(EchoPanelSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.second == null && oldWidget.second != null) {
      _outgoing = null;
      _position.value = 0;
      return;
    }
    if (oldWidget.showSecond == widget.showSecond) return;
    _outgoing = oldWidget.showSecond ? oldWidget.second : oldWidget.first;
    if (widget.showSecond) {
      _position.forward();
    } else {
      _position.reverse();
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: AlignmentDirectional.topStart,
      fit: StackFit.passthrough,
      children: [
        _panel(first: true, child: widget.first),
        if (widget.second case final second?)
          _panel(first: false, child: second),
      ],
    );
  }

  Widget _panel({required bool first, required Widget child}) {
    final active = first != widget.showSecond;
    final hidden = !active && !_position.isAnimating;
    final content = active ? child : _outgoing ?? child;
    final animation = first ? kAlwaysCompleteAnimation : _position.view;
    final secondary = first ? _position.view : kAlwaysDismissedAnimation;
    final axis = widget.sharedAxis;
    return Visibility(
      visible: !hidden,
      maintainState: first && widget.keepFirstAlive,
      child: ExcludeFocus(
        excluding: !active,
        child: ExcludeSemantics(
          excluding: !active,
          child: IgnorePointer(
            ignoring: !active,
            child: axis == null
                ? FadeThroughTransition(
                    animation: animation,
                    secondaryAnimation: secondary,
                    fillColor: Colors.transparent,
                    child: content,
                  )
                : SharedAxisTransition(
                    animation: animation,
                    secondaryAnimation: secondary,
                    transitionType: axis,
                    fillColor: Colors.transparent,
                    child: content,
                  ),
          ),
        ),
      ),
    );
  }
}
