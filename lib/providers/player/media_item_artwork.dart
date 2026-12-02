import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../../core/utils/cover_ref_security.dart';
import '../../data/models/song.dart';

const playerArtworkSize = 300;

// Keep using the on-disk artwork already fetched for the player's palette.
String playerArtworkCacheKey(String libraryId, String coverArtId) =>
    'palette:subsonic:$libraryId:$coverArtId';

Future<Uri?> loadMediaItemArtwork({
  required Song song,
  required String libraryId,
  required BaseCacheManager cache,
  required String? Function(String coverArtId) serverCoverUrl,
  required bool cacheOnly,
}) async {
  final preview = song.isPreview
      ? parseCoverHttpUri(song.previewCoverUrl)
      : null;
  final direct =
      preview ?? parseCoverHttpUri(extractTrustedCoverUrl(song.coverArt));
  final coverId = sanitizeServerCoverArtId(song.coverArt);
  if (direct == null && coverId == null) return null;

  final key = direct?.toString() ?? playerArtworkCacheKey(libraryId, coverId!);
  // Browsers fetch Media Session artwork themselves using the original URL.
  Uri? remoteUri() => direct ?? parseCoverHttpUri(serverCoverUrl(coverId!));
  if (kIsWeb) return remoteUri();

  final cached = await cache.getFileFromCache(key);
  if (cacheOnly ||
      (cached != null && cached.validTill.isAfter(DateTime.now()))) {
    return cached?.file.uri;
  }
  final url = remoteUri();
  if (url == null) return cached?.file.uri;
  try {
    final file = await cache.getSingleFile(url.toString(), key: key);
    return file.uri;
  } catch (_) {
    // An expired image is still usable when playback continues offline.
    return cached?.file.uri;
  }
}
