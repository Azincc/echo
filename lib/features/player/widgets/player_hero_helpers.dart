import 'package:flutter/material.dart';

import '../../../core/design/media/echo_media_visuals.dart';
import 'player_palette_transition.dart';

export 'player_backdrop.dart';

const playerBackgroundHeroTag = 'player-background';
const playerCoverHeroTag = 'player-cover';
const playerTitleHeroTag = 'player-title';
const playerSubtitleHeroTag = 'player-subtitle';

RectTween playerLinearRectTween(Rect? begin, Rect? end) {
  return RectTween(begin: begin ?? Rect.zero, end: end ?? Rect.zero);
}

RectTween playerCoverRectTween(Rect? begin, Rect? end) =>
    _CoverRectTween(begin: begin ?? Rect.zero, end: end ?? Rect.zero);

// The mini cover is beside the title, the stage cover above it. Lift the
// small square clear of the label before widening it. Interpolating its edges
// instead of arcing its centre also keeps it inside the player on both paths.
class _CoverRectTween extends RectTween {
  _CoverRectTween({super.begin, super.end});

  @override
  Rect lerp(double t) {
    if (begin!.width == end!.width) return super.lerp(t)!;
    final expanding = begin!.width < end!.width;
    final mini = expanding ? begin! : end!;
    final stage = expanding ? end! : begin!;
    final s = expanding ? t : 1 - t;
    // Ease away from the compact end and rejoin the stage at linear speed.
    final growth = s * s * (1 + s * (1 - s));
    final bounds = Rect.lerp(mini, stage, growth)!;
    final top = mini.top + (stage.top - mini.top) * s;
    // Bend around the first line even on short screens. The horizontal
    // excursion peaks at 0.21 thumbnail widths, inside the mini padding.
    final bend = mini.height.clamp(0.0, 48.0) * s * (1 - s) * (1 - s) * (1 - s);
    return Offset(bounds.left - 2 * bend, top - 3 * bend) & bounds.size;
  }
}

/// Flutter normally keeps the size from the push until the player closes.
/// Let hidden mini labels follow track changes and text scaling instead.
Widget miniPlayerTextPlaceholder(
  BuildContext context,
  Size size,
  Widget child,
) {
  return Visibility(
    visible: false,
    maintainState: true,
    maintainAnimation: true,
    maintainSize: true,
    child: child,
  );
}

class _TextSnapshot {
  const _TextSnapshot(this.text, this.style, this.size);

  final Text text;
  final TextStyle style;
  final Size size;

  static _TextSnapshot? of(BuildContext context) {
    final child = (context.widget as Hero).child;
    final label = child is Material ? child.child : child;
    final box = context.findRenderObject();
    if (label is! Text ||
        label.data == null ||
        box is! RenderBox ||
        !box.hasSize) {
      return null;
    }
    final base = child is Material
        ? child.textStyle ?? Theme.of(context).textTheme.bodyMedium!
        : DefaultTextStyle.of(context).style;
    return _TextSnapshot(label, base.merge(label.style), box.size);
  }

  // Check only once per flight. A short line needs no width constraint:
  // fractional font metrics must not turn its last letter into an ellipsis.
  bool truncated(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: text.data, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: size.width);
    final truncated = painter.didExceedMaxLines;
    painter.dispose();
    return truncated;
  }

  // Lay out at the endpoint font size and scale in paint. Letting both the
  // font metrics and a FittedBox resize the line amplifies pixel rounding.
  Widget scaled({
    required TextScaler scaler,
    required TextStyle frame,
    required Color? color,
    double? lineWidth,
  }) {
    final singleLine = lineWidth != null;
    final alignment = singleLine
        ? AlignmentDirectional.centerStart
        : Alignment.topCenter;
    final scale = scaler.scale(frame.fontSize!) / scaler.scale(style.fontSize!);
    return OverflowBox(
      alignment: alignment,
      // Ellipsize long titles at a whole glyph in unscaled coordinates.
      // Never clip a fading paragraph to the shorter artist's Hero bounds.
      minWidth: singleLine ? 0 : size.width,
      maxWidth: singleLine ? lineWidth / scale : size.width,
      minHeight: size.height,
      maxHeight: size.height,
      child: Transform.scale(
        scale: scale,
        alignment: alignment,
        child: Text(
          text.data!,
          style: style.copyWith(
            inherit: false,
            color: color,
            fontWeight: singleLine ? frame.fontWeight : style.fontWeight,
            letterSpacing: singleLine
                ? frame.letterSpacing
                : style.letterSpacing,
          ),
          textAlign: text.textAlign,
          maxLines: text.maxLines,
          overflow: text.overflow,
          softWrap: text.softWrap,
        ),
      ),
    );
  }
}

Widget playerTextFlightShuttleBuilder(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final toChild = (toHeroContext.widget as Hero).child;
  if (MediaQuery.maybeDisableAnimationsOf(flightContext) ?? false) {
    return toChild;
  }

  final from = _TextSnapshot.of(fromHeroContext);
  final to = _TextSnapshot.of(toHeroContext);
  if (from == null || to == null) return toChild;

  final subtitle =
      (fromHeroContext.widget as Hero).tag == playerSubtitleHeroTag;
  final source = PlayerPaletteTransition.paletteOf(fromHeroContext);
  final destination = PlayerPaletteTransition.paletteOf(toHeroContext);
  final scaler = MediaQuery.textScalerOf(flightContext);
  final push = flightDirection == HeroFlightDirection.push;
  final sameLine =
      from.text.data == to.text.data &&
      from.text.maxLines == 1 &&
      to.text.maxLines == 1;
  final mini = push ? from : to;
  final stage = push ? to : from;
  final ellipsize =
      sameLine &&
      (mini.truncated(flightContext) || stage.truncated(flightContext));

  return AnimatedBuilder(
    animation: Listenable.merge([animation, source, destination]),
    builder: (context, _) {
      final progress = push ? animation.value : 1 - animation.value;
      final style = TextStyle.lerp(from.style, to.style, progress)!;
      final palette = source != null && destination != null
          ? EchoMediaVisuals.lerp(source.value, destination.value, progress)
          : null;
      final color = subtitle ? palette?.mutedForeground : palette?.foreground;

      if (sameLine) {
        return stage.scaled(
          scaler: scaler,
          frame: style,
          color: color,
          lineWidth: ellipsize
              ? Size.lerp(from.size, to.size, progress)!.width
              : double.infinity,
        );
      }

      // Different line breaks or album suffixes cannot share glyph positions.
      // Switch only at zero opacity, never paint two overlapping paragraphs.
      final distance = (progress - .5).abs();
      return Opacity(
        opacity: const Interval(
          0,
          .24,
          curve: Curves.easeInOut,
        ).transform(distance),
        child: (progress < .5 ? from : to).scaled(
          scaler: scaler,
          frame: style,
          color: color,
        ),
      );
    },
  );
}
