import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/network/address_pool.dart';
import '../../core/platform/platform_file_bridge.dart';
import '../../data/models/server_address.dart';

class PlaybackRouteUnavailable implements Exception {
  const PlaybackRouteUnavailable();
}

class PlaybackLoadTimeout extends TimeoutException {
  PlaybackLoadTimeout(Duration duration, {required this.canBypassProxy})
    : super('Audio stream did not become ready', duration);

  final bool canBypassProxy;
}

/// Rebuilds the same stream on a verified route before allowing codec fallback.
Future<bool> loadWithPlaybackRouteRecovery({
  required AddressPool pool,
  required ServerAddress route,
  required bool Function() isCurrent,
  required bool Function() isOffline,
  required Future<bool> Function(ServerAddress) load,
}) async {
  bool stillCurrent() {
    final libraryId = pool.addresses.firstOrNull?.libraryId;
    return isCurrent() && (libraryId == null || libraryId == route.libraryId);
  }

  var attemptedRoute = pool.readyAddress ?? route;
  for (var attempt = 0; attempt < 2; attempt++) {
    if (!stillCurrent()) return false;
    if (pool.addresses.isEmpty) throw const PlaybackRouteUnavailable();
    try {
      return await load(attemptedRoute) && stillCurrent();
    } catch (error) {
      if (!stillCurrent()) return false;
      final ambiguous = isAmbiguousPlaybackSourceError(error);
      if (!ambiguous && !isPlaybackConnectionError(error)) rethrow;
      if (isOffline()) throw const PlaybackRouteUnavailable();
      // Let the caller bypass the cache on this route before switching servers.
      if (error is PlaybackLoadTimeout && error.canBypassProxy) rethrow;

      // The API interceptor or connectivity monitor may already have switched.
      var next = pool.readyAddress;
      bool needsRoute(ServerAddress? candidate) =>
          candidate == null ||
          candidate.routeIdentity == attemptedRoute.routeIdentity;
      ServerAddress? measured;
      if (ambiguous && needsRoute(next)) {
        measured = await pool.refreshAddress(
          attemptedRoute,
          shouldApply: (_) =>
              stillCurrent() &&
              pool.activeAddress?.routeIdentity == attemptedRoute.routeIdentity,
        );
        if (!stillCurrent()) return false;
        if (isOffline()) throw const PlaybackRouteUnavailable();
        next = pool.readyAddress;
        if (needsRoute(next) && measured?.status == ServerAddressStatus.ok) {
          // just_audio 0.9.46 also reports 404s and invalid media as code 0.
          rethrow;
        }
      }
      if (attempt == 1) break;
      // A healthy ping can mask a stalled /rest/stream. Try a verified
      // alternative first, without marking the whole server as unreachable.
      if (error is PlaybackLoadTimeout &&
          needsRoute(next) &&
          !pool.isManualMode) {
        final backup = pool.getNextAvailable();
        if (backup != null && backup.libraryId == route.libraryId) {
          await pool.switchTo(
            backup,
            manual: false,
            stillCurrent: () => stillCurrent() && !isOffline(),
          );
          if (!stillCurrent()) return false;
          if (isOffline()) throw const PlaybackRouteUnavailable();
          next = pool.readyAddress;
        }
      }
      if (needsRoute(next)) {
        next = await pool.waitForReadyAddress(
          refresh: true,
          failedAddress: measured,
        );
        if (!stillCurrent()) return false;
      }
      if (next == null || isOffline()) break;
      if (next.libraryId != route.libraryId) return false;
      attemptedRoute = next;
    }
  }
  throw const PlaybackRouteUnavailable();
}

// Loading raises PlayerException, whereas the event channel can forward
// PlatformException directly after the source has started playing.
(String, String)? _nativeError(Object error) => switch (error) {
  PlayerException() => (
    '${error.code}',
    error.message?.toLowerCase().trim() ?? '',
  ),
  PlatformException() => (
    error.code.toLowerCase(),
    error.message?.toLowerCase().trim() ?? '',
  ),
  _ => null,
};

bool isAmbiguousPlaybackSourceError(Object error) {
  final details = _nativeError(error);
  if (kIsWeb || details == null) return false;
  final (code, message) = details;
  if (defaultTargetPlatform == TargetPlatform.android) {
    return code == '0' && message == 'source error';
  }
  return (defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.windows) &&
      (message.startsWith('failed to open http://') ||
          message.startsWith('failed to open https://'));
}

/// Only transport failures warrant checking other music-server routes.
bool isPlaybackConnectionError(Object error) {
  if (error is TimeoutException || isSocketException(error)) return true;
  if (error is DioException) {
    return switch (error.type) {
      DioExceptionType.connectionError ||
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => true,
      DioExceptionType.unknown => isSocketException(error.error),
      _ => false,
    };
  }
  final details = _nativeError(error);
  if (details == null) return false;
  final (code, message) = details;
  if (kIsWeb) return code == '2'; // MediaError.MEDIA_ERR_NETWORK.
  if (code == 'networkerror') return true; // Windows MediaPlayerError.
  // NSURLError transport failures and Media3's explicit network I/O codes.
  // Older Android players use code 0 for every source error, including 404s.
  if (const {
    '-1001',
    '-1003',
    '-1004',
    '-1005',
    '-1006',
    '-1009',
    '2001',
    '2002',
  }.contains(code)) {
    return true;
  }
  return const [
    'connection refused',
    'connection reset',
    'connection timed out',
    'network is unreachable',
    'failed host lookup',
    'unable to resolve host',
    'failed to resolve hostname',
    'temporary failure in name resolution',
    'network timeout',
    'no route to host',
    '网络错误',
    '网络连接已断开',
    '连接超时',
    '无法连接到服务器',
  ].any(message.contains);
}
