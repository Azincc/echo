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
    this.fullResolution = false,
    this.expansion = 0,
    this.useHero = true,
    this.compactRadius,
    this.presence = 1,
  });

  final Song song;
  final double size;
  final bool fullResolution;
  final double expansion;
  final bool useHero;
  final double? compactRadius;
  final double presence;

  @override
  Widget build(BuildContext context) {
    final t = expansion;
    final scale = 1 - (1 - presence) * .12 * t;
    final frame = _CoverFrame(
      decoration: BoxDecoration(
        color: context.echoColors.raised,
        borderRadius: BorderRadius.lerp(
          // During a pull the radius starts at the original thumbnail size.
          BorderRadius.circular(compactRadius ?? size / 2),
          context.echoRadii.surface,
          t,
        ),
        boxShadow: t > 0
            ? [
                BoxShadow(
                  color: Color.lerp(
                    context.echoColors.scrim,
                    context.echoColors.accent,
                    .23,
                  )!.withValues(alpha: (.12 + .15 * presence) * t),
                  blurRadius: (21 + presence * 15) * t,
                  spreadRadius: -3 * t,
                  offset: Offset(0, (8 + 9 * presence) * t),
                ),
              ]
            : const [],
      ),
      child: CoverArtImage(
        coverArtId: song.artworkReference,
        heroTag: useHero || (!fullResolution && t > 0)
            ? playerCoverHeroTag
            : null,
        size: size,
        requestSize: fullResolution ? 720 : 320,
        fadeFromThumbnail: fullResolution,
        fit: BoxFit.cover,
        semanticLabel: '${song.title} 封面',
      ),
    );
    return Transform.scale(
      key: const ValueKey('player-cover-presence'),
      scale: scale,
      child: SizedBox.square(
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
      ),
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
    begin: compact.decoration.boxShadow!.isEmpty
        ? compact.decoration.copyWith(
            boxShadow: const [BoxShadow(color: Colors.transparent)],
          )
        : compact.decoration,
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
