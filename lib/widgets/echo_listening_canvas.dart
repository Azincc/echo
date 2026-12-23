import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design/echo_design.dart';
import 'cover_art_image.dart';

// Never sample a full-screen layer. Rasterize the blur in thumbnail pixels
// once per cover, including across the pull preview and route handoff.
final _textureProvider = FutureProvider.autoDispose
    .family<ui.Image?, (Object, String)>((ref, key) {
      return deriveCoverPreview(ref, key.$1, key.$2, _renderTexture);
    });

ui.Image _renderTexture(ui.Image frame) {
  const size = 64;
  const saturation = .68;
  const r = .2126 * (1 - saturation);
  const g = .7152 * (1 - saturation);
  const b = .0722 * (1 - saturation);
  final bounds = Rect.fromLTWH(
    0,
    0,
    frame.width.toDouble(),
    frame.height.toDouble(),
  );
  final source = Rect.fromCenter(
    center: bounds.center,
    width: bounds.shortestSide / 1.22,
    height: bounds.shortestSide / 1.22,
  );
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    frame,
    source,
    Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
    Paint()
      ..filterQuality = FilterQuality.low
      ..colorFilter = const ColorFilter.matrix([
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
      ])
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: 3.5,
        sigmaY: 3.5,
        tileMode: TileMode.clamp,
      ),
  );
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(size, size);
  } finally {
    picture.dispose();
  }
}

/// Only the foreground cover loads artwork. Missing raster frames (including
/// HTML images) leave the palette and pools of light visible on their own.
class EchoListeningCanvas extends StatelessWidget {
  const EchoListeningCanvas({
    super.key,
    required this.child,
    required this.heroTag,
    required this.background,
    required this.strength,
    this.artwork,
  });

  final Widget child;
  final Object heroTag;
  final String? artwork;
  final double strength;
  final Color background;

  /// Prepare and retain just the active thumbnail's 64px texture. It reuses
  /// the displayed frame, without requesting artwork or rebuilding the dock
  /// when the texture becomes available.
  static void prepare(WidgetRef ref, Object heroTag, String? artwork) {
    final source = artwork?.trim();
    if (source == null || source.isEmpty) return;
    ref.watch(_textureProvider((heroTag, source)).future);
  }

  @override
  Widget build(BuildContext context) {
    final source = artwork?.trim();
    final enabled =
        source != null &&
        source.isNotEmpty &&
        EchoGlass.qualityOf(context) != null;
    return ColoredBox(
      color: background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (enabled)
            Consumer(
              builder: (context, ref, _) {
                final texture = ref.watch(_textureProvider((heroTag, source)));
                final image = texture.isLoading ? null : texture.asData?.value;
                if (image == null) return const SizedBox.shrink();
                return RawImage(
                  image: image,
                  opacity: AlwaysStoppedAnimation(strength),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.low,
                );
              },
            ),
          KeyedSubtree(key: const ValueKey('listening-content'), child: child),
        ],
      ),
    );
  }
}
