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

/// Arc-based rect tween for cover image Hero — produces a more natural
/// curved flight path when the horizontal offset is significant.
RectTween playerCoverRectTween(Rect? begin, Rect? end) {
  return MaterialRectCenterArcTween(
    begin: begin ?? Rect.zero,
    end: end ?? Rect.zero,
  );
}

class _TextSnapshot {
  final String data;
  final TextStyle style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;
  final TextWidthBasis? textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final StrutStyle? strutStyle;
  final Locale? locale;

  const _TextSnapshot({
    required this.data,
    required this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.strutStyle,
    this.locale,
  });
}

_TextSnapshot? _extractTextSnapshot(Widget widget, BuildContext context) {
  Text? found;

  void visit(Widget current) {
    if (found != null) return;
    if (current is Text) {
      found = current;
      return;
    }
    if (current is Material && current.child != null) {
      visit(current.child!);
      return;
    }
    if (current is Padding) {
      final child = current.child;
      if (child != null) {
        visit(child);
      }
      return;
    }
    if (current is Align && current.child != null) {
      visit(current.child!);
      return;
    }
    if (current is Center && current.child != null) {
      visit(current.child!);
      return;
    }
    if (current is SizedBox && current.child != null) {
      visit(current.child!);
      return;
    }
  }

  visit(widget);
  final textWidget = found;
  if (textWidget == null || textWidget.data == null) return null;

  final style = DefaultTextStyle.of(context).style.merge(textWidget.style);

  return _TextSnapshot(
    data: textWidget.data!,
    style: style,
    textAlign: textWidget.textAlign,
    maxLines: textWidget.maxLines,
    overflow: textWidget.overflow,
    softWrap: textWidget.softWrap,
    textWidthBasis: textWidget.textWidthBasis,
    textHeightBehavior: textWidget.textHeightBehavior,
    strutStyle: textWidget.strutStyle,
    locale: textWidget.locale,
  );
}

bool _isPrefixTextPair(String from, String to) {
  final fromText = _normalizeForComparison(from);
  final toText = _normalizeForComparison(to);
  if (fromText.isEmpty || toText.isEmpty) return false;
  if (fromText == toText) return true;
  return fromText.startsWith(toText) || toText.startsWith(fromText);
}

/// Strip middle-dots, interpuncts and surrounding whitespace so that
/// "artist" matches "artist · album" after normalisation.
String _normalizeForComparison(String s) {
  return s.trim().replaceAll(RegExp(r'[\s·・•]+'), ' ');
}

Widget playerTextFlightShuttleBuilder(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final fromHero = fromHeroContext.widget as Hero;
  final toHero = toHeroContext.widget as Hero;
  final fromChild = fromHero.child;
  final toChild = toHero.child;

  final reduceMotion =
      MediaQuery.maybeOf(flightContext)?.disableAnimations ?? false;
  if (reduceMotion) {
    return flightDirection == HeroFlightDirection.push ? toChild : fromChild;
  }

  final fromText = _extractTextSnapshot(fromChild, fromHeroContext);
  final toText = _extractTextSnapshot(toChild, toHeroContext);

  if (fromText != null &&
      toText != null &&
      _isPrefixTextPair(fromText.data, toText.data)) {
    // Resolve effective alignment for each side.
    final fromAlign = _textAlignToAlignment(fromText.textAlign);
    final toAlign = _textAlignToAlignment(toText.textAlign);
    final fromPalette = PlayerPaletteTransition.paletteOf(
      fromHeroContext,
    )?.value;
    final destination = PlayerPaletteTransition.paletteOf(toHeroContext);

    return AnimatedBuilder(
      animation: Listenable.merge([animation, destination]),
      builder: (context, _) {
        final raw = animation.value;

        // Calculate normalized flight progress from 0.0 (start of flight) to 1.0 (end of flight).
        // During push, animation.value goes 0.0 -> 1.0.
        // During pop, animation.value goes 1.0 -> 0.0.
        final progress = flightDirection == HeroFlightDirection.push
            ? raw
            : 1.0 - raw;

        // 1) Size/weight — linear to match the linear Hero Rect tween.
        //    This prevents FittedBox from fighting with fontSize changes.
        final sizeStyle = TextStyle.lerp(
          fromText.style,
          toText.style,
          progress,
        );

        // Use the same palette as the background flight, including colours
        // arriving while the text and artwork Heroes are in the overlay.
        final palette = fromPalette != null && destination != null
            ? EchoMediaVisuals.lerp(fromPalette, destination.value, progress)
            : null;
        final style = palette == null
            ? sizeStyle
            : sizeStyle?.copyWith(
                color: fromHero.tag == playerSubtitleHeroTag
                    ? palette.mutedForeground
                    : palette.foreground,
              );

        // 3) Alignment — smooth interpolation from source to destination.
        final alignment = Alignment.lerp(fromAlign, toAlign, progress)!;

        final switched = progress < 0.52 ? fromText : toText;
        return Material(
          type: MaterialType.transparency,
          child: Align(
            alignment: alignment,
            child: Text(
              switched.data,
              style: style,
              textAlign: switched.textAlign,
              maxLines: switched.maxLines,
              overflow: switched.overflow,
              softWrap: switched.softWrap,
              textWidthBasis: switched.textWidthBasis,
              textHeightBehavior: switched.textHeightBehavior,
              strutStyle: switched.strutStyle,
              locale: switched.locale,
            ),
          ),
        );
      },
    );
  }

  // 非文本场景的兜底，避免双层绘制。
  return flightDirection == HeroFlightDirection.push ? toChild : fromChild;
}

/// Map [TextAlign] to an [Alignment] for use in the shuttle layout.
Alignment _textAlignToAlignment(TextAlign? textAlign) {
  return switch (textAlign) {
    TextAlign.center => Alignment.center,
    TextAlign.right || TextAlign.end => Alignment.centerRight,
    _ => Alignment.centerLeft,
  };
}
