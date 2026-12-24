import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../providers/player_provider.dart';
import 'player_cover_art.dart';
import 'player_motion.dart';

/// The center slot always represents confirmed playback. A drag previews the
/// adjacent queue entry, while shuffle waits for the player to choose a song.
class FullPlayerArtwork extends ConsumerStatefulWidget {
  const FullPlayerArtwork({
    super.key,
    required this.song,
    required this.size,
    required this.direction,
    required this.onSkip,
    this.expansion = 1,
    this.compactRadius,
    this.allowFullResolution = true,
  });

  final Song song;
  final double size;
  final double expansion;
  final double? compactRadius;
  final int direction;
  final Future<void> Function(int direction) onSkip;
  final bool allowFullResolution;

  @override
  ConsumerState<FullPlayerArtwork> createState() => _FullPlayerArtworkState();
}

class _FullPlayerArtworkState extends ConsumerState<FullPlayerArtwork>
    with SingleTickerProviderStateMixin {
  late final _offset = AnimationController(
    vsync: this,
    lowerBound: -1,
    upperBound: 1,
    value: 0,
  );
  int? _pendingDirection;
  int _skipRequest = 0;
  String? _previewId;
  Song? _outgoing;
  bool _continuousDrag = true;
  bool _dragging = false;
  double _rawOffset = 0;
  double _dragOrigin = 0;

  // A canceled pull should never request the large cover. Once the stage is
  // settled, keep that rendition through a reverse drag and any rebound.
  late bool _fullResolution =
      widget.allowFullResolution && widget.expansion == 1;

  @override
  void didUpdateWidget(FullPlayerArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.allowFullResolution && widget.expansion == 1) {
      _fullResolution = true;
    }
    if (widget.song.id == oldWidget.song.id) return;
    _dragging = false;
    final direction = _pendingDirection ?? widget.direction;
    // Keep the ongoing drag shrink and progress across swap even when shuffle
    // delayed neighbor resolution until onSkip completed.
    _continuousDrag = _previewId == widget.song.id || _pendingDirection != null;
    _outgoing = oldWidget.song;
    _offset.value = (direction + (_continuousDrag ? _offset.value : 0.0)).clamp(
      -1.0,
      1.0,
    );
    _pendingDirection = null;
    _previewId = null;
    _settle(0, trackSwitch: true);
  }

  void _settle(double value, {bool trackSwitch = false}) {
    final fromRest = _offset.value.abs() >= .95;
    final targetDuration = trackSwitch
        ? Duration(milliseconds: fromRest ? 380 : 340)
        : context.echoMotion.state;
    final duration = context.echoMotion.resolve(context, targetDuration);
    final curve = trackSwitch
        ? (fromRest
              ? const Cubic(0.34, 0.04, 0.22, 1.0)
              : const Cubic(0.24, 0.72, 0.24, 1.0))
        : context.echoMotion.easeOut;
    _offset.animateTo(value, duration: duration, curve: curve);
  }

  Future<void> _release(double velocity) async {
    if (_pendingDirection != null) return;
    final dx = _rawOffset * widget.size;
    final direction = PlayerMotion.skipDirection(dx, velocity, widget.size);
    // The queue or the available directions can change during a gesture.
    // A missing preview alone is not a boundary (notably during shuffle).
    final state = ref.read(playerProvider);
    if (direction == 0 ||
        state.currentSong?.id != widget.song.id ||
        state.queue.length < 2 ||
        !(direction > 0 ? state.hasNext : state.hasPrevious)) {
      _settle(0);
      return;
    }
    final candidate = PlayerMotion.neighbor(state, direction);
    final request = ++_skipRequest;
    _pendingDirection = direction;
    _previewId = candidate?.id;
    EchoHaptics.play(context, EchoHaptic.detent);
    _settle(
      candidate == null ? 0 : -direction.toDouble(),
      trackSwitch: candidate != null,
    );
    try {
      await widget.onSkip(direction);
    } finally {
      // The notifier may have completed before the next widget update.
      // Leave the offset intact so that update can continue the same slide.
      if (mounted &&
          request == _skipRequest &&
          _pendingDirection == direction &&
          ref.read(playerProvider).currentSong?.id == widget.song.id) {
        _pendingDirection = null;
        _previewId = null;
        _settle(0);
      }
    }
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (hasPrevious, hasNext, previous, next, canSkip) = ref.watch(
      playerProvider.select(
        (state) => (
          state.hasPrevious && state.queue.length > 1,
          state.hasNext && state.queue.length > 1,
          state.hasPrevious ? PlayerMotion.neighbor(state, -1) : null,
          state.hasNext ? PlayerMotion.neighbor(state, 1) : null,
          (state.hasNext || state.hasPrevious) && state.queue.length > 1,
        ),
      ),
    );
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final screen = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final available = Size(
      screen.width - safe.horizontal,
      screen.height - safe.vertical,
    );
    final wide =
        available.width > 440 && available.width > available.height ||
        available.width >= context.echoBreakpoints.expanded;
    final size = widget.size;
    Widget preview(Song song) => PlayerCoverArt(
      song: song,
      size: size,
      expansion: 1,
      fullResolution: true,
      presence: playing ? 1 : 0,
      useHero: false,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: !canSkip
          ? null
          : (_) {
              if (_pendingDirection != null) return;
              _dragging = true;
              _offset.stop();
              if (!_continuousDrag) _offset.value = 0;
              // Keep the animation's position, but measure intent from this
              // pointer down. A second swipe must not inherit the last one.
              _dragOrigin = _offset.value;
              _rawOffset = 0;
              _outgoing = null;
              _continuousDrag = true;
            },
      onHorizontalDragUpdate: !canSkip
          ? null
          : (details) {
              if (!_dragging || size <= 0) return;
              _rawOffset = (_rawOffset + details.delta.dx / size).clamp(
                -1.0,
                1.0,
              );
              // Start at finger speed. Resistance increases near the edge.
              _offset.value =
                  _dragOrigin + _rawOffset / (1 + .38 * _rawOffset.abs());
            },
      onHorizontalDragCancel: canSkip || _dragging ? _cancelDrag : null,
      onHorizontalDragEnd: !canSkip && !_dragging
          ? null
          : (details) {
              if (!_dragging) return;
              _dragging = false;
              unawaited(_release(details.primaryVelocity ?? 0));
            },
      child: Listener(
        onPointerCancel: (_) => _cancelDrag(),
        child: SizedBox.square(
          dimension: size,
          child: AnimatedBuilder(
            animation: _offset,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: playing ? 1 : 0),
              duration: context.echoMotion.resolve(
                context,
                const Duration(milliseconds: 430),
              ),
              curve: Curves.easeInOutCubic,
              builder: (context, presence, _) => PlayerCoverArt(
                song: widget.song,
                size: size,
                fullResolution: _fullResolution,
                expansion: widget.expansion,
                compactRadius: widget.compactRadius,
                presence: presence,
              ),
            ),
            builder: (context, cover) {
              final x = _offset.value;
              final otherSong = x == 0
                  ? null
                  : _outgoing ?? (x < 0 ? next : previous);
              final other = otherSong == null ? null : preview(otherSong);
              final canPullDirection = x < 0 ? hasNext : hasPrevious;
              final activeSwitch = other != null || canPullDirection;
              final coverPose = _CoverSlidePose.resolve(
                progress: x.abs(),
                wide: wide,
                blocked: !activeSwitch,
                fadeOut: other != null,
              );
              final otherPose = other == null
                  ? null
                  : _CoverSlidePose.resolve(
                      progress: 1 - x.abs(),
                      wide: wide,
                      blocked: false,
                      fadeOut: true,
                    );
              // Keep shadows completely unclipped; covers shrink first before
              // gliding across a clear gap instead of gluing edge-to-edge.
              return Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  if (other != null &&
                      otherPose != null &&
                      otherPose.opacity > 0)
                    ExcludeSemantics(
                      child: FractionalTranslation(
                        translation: Offset(-x.sign * otherPose.shift, 0),
                        child: Transform.scale(
                          scale: otherPose.scale,
                          child: Opacity(
                            opacity: otherPose.opacity,
                            child: other,
                          ),
                        ),
                      ),
                    ),
                  FractionalTranslation(
                    key: const ValueKey('current_cover_slot'),
                    translation: Offset(x.sign * coverPose.shift, 0),
                    child: Transform.scale(
                      scale: coverPose.scale,
                      child: Opacity(opacity: coverPose.opacity, child: cover),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _cancelDrag() {
    if (!_dragging) return;
    _dragging = false;
    _settle(0);
  }
}

@immutable
class _CoverSlidePose {
  const _CoverSlidePose({
    required this.shift,
    required this.scale,
    required this.opacity,
  });

  final double shift;
  final double scale;
  final double opacity;

  static _CoverSlidePose resolve({
    required double progress,
    required bool wide,
    required bool blocked,
    required bool fadeOut,
  }) {
    final p = progress.clamp(0.0, 1.0);
    if (p == 0) {
      return const _CoverSlidePose(shift: 0, scale: 1, opacity: 1);
    }
    if (blocked) {
      return _CoverSlidePose(
        shift: .16 * p,
        scale: 1 - .06 * Curves.easeOutCubic.transform(p),
        opacity: 1,
      );
    }
    // Shrink first over the initial pull so the cover visibly detaches with its
    // drop shadow intact before sliding into the separated card switch.
    final shrinkT = Curves.easeOutCubic.transform((p / .22).clamp(0.0, 1.0));
    final driftT = ((p - .22) / .48).clamp(0.0, 1.0);
    final scale = 1 - .16 * shrinkT - .04 * driftT;
    final shift = wide
        ? .12 * p + .26 * math.pow(p, 1.3).toDouble()
        : .18 * p + .92 * math.pow(p, 1.3).toDouble();
    final double opacity;
    if (!fadeOut) {
      opacity = 1;
    } else if (wide) {
      final fadeT = ((p - .20) / .32).clamp(0.0, 1.0);
      opacity = 1 - Curves.easeInOut.transform(fadeT);
    } else {
      final fadeT = ((p - .22) / .56).clamp(0.0, 1.0);
      opacity = 1 - fadeT * fadeT;
    }
    return _CoverSlidePose(shift: shift, scale: scale, opacity: opacity);
  }
}
