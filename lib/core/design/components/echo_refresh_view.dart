import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_icons.dart';
import '../echo_context.dart';
import '../echo_haptics.dart';
import 'echo_glass.dart';

class EchoRefreshView extends StatefulWidget {
  const EchoRefreshView({
    super.key,
    required this.onRefresh,
    this.headerLink,
    required this.child,
  });

  final RefreshCallback onRefresh;
  final LayerLink? headerLink;
  final Widget child;

  @override
  State<EchoRefreshView> createState() => _EchoRefreshViewState();
}

enum _RefreshPhase {
  pulling('下拉刷新'),
  armed('松开刷新'),
  refreshing('正在刷新'),
  completed('刷新完成'),
  failed('刷新失败');

  const _RefreshPhase(this.label);
  final String label;
}

class _EchoRefreshViewState extends State<EchoRefreshView>
    with TickerProviderStateMixin {
  // Leave some travel after arming so releasing a deep pull settles the pill.
  static const double _triggerDistance = 96;
  static const double _armedProgress = 0.75;

  late final _reveal = AnimationController(vsync: this)
    ..addStatusListener(_handleRevealStatus);
  late final _opacity = _reveal.drive(
    CurveTween(curve: const Interval(0, _armedProgress)),
  );
  late final _slide = _reveal.drive(
    Tween<Offset>(begin: const Offset(0, -1), end: const Offset(0, 0.5)),
  );
  late final _arrowTurns = _opacity.drive(Tween<double>(begin: 0, end: 0.5));
  late final _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  _RefreshPhase? _phase;
  Timer? _resultTimer;
  bool _trackingDrag = false;
  double _pullDistance = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncSpin();
  }

  void _syncSpin() {
    if (_phase == _RefreshPhase.refreshing && !context.echoReduceMotion) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.reset();
    }
  }

  void _setPhase(_RefreshPhase? phase) {
    if (_phase == phase) return;
    if (phase == _RefreshPhase.armed) {
      EchoHaptics.play(context, EchoHaptic.pickup);
    }
    setState(() => _phase = phase);
    _syncSpin();
  }

  void _handleRevealStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) _setPhase(null);
  }

  bool _handleScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (notification.depth != 0 ||
        metrics.axis != Axis.vertical ||
        _phase == _RefreshPhase.refreshing) {
      return false;
    }
    final reversed = metrics.axisDirection == AxisDirection.up;
    final atTop = reversed
        ? metrics.extentAfter == 0
        : metrics.extentBefore == 0;
    if (notification is ScrollStartNotification) {
      _trackingDrag = notification.dragDetails != null && atTop;
      _pullDistance = 0;
      return false;
    }
    if (!_trackingDrag) return false;

    // Clamping physics rejects movement at the edge as overscroll. Bouncing
    // physics accepts it as a position update, then emits ballistic updates on release.
    final double delta;
    switch (notification) {
      case ScrollEndNotification():
        _endDrag(released: notification.dragDetails != null);
        return false;
      case ScrollUpdateNotification():
        if (notification.dragDetails == null) {
          _endDrag(released: true);
          return false;
        }
        delta = notification.scrollDelta ?? 0;
      case OverscrollNotification():
        if (notification.dragDetails == null) {
          _endDrag(released: true);
          return false;
        }
        delta = notification.overscroll;
      default:
        return false;
    }

    if (!atTop) {
      _endDrag(released: false);
    } else {
      final distance = math.max(
        0.0,
        _pullDistance + (reversed ? delta : -delta),
      );
      if (distance != _pullDistance) {
        _pullDistance = distance;
        _resultTimer?.cancel();
        if (distance > 0) {
          _setPhase(
            distance >= _triggerDistance
                ? _RefreshPhase.armed
                : _RefreshPhase.pulling,
          );
        }
        // Keep the trigger at the same drag distance as each extra pixel
        // of overpull moves the indicator a little less.
        _reveal.value =
            _armedProgress *
            math.log(1 + distance / _triggerDistance) /
            math.ln2;
      }
    }
    return false;
  }

  void _endDrag({required bool released}) {
    if (!_trackingDrag) return;
    _trackingDrag = false;
    final distance = _pullDistance;
    _pullDistance = 0;
    if (released && distance >= _triggerDistance) {
      unawaited(_refresh());
    } else if (distance > 0) {
      _dismiss();
    }
  }

  Future<void> _refresh() async {
    _setPhase(_RefreshPhase.refreshing);
    final motion = context.echoMotion;
    final settle = _reveal.animateTo(
      _armedProgress,
      duration: motion.resolve(context, motion.feedback),
      curve: motion.easeOut,
    );
    var result = _RefreshPhase.completed;
    try {
      await widget.onRefresh();
    } catch (_) {
      result = _RefreshPhase.failed;
    }
    if (!mounted) return;
    await settle;
    if (!mounted) return;
    _setPhase(result);
    _resultTimer = Timer(motion.scene + motion.feedback, _dismiss);
  }

  void _dismiss() {
    final motion = context.echoMotion;
    _reveal.animateBack(
      0,
      duration: motion.resolve(context, motion.feedback),
      curve: motion.easeOut,
    );
  }

  @override
  void dispose() {
    _resultTimer?.cancel();
    _spin.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phase = _phase;
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            onPointerCancel: (_) => _endDrag(released: false),
            child: NotificationListener<ScrollNotification>(
              onNotification: _handleScroll,
              child: widget.child,
            ),
          ),
        ),
        if (phase != null)
          PositionedDirectional(
            top: context.echoSpacing.sm,
            start: 0,
            end: 0,
            child: IgnorePointer(
              child: _belowHeader(
                Center(
                  child: SlideTransition(
                    position: context.echoReduceMotion
                        ? const AlwaysStoppedAnimation(Offset.zero)
                        : _slide,
                    child: FadeTransition(
                      opacity: context.echoReduceMotion
                          ? const AlwaysStoppedAnimation(1.0)
                          : _opacity,
                      child: _buildFeedback(context, phase),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _belowHeader(Widget child) {
    final link = widget.headerLink;
    if (link == null) return child;
    return CompositedTransformFollower(
      link: link,
      showWhenUnlinked: false,
      targetAnchor: Alignment.bottomCenter,
      followerAnchor: Alignment.topCenter,
      offset: Offset(0, context.echoSpacing.sm),
      child: child,
    );
  }

  Widget _buildFeedback(BuildContext context, _RefreshPhase phase) {
    final colors = context.echoColors;
    final emphasized = phase != _RefreshPhase.pulling;
    final accent = phase == _RefreshPhase.failed ? colors.error : colors.accent;
    final color = emphasized ? accent : colors.muted;
    final icon = switch (phase) {
      _RefreshPhase.pulling || _RefreshPhase.armed => RotationTransition(
        turns: context.echoReduceMotion
            ? AlwaysStoppedAnimation(phase == _RefreshPhase.armed ? 0.5 : 0.0)
            : _arrowTurns,
        child: Icon(AppIcons.chevronDown, size: 18, color: color),
      ),
      _RefreshPhase.refreshing => RotationTransition(
        turns: _spin,
        child: Icon(AppIcons.refresh, size: 18, color: color),
      ),
      _RefreshPhase.completed => Icon(AppIcons.check, size: 18, color: color),
      _RefreshPhase.failed => Icon(AppIcons.error, size: 18, color: color),
    };
    return Semantics(
      liveRegion: emphasized,
      label: phase.label,
      excludeSemantics: true,
      child: EchoGlassSurface(
        color: colors.surface,
        radius: context.echoRadii.scene.topLeft.x,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.echoSpacing.sm,
            vertical: context.echoSpacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              SizedBox(width: context.echoSpacing.xs),
              Flexible(
                child: Text(
                  phase.label,
                  style: context.echoTypography.label.copyWith(
                    color: colors.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
