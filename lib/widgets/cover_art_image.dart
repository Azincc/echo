import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design/echo_design.dart';
import '../core/utils/cover_ref_security.dart';
import '../providers/api_provider.dart';

// Token authentication signs every URL with a fresh salt. Keep the resolved
// URL for this artwork while it is displayed so a rebuild preserves its frame
// stream and any in-progress reveal. A library or endpoint change resigns it.
final _coverUrlProvider = Provider.autoDispose.family<String, (String, int)>((
  ref,
  request,
) {
  ref.watch(activeAddressProvider.select((address) => address?.url));
  final api = ref.watch(subsonicApiClientProvider);
  final url = api.getCoverArtUrl(request.$1, size: request.$2);
  if (url.isEmpty) {
    ref.watch(activeAddressProvider.select((address) => address?.status));
  }
  return url;
});

// The two Hero endpoints and their shuttle share the first displayed frame.
// Drop its image handle when the last endpoint leaves the tree.
final _heroPreviewProvider = Provider.autoDispose
    .family<_HeroCoverPreview, (Object, String)>((ref, key) {
      // Server cover IDs are only meaningful within the current API client.
      if (isSafeServerCoverArtId(key.$2)) ref.watch(subsonicApiClientProvider);
      final preview = _HeroCoverPreview();
      ref.onDispose(preview.dispose);
      return preview;
    });

/// Derive a small, independently owned image from the first displayed frame.
/// Both the borrow and the derived image end with the watching provider.
Future<ui.Image?> deriveCoverPreview(
  Ref ref,
  Object heroTag,
  String artwork,
  ui.Image Function(ui.Image frame) render,
) async {
  final preview = ref.watch(_heroPreviewProvider((heroTag, artwork)));
  var disposed = false;
  ui.Image? result;
  ref.onDispose(() {
    disposed = true;
    result?.dispose();
  });
  if (!preview.ready.isCompleted) await preview.ready.future;
  final frame = preview.image;
  if (disposed || frame == null) return null;
  return result = render(frame);
}

class _HeroCoverPreview {
  final ready = Completer<void>();
  ImageProvider? source;
  ui.Image? image;

  void remember(ImageProvider rendition, Widget frame) {
    if (ready.isCompleted) return;
    source = rendition;
    if (frame is RawImage) image = frame.image?.clone();
    ready.complete();
  }

  void dispose() {
    image?.dispose();
    image = null;
    source = null;
    if (!ready.isCompleted) ready.complete();
  }
}

class CoverArtImage extends ConsumerWidget {
  final String? coverArtId;
  final double? size;
  final int? requestSize;
  final BoxFit fit;
  final String? semanticLabel;
  final Object? heroTag;

  /// Blend the first decoded detail frame over the shared Hero thumbnail.
  final bool fadeFromThumbnail;

  const CoverArtImage({
    super.key,
    required this.coverArtId,
    this.size,
    this.requestSize,
    this.fit = BoxFit.cover,
    this.semanticLabel,
    this.heroTag,
    this.fadeFromThumbnail = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final raw = coverArtId?.trim() ?? '';
    if (raw.isEmpty) {
      return _buildPlaceholder(context);
    }

    final preview = heroTag == null
        ? null
        : ref.watch(_heroPreviewProvider((heroTag!, raw)));
    final trustedCoverUrl = extractTrustedCoverUrl(raw);
    if (trustedCoverUrl != null) {
      return _buildNetworkImage(context, trustedCoverUrl, preview: preview);
    }

    final safeCoverArtId = sanitizeServerCoverArtId(raw);
    if (safeCoverArtId == null) {
      return _buildPlaceholder(context);
    }

    final resolvedCoverSize = _resolveCoverSize(context);
    final coverUrl = ref.watch(
      _coverUrlProvider((safeCoverArtId, resolvedCoverSize)),
    );
    if (coverUrl.isEmpty) {
      return _thumbnailOr(preview, _buildPlaceholder(context));
    }

    return _buildNetworkImage(
      context,
      coverUrl,
      cacheKey: '${safeCoverArtId}_$resolvedCoverSize',
      preview: preview,
    );
  }

  int _resolveCoverSize(BuildContext context) {
    if (requestSize != null && requestSize! > 0) {
      return requestSize!;
    }

    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    if (size != null && !size!.isInfinite) {
      return (size! * devicePixelRatio).ceil();
    }
    return 500;
  }

  Widget _thumbnailOr(
    _HeroCoverPreview? preview,
    Widget fallback, {
    ImageProvider? rendition,
  }) {
    if (preview == null) return fallback;
    final label = semanticLabel ?? '专辑封面';
    Widget showPreview() {
      final source = preview.source;
      final frame = preview.image;
      if (source == null) return fallback;
      // HTML-backed web images have no raster handle. Reuse their provider.
      if (frame == null) {
        if (source == rendition) return fallback;
        return Image(
          image: source,
          width: size,
          height: size,
          fit: fit,
          semanticLabel: label,
          errorBuilder: (_, _, _) => fallback,
        );
      }
      return Semantics(
        image: true,
        label: label,
        child: RawImage(image: frame, width: size, height: size, fit: fit),
      );
    }

    if (preview.ready.isCompleted) return showPreview();
    return FutureBuilder<void>(
      future: preview.ready.future,
      builder: (_, _) => showPreview(),
    );
  }

  Widget _buildNetworkImage(
    BuildContext context,
    String imageUrl, {
    String? cacheKey,
    _HeroCoverPreview? preview,
  }) {
    final rendition = CachedNetworkImageProvider(imageUrl, cacheKey: cacheKey);
    return RepaintBoundary(
      child: Image(
        key: ValueKey(imageUrl),
        image: rendition,
        width: size,
        height: size,
        fit: fit,
        excludeFromSemantics: true,
        frameBuilder: (context, image, frame, synchronous) {
          final loading = frame == null && !synchronous;
          if (!loading) preview?.remember(rendition, image);
          final upgrading =
              !loading && preview != null && preview.source != rendition;
          final thumbnail = upgrading && fadeFromThumbnail
              ? preview.image
              : null;
          return Semantics(
            image: true,
            label: semanticLabel ?? '专辑封面',
            excludeSemantics: true,
            child: thumbnail != null && !context.echoReduceMotion
                ? TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: context.echoMotion.resolve(
                      context,
                      context.echoMotion.feedback,
                    ),
                    child: image,
                    builder: (context, opacity, child) {
                      if (opacity == 1) return child!;
                      return Stack(
                        fit: StackFit.passthrough,
                        children: [
                          Positioned.fill(
                            child: RawImage(image: thumbnail, fit: fit),
                          ),
                          Opacity(opacity: opacity, child: child),
                        ],
                      );
                    },
                  )
                : synchronous || upgrading
                ? image
                : EchoContentReveal(
                    fadeOnly: true,
                    loading: loading,
                    skeleton: loading
                        ? _thumbnailOr(
                            preview,
                            _buildPlaceholder(
                              context,
                              isLoading: true,
                              semantic: false,
                            ),
                            rendition: rendition,
                          )
                        : const SizedBox.shrink(),
                    child: image,
                  ),
          );
        },
        errorBuilder: (context, error, stack) => _thumbnailOr(
          preview,
          _buildPlaceholder(
            context,
            accessibilityLabel: semanticLabel == null
                ? '暂无封面'
                : '$semanticLabel，不可用',
          ),
          rendition: rendition,
        ),
      ),
    );
  }

  Widget _buildPlaceholder(
    BuildContext context, {
    bool isLoading = false,
    bool semantic = true,
    String? accessibilityLabel,
  }) {
    final bgColor = context.echoColors.raised;
    final placeholder = SizedBox(
      width: size,
      height: size,
      child: isLoading
          ? _buildLoadingSkeleton()
          : ColoredBox(
              color: bgColor,
              child: Center(
                child: Icon(
                  AppIcons.music,
                  size: _getIconSize(),
                  color: context.echoColors.muted,
                ),
              ),
            ),
    );

    if (!semantic) return placeholder;

    return Semantics(
      image: true,
      label:
          accessibilityLabel ?? (isLoading ? '封面加载中' : semanticLabel ?? '暂无封面'),
      child: ExcludeSemantics(child: placeholder),
    );
  }

  Widget _buildLoadingSkeleton() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final boundedWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : null;
        final boundedHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : null;
        final fallbackExtent = boundedWidth ?? boundedHeight ?? 48.0;

        return EchoSkeleton(
          width: size ?? boundedWidth ?? fallbackExtent,
          height: size ?? boundedHeight ?? fallbackExtent,
          borderRadius: BorderRadius.zero,
        );
      },
    );
  }

  double? _getIconSize() {
    if (size == null || size!.isInfinite) {
      return 48;
    }
    return size! * 0.5;
  }
}
