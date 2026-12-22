import 'dart:async';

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
  });

  final Song song;
  final double size;
  final double expansion;
  final double? compactRadius;
  final int direction;
  final Future<void> Function(int direction) onSkip;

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
  bool _pageSlide = true;
  bool _dragging = false;
  double _rawOffset = 0;
  double _dragOrigin = 0;

  // A canceled pull should never request the large cover. Once the stage is
  // open, keep that rendition through a reverse drag and any rebound.
  late bool _fullResolution = widget.expansion == 1;

  @override
  void didUpdateWidget(FullPlayerArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expansion == 1) _fullResolution = true;
    if (widget.song.id == oldWidget.song.id) return;
    _dragging = false;
    final direction = _pendingDirection ?? widget.direction;
    _pageSlide = _previewId == widget.song.id;
    _outgoing = oldWidget.song;
    _offset.value = direction + (_pageSlide ? _offset.value : 0);
    _pendingDirection = null;
    _previewId = null;
    _settle(0);
  }

  void _settle(double value) {
    final duration = context.echoMotion.resolve(
      context,
      context.echoMotion.state,
    );
    _offset.animateTo(
      value,
      duration: duration,
      curve: context.echoMotion.easeOut,
    );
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
    _settle(candidate == null ? 0 : -direction.toDouble());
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
    final (previous, next, canSkip) = ref.watch(
      playerProvider.select(
        (state) => (
          state.hasPrevious ? PlayerMotion.neighbor(state, -1) : null,
          state.hasNext ? PlayerMotion.neighbor(state, 1) : null,
          (state.hasNext || state.hasPrevious) && state.queue.length > 1,
        ),
      ),
    );
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    final size = widget.size;
    Widget? preview(Song? song) => song == null
        ? null
        : PlayerCoverArt(
            song: song,
            size: size,
            expansion: 1,
            fullResolution: true,
            presence: playing ? 1 : 0,
            useHero: false,
          );
    final previousCover = preview(previous);
    final nextCover = preview(next);
    final outgoingCover = preview(_outgoing);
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
              if (!_pageSlide) _offset.value = 0;
              // Keep the animation's position, but measure intent from this
              // pointer down. A second swipe must not inherit the last one.
              _dragOrigin = _offset.value;
              _rawOffset = 0;
              _outgoing = null;
              _pageSlide = true;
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
              final other = x == 0
                  ? null
                  : _outgoing != null
                  ? outgoingCover
                  : (x < 0 ? nextCover : previousCover);
              final distance = _pageSlide ? (other == null ? .22 : 1.0) : .12;
              return ClipRect(
                clipBehavior: _pageSlide && x != 0 ? Clip.hardEdge : Clip.none,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    if (other != null)
                      ExcludeSemantics(
                        child: FractionalTranslation(
                          translation: Offset((x - x.sign) * distance, 0),
                          child: Opacity(
                            opacity: _pageSlide ? .72 + .28 * x.abs() : x.abs(),
                            child: other,
                          ),
                        ),
                      ),
                    FractionalTranslation(
                      key: const ValueKey('current_cover_slot'),
                      translation: Offset(x * distance, 0),
                      child: Opacity(
                        opacity: other == null
                            ? 1
                            : _pageSlide
                            ? 1 - .28 * x.abs()
                            : 1 - x.abs(),
                        child: cover,
                      ),
                    ),
                  ],
                ),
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
