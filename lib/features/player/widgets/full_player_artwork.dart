import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../providers/player_provider.dart';
import 'player_cover_art.dart';

/// The center slot always represents confirmed playback. A drag previews the
/// adjacent queue entry, while shuffle waits for the player to choose a song.
class FullPlayerArtwork extends ConsumerStatefulWidget {
  const FullPlayerArtwork({
    super.key,
    required this.song,
    required this.size,
    required this.direction,
    required this.onSkip,
  });

  final Song song;
  final double size;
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
  String? _previewId;
  Song? _outgoing;
  bool _pageSlide = true;

  @override
  void didUpdateWidget(FullPlayerArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.song.id == oldWidget.song.id) return;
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

  Future<void> _release(double velocity, Song? previous, Song? next) async {
    if (_pendingDirection != null) return;
    final dx = _offset.value * widget.size;
    final threshold = (widget.size * .22).clamp(18.0, 72.0);
    if (dx.abs() < threshold && (velocity.abs() < 650 || dx * velocity <= 0)) {
      _settle(0);
      return;
    }
    final direction = dx < 0 ? 1 : -1;
    final candidate = direction == 1 ? next : previous;
    _pendingDirection = direction;
    _previewId = candidate?.id;
    HapticFeedback.selectionClick();
    _settle(candidate == null ? 0 : -direction.toDouble());
    try {
      await widget.onSkip(direction);
    } finally {
      // The notifier may have completed before the next widget update.
      // Leave the offset intact so that update can continue the same slide.
      if (mounted &&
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
    final (queue, index, shuffle) = ref.watch(
      playerProvider.select(
        (state) => (state.queue, state.currentIndex, state.shuffleEnabled),
      ),
    );
    final canSkip = index >= 0 && index < queue.length && queue.length > 1;
    Song? adjacent(int delta) =>
        !canSkip || shuffle ? null : queue[(index + delta) % queue.length];
    final previous = adjacent(-1);
    final next = adjacent(1);
    final size = widget.size;
    Widget? preview(Song? song) => song == null
        ? null
        : PlayerCoverArt(
            song: song,
            size: size,
            expanded: true,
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
              _offset.stop();
              if (!_pageSlide) _offset.value = 0;
              _outgoing = null;
              _pageSlide = true;
            },
      onHorizontalDragUpdate: !canSkip
          ? null
          : (details) {
              if (_pendingDirection != null || size <= 0) return;
              _offset.value += details.delta.dx / size;
            },
      onHorizontalDragCancel: () {
        if (_pendingDirection == null) _settle(0);
      },
      onHorizontalDragEnd: !canSkip
          ? null
          : (details) {
              unawaited(_release(details.primaryVelocity ?? 0, previous, next));
            },
      child: SizedBox.square(
        dimension: size,
        child: AnimatedBuilder(
          animation: _offset,
          child: PlayerCoverArt(song: widget.song, size: size, expanded: true),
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
                        child: Opacity(opacity: x.abs(), child: other),
                      ),
                    ),
                  FractionalTranslation(
                    key: const ValueKey('current_cover_slot'),
                    translation: Offset(x * distance, 0),
                    child: Opacity(
                      opacity: other == null ? 1 : 1 - x.abs(),
                      child: cover,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
