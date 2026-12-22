import 'dart:collection';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:palette_generator/palette_generator.dart';

import '../core/design/media/echo_media_visuals.dart';
import '../core/utils/cover_ref_security.dart';
import 'api_provider.dart';
import 'library_provider.dart';
import 'player/media_item_artwork.dart';
import 'player_provider.dart';

export '../core/design/media/echo_media_visuals.dart';

enum MediaPaletteSourceKind { coverReference, previewUrl, thumbnail }

/// Identifies artwork without tying consumers to a particular image backend.
///
/// Equality intentionally follows the source reference so Riverpod families
/// and the process-local cache can share work across player and detail views.
@immutable
class MediaPaletteRequest {
  const MediaPaletteRequest.coverReference(String reference)
    : this._(MediaPaletteSourceKind.coverReference, reference);

  const MediaPaletteRequest.previewUrl(String url)
    : this._(MediaPaletteSourceKind.previewUrl, url);

  /// Sample the visible artwork instead of requesting the player rendition.
  const MediaPaletteRequest.thumbnail(String reference)
    : this._(MediaPaletteSourceKind.thumbnail, reference);

  static const thumbnailSize = 320;

  const MediaPaletteRequest._(this.kind, this.reference);

  final MediaPaletteSourceKind kind;
  final String reference;

  @override
  bool operator ==(Object other) {
    return other is MediaPaletteRequest &&
        other.kind == kind &&
        other.reference == reference;
  }

  @override
  int get hashCode => Object.hash(kind, reference);
}

/// A bounded async LRU that also coalesces concurrent loads for the same key.
///
/// Null results and failures are deliberately not retained. A cover that was
/// unavailable on one server address can therefore retry after failover.
class BoundedAsyncCache<T extends Object> {
  BoundedAsyncCache({required this.capacity}) : assert(capacity > 0);

  final int capacity;
  final LinkedHashMap<String, T> _completed = LinkedHashMap<String, T>();
  final Map<String, Future<T?>> _inFlight = <String, Future<T?>>{};

  int get completedEntryCount => _completed.length;
  int get inFlightEntryCount => _inFlight.length;

  bool containsCompleted(String key) => _completed.containsKey(key);

  Future<T?> getOrLoad(String key, Future<T?> Function() loader) {
    if (key.isEmpty) {
      throw ArgumentError.value(key, 'key', 'Cache key must not be empty');
    }

    if (_completed.containsKey(key)) {
      final value = _completed.remove(key)!;
      _completed[key] = value;
      return Future<T?>.value(value);
    }

    final pending = _inFlight[key];
    if (pending != null) return pending;

    late final Future<T?> future;
    future = _loadAndRemember(key, loader, () {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    });
    _inFlight[key] = future;
    return future;
  }

  Future<T?> _loadAndRemember(
    String key,
    Future<T?> Function() loader,
    VoidCallback onComplete,
  ) async {
    try {
      final value = await loader();
      if (value != null) {
        _completed.remove(key);
        _completed[key] = value;
        while (_completed.length > capacity) {
          _completed.remove(_completed.keys.first);
        }
      }
      return value;
    } finally {
      onComplete();
    }
  }
}

typedef MediaPaletteLoader =
    Future<PaletteGenerator?> Function(ImageProvider imageProvider);

final mediaPaletteCacheProvider = Provider<BoundedAsyncCache<PaletteGenerator>>(
  (ref) => BoundedAsyncCache<PaletteGenerator>(capacity: 48),
);

final mediaPaletteLoaderProvider = Provider<MediaPaletteLoader>((ref) {
  return (imageProvider) async {
    return PaletteGenerator.fromImageProvider(
      imageProvider,
      maximumColorCount: 20,
    );
  };
});

final mediaPaletteProvider = FutureProvider.autoDispose
    .family<PaletteGenerator?, MediaPaletteRequest>((ref, request) async {
      final resource = _resolvePaletteResource(ref, request);
      if (resource == null) return null;

      final cache = ref.watch(mediaPaletteCacheProvider);
      final loader = ref.watch(mediaPaletteLoaderProvider);
      try {
        return await cache.getOrLoad(
          resource.key,
          () => loader(resource.imageProvider),
        );
      } catch (_) {
        return null;
      }
    });

/// Raw artwork is cached once. Colour decisions also depend on the active
/// appearance and must not be reused across day and night.
final mediaVisualsProvider = FutureProvider.autoDispose
    .family<
      EchoMediaVisuals,
      ({MediaPaletteRequest artwork, Brightness brightness})
    >((ref, request) async {
      final palette = await ref.watch(
        mediaPaletteProvider(request.artwork).future,
      );
      return EchoMediaVisuals.fromPalette(
        palette,
        brightness: request.brightness,
      );
    });

/// Current-player compatibility provider.
///
/// It keeps the existing API while delegating extraction to the shared,
/// cover-keyed cache used by media detail headers.
final currentSongPaletteProvider =
    FutureProvider.autoDispose<PaletteGenerator?>((ref) async {
      // Cover metadata can arrive after playback starts for the same song ID.
      final artwork = ref.watch(
        playerProvider.select((s) => s.currentSong?.artworkReference),
      );
      if (artwork == null) return null;
      return ref.watch(
        mediaPaletteProvider(
          MediaPaletteRequest.coverReference(artwork),
        ).future,
      );
    });

/// Semantic media visuals for the active song.
///
/// A song without usable artwork receives the stable Echo fallback. No active
/// song remains `null`, matching the lifecycle of [currentSongPaletteProvider]
/// without forcing player chrome to render when playback has no current item.
final currentSongMediaVisualsProvider = FutureProvider.autoDispose
    .family<EchoMediaVisuals?, Brightness>((ref, brightness) async {
      final hasSong = ref.watch(
        playerProvider.select((s) => s.currentSong != null),
      );
      if (!hasSong) return null;
      final palette = await ref.watch(currentSongPaletteProvider.future);
      return EchoMediaVisuals.fromPalette(palette, brightness: brightness);
    });

/// Retain the previous artwork while a new song loads. Each brightness has
/// its own fallback, so a theme change never flashes a stale light surface.
final themedPlayerVisualsProvider = Provider.autoDispose
    .family<EchoMediaVisuals, Brightness>((ref, brightness) {
      return ref
              .watch(currentSongMediaVisualsProvider(brightness))
              .valueOrNull ??
          EchoMediaVisuals.fallback(brightness: brightness);
    });

_MediaPaletteResource? _resolvePaletteResource(
  Ref ref,
  MediaPaletteRequest request,
) {
  if (request.kind == MediaPaletteSourceKind.previewUrl) {
    return _directUrlResource(request.reference);
  }

  final trustedUrl = extractTrustedCoverUrl(request.reference);
  if (trustedUrl != null) {
    return _directUrlResource(trustedUrl);
  }

  final coverArtId = sanitizeServerCoverArtId(request.reference);
  if (coverArtId == null) return null;

  final libraryId = ref.watch(
    activeLibraryProvider.select((lib) => lib?.id.trim()),
  );
  final endpoint = ref.watch(
    activeAddressProvider.select((address) => address?.url),
  );
  final client = ref.watch(subsonicApiClientProvider);
  final thumbnail = request.kind == MediaPaletteSourceKind.thumbnail;
  final size = thumbnail
      ? MediaPaletteRequest.thumbnailSize
      : playerArtworkSize;
  final imageUrl = client.getCoverArtUrl(coverArtId, size: size);
  if (imageUrl.isEmpty) {
    ref.watch(activeAddressProvider.select((address) => address?.status));
    return null;
  }

  final sourceId = libraryId?.isNotEmpty == true ? libraryId : endpoint?.trim();
  if (sourceId == null || sourceId.isEmpty) return null;

  final key = thumbnail
      ? 'thumbnail:$sourceId:$coverArtId:$size'
      : playerArtworkCacheKey(sourceId, coverArtId);
  return _MediaPaletteResource(
    key: key,
    // Match CoverArtImage's memory and disk cache key for the thumbnail.
    imageProvider: CachedNetworkImageProvider(
      imageUrl,
      cacheKey: thumbnail ? '${coverArtId}_$size' : key,
    ),
  );
}

_MediaPaletteResource? _directUrlResource(String rawUrl) {
  final normalizedUrl = parseCoverHttpUri(rawUrl)?.toString();
  if (normalizedUrl == null) return null;
  return _MediaPaletteResource(
    key: 'url:$normalizedUrl',
    imageProvider: CachedNetworkImageProvider(normalizedUrl),
  );
}

class _MediaPaletteResource {
  const _MediaPaletteResource({required this.key, required this.imageProvider});

  final String key;
  final ImageProvider imageProvider;
}
