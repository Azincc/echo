import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/design/echo_design.dart';
import 'cover_art_image.dart';

/// A single, cached rendition of the artwork lights the surfaces above it.
/// Blur the image independently: scrolling a list never resamples the list
/// itself, and a missing cover falls back to the app's normal canvas.
class EchoListeningCanvas extends StatelessWidget {
  const EchoListeningCanvas({
    super.key,
    required this.child,
    this.artwork,
    this.strength,
    this.requestSize = 320,
    this.background,
    this.zoom = 1,
    this.saturation = 1,
  });

  final Widget child;
  final String? artwork;
  final double? strength;
  final int requestSize;
  final Color? background;
  final double zoom;
  final double saturation;

  Widget _texture(String source) {
    Widget image = CoverArtImage(coverArtId: source, requestSize: requestSize);
    if (saturation != 1) {
      final r = .2126 * (1 - saturation);
      final g = .7152 * (1 - saturation);
      final b = .0722 * (1 - saturation);
      image = ColorFiltered(
        colorFilter: ColorFilter.matrix([
          r + saturation,
          g,
          b,
          0,
          0,
          r,
          g + saturation,
          b,
          0,
          0,
          r,
          g,
          b + saturation,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ]),
        child: image,
      );
    }
    return Transform.scale(key: ValueKey(source), scale: zoom, child: image);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = background ?? context.echoColors.canvas;
    final source = artwork?.trim();
    final enabled =
        source != null &&
        source.isNotEmpty &&
        EchoGlass.qualityOf(context) != null;
    return ColoredBox(
      color: base,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (enabled)
            ExcludeSemantics(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: ClipRect(
                    child: Opacity(
                      opacity: strength ?? (dark ? .16 : .205),
                      child: ImageFiltered(
                        imageFilter: ImageFilter.blur(
                          sigmaX: 52,
                          sigmaY: 52,
                          tileMode: TileMode.clamp,
                        ),
                        child: AnimatedSwitcher(
                          duration: context.echoMotion.resolve(
                            context,
                            context.echoMotion.scene,
                          ),
                          layoutBuilder: (child, previous) => Stack(
                            fit: StackFit.expand,
                            children: [...previous, ?child],
                          ),
                          child: _texture(source),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          KeyedSubtree(key: const ValueKey('listening-content'), child: child),
        ],
      ),
    );
  }
}
