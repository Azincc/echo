import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import 'player_stage.dart';
import 'player_motion.dart';

/// A route push cancels pointers. Keep the recognizer in the dock and present
/// the shared elements in the same route's overlay until the finger lets go.
class PlayerExpansion extends StatefulWidget {
  const PlayerExpansion({
    super.key,
    required this.child,
    required this.song,
    required this.playing,
    required this.visuals,
    required this.enabled,
    required this.onOpen,
    this.previewBuilder,
  });

  final Widget child;
  final Song song;
  final bool playing;
  final EchoMediaVisuals visuals;
  final bool enabled;
  final Widget Function(Rect origin, double progress)? previewBuilder;
  final ValueChanged<double> onOpen;

  @override
  State<PlayerExpansion> createState() => _PlayerExpansionState();
}

class _PlayerExpansionState extends State<PlayerExpansion>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  late final AnimationController _pull;

  @override
  void initState() {
    super.initState();
    _pull = AnimationController.unbounded(vsync: this)
      ..addListener(_updateDepth);
  }

  bool _dragging = false;
  int? _pointer;
  Offset? _down;
  bool _notified = false;
  Size? _screen;

  final _lift = ValueNotifier<double>(0);
  PlayerDepthController? _depth;
  double _travel = 1;
  double get _progress => (_pull.value / _travel).clamp(0.0, 1.0);

  void _updateDepth() {
    _depth?.update(this, _progress);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    if ((_screen != size || context.echoReduceMotion) && _dragging) {
      _dragging = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_dragging) _reset();
      });
    }
    _screen = size;
  }

  @override
  void dispose() {
    _depth?.release(this);
    _lift.dispose();
    _pull.dispose();
    super.dispose();
  }

  void _reset() {
    if (!mounted) return;
    _pull.value = 0;
    _depth?.release(this);
    _depth = null;
    if (_portal.isShowing) _portal.hide();
    setState(() {});
  }

  // While the gesture arena is undecided, move only the original bar.
  // Never replace it with a second artwork tree during a horizontal swipe.
  void _pointerDown(PointerDownEvent event) {
    if (!widget.enabled ||
        context.echoReduceMotion ||
        _dragging ||
        _pointer != null ||
        _portal.isShowing) {
      return;
    }
    _pointer = event.pointer;
    _down = event.position;
  }

  void _pointerMove(PointerMoveEvent event) {
    if (_pointer != event.pointer || _down == null || _dragging) return;
    final delta = event.position - _down!;
    final up = -delta.dy;
    final horizontal = delta.dx.abs();
    if (!widget.enabled ||
        context.echoReduceMotion ||
        (horizontal > 5 && horizontal >= up) ||
        up < -5) {
      _forgetPointer(event);
      return;
    }
    _lift.value = up >= 3 && up > horizontal * 1.5
        ? math.min(up, kTouchSlop)
        : 0;
  }

  void _forgetPointer(PointerEvent event) {
    if (_pointer != event.pointer) return;
    _pointer = null;
    _down = null;
    _lift.value = 0;
  }

  void _measure() {
    _depth = context.echoReduceMotion ? null : PlayerDepthScope.of(context);
    _depth?.claim(this);
    final box = context.findRenderObject()! as RenderBox;
    _travel = math.max(1.0, box.localToGlobal(Offset.zero).dy);
  }

  void _start(DragStartDetails details) {
    if (!widget.enabled) return;
    _pull.stop();
    if (_pointer != null) {
      // DragStartBehavior.down delivers the accumulated distance again.
      _pointer = null;
      _down = null;
      _lift.value = 0;
    }
    _measure();
    _dragging = true;
    _notified = false;
  }

  void _move(DragUpdateDetails details) {
    if (!_dragging) return;
    _pull.value = (_pull.value - details.delta.dy).clamp(0.0, _screen!.height);
    if (!_portal.isShowing && _pull.value > 0 && !context.echoReduceMotion) {
      setState(_portal.show);
    }
    if (!_notified && _pull.value >= PlayerMotion.detent) {
      EchoHaptics.play(context, EchoHaptic.detent);
      _notified = true;
    }
  }

  void _cancel([double speed = 0]) {
    if (!_dragging) return;
    setState(() => _dragging = false);
    if (!_portal.isShowing || _pull.value <= 0 || context.echoReduceMotion) {
      _reset();
      return;
    }
    _pull
        .animateWith(
          SpringSimulation(
            EchoMotion.settleSpring,
            _pull.value,
            0,
            speed.clamp(-1000.0, 0.0),
            snapToEnd: true,
            tolerance: const Tolerance(distance: .35, velocity: 8),
          ),
        )
        .then((_) => _reset());
  }

  void _end(DragEndDetails details) {
    if (!_dragging) return;
    final speed = -(details.primaryVelocity ?? 0);
    final accepted = PlayerMotion.acceptPull(_pull.value, speed);
    if (!accepted ||
        !widget.enabled ||
        ModalRoute.isCurrentOf(context) == false) {
      _cancel(speed);
      return;
    }
    _dragging = false;
    if (!_notified) EchoHaptics.play(context, EchoHaptic.detent);
    // Both surfaces exchange ownership in one frame at exactly the same
    // progress, including the dimmer and partially revealed controls.
    final progress = _portal.isShowing ? _progress : 0.0;
    widget.onOpen(progress);
    _reset();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _portal.isShowing;
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: (context, layout) {
        final origin = MatrixUtils.transformRect(
          layout.childPaintTransform,
          Offset.zero & layout.childSize,
        );
        // The dock SafeArea has consumed its insets. Use the Navigator's.
        final media = MediaQuery.of(Navigator.of(context).context);
        return MediaQuery(
          data: media.copyWith(size: layout.overlaySize),
          child: HeroMode(
            enabled: false,
            child: ExcludeSemantics(
              child: ExcludeFocus(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _pull,
                    builder: (context, _) =>
                        widget.previewBuilder?.call(origin, _progress) ??
                        PlayerStage(
                          song: widget.song,
                          visuals: widget.visuals,
                          playing: widget.playing,
                          origin: origin,
                          progress: _progress,
                          preview: true,
                        ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        excludeFromSemantics: true,
        onVerticalDragStart: widget.enabled ? _start : null,
        onVerticalDragUpdate: widget.enabled ? _move : null,
        onVerticalDragEnd: widget.enabled ? _end : null,
        onVerticalDragCancel: _cancel,
        // A winning recognizer also receives onEnd for canceled pointers.
        child: Listener(
          onPointerDown: _pointerDown,
          onPointerMove: _pointerMove,
          onPointerUp: _forgetPointer,
          onPointerCancel: (event) {
            _forgetPointer(event);
            _cancel();
          },
          child: ValueListenableBuilder<double>(
            valueListenable: _lift,
            builder: (context, lift, bar) => Transform.translate(
              offset: Offset(0, -lift),
              transformHitTests: false,
              child: bar,
            ),
            child: HeroMode(
              enabled: !visible,
              child: Opacity(opacity: visible ? 0 : 1, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}
