import 'package:flutter/material.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../widgets/cover_art_image.dart';
import 'player_hero_helpers.dart';

/// The same artwork surface at both ends of the player transition.
class PlayerCoverArt extends StatelessWidget {
  const PlayerCoverArt({
    super.key,
    required this.song,
    required this.size,
    this.expanded = false,
    this.useHero = true,
  });

  final Song song;
  final double size;
  final bool expanded;
  final bool useHero;

  @override
  Widget build(BuildContext context) {
    final frame = _CoverFrame(
      decoration: BoxDecoration(
        color: context.echoColors.raised,
        borderRadius: expanded
            ? context.echoRadii.surface
            : context.echoRadii.detail,
        boxShadow: expanded
            ? [
                BoxShadow(
                  color: context.echoColors.scrim.withValues(alpha: 0.24),
                  blurRadius: 40,
                  offset: const Offset(0, 16),
                ),
              ]
            : const [],
      ),
      child: CoverArtImage(
        coverArtId: song.artworkReference,
        heroTag: useHero ? playerCoverHeroTag : null,
        size: size,
        requestSize: expanded ? 720 : 320,
        fit: BoxFit.cover,
        semanticLabel: '${song.title} 封面',
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: useHero
          ? Hero(
              tag: playerCoverHeroTag,
              createRectTween: playerCoverRectTween,
              transitionOnUserGestures: true,
              flightShuttleBuilder: _buildCoverFlight,
              child: frame,
            )
          : frame,
    );
  }
}

Widget _buildCoverFlight(
  BuildContext context,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromContext,
  BuildContext toContext,
) {
  final from = (fromContext.widget as Hero).child as _CoverFrame;
  final to = (toContext.widget as Hero).child as _CoverFrame;
  final push = direction == HeroFlightDirection.push;
  final compact = push ? from : to;
  final decoration = DecorationTween(
    // A matching transparent shadow interpolates opacity as well as blur.
    begin: compact.decoration.copyWith(
      boxShadow: const [BoxShadow(color: Colors.transparent)],
    ),
    end: push ? to.decoration : from.decoration,
  );
  return AnimatedBuilder(
    animation: animation,
    // Keep the departing image (and its already-loaded resolution) in flight.
    child: FittedBox(fit: BoxFit.cover, child: from.child),
    builder: (context, child) => _CoverFrame(
      decoration: decoration.evaluate(animation) as BoxDecoration,
      child: child!,
    ),
  );
}

class _CoverFrame extends StatelessWidget {
  const _CoverFrame({required this.decoration, required this.child});

  final BoxDecoration decoration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: decoration,
      child: ClipRRect(
        borderRadius: decoration.borderRadius! as BorderRadius,
        child: child,
      ),
    );
  }
}
