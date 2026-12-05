import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/network/address_pool.dart';
import '../../core/platform/platform_file_bridge.dart';
import '../../data/models/server_address.dart';

class PlaybackRouteUnavailable implements Exception {
  const PlaybackRouteUnavailable();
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
      final ambiguous = isAndroidPlaybackSourceError(error);
      if (!ambiguous && !isPlaybackConnectionError(error)) rethrow;
      if (isOffline()) throw const PlaybackRouteUnavailable();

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

bool isAndroidPlaybackSourceError(Object error) =>
    !kIsWeb &&
    defaultTargetPlatform == TargetPlatform.android &&
    error is PlayerException &&
    error.code == 0 &&
    error.message?.trim().toLowerCase() == 'source error';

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
  if (error is! PlayerException) return false;
  if (kIsWeb) return error.code == 2; // MediaError.MEDIA_ERR_NETWORK.
  // NSURLError transport failures and Media3's explicit network I/O codes.
  // Older Android players use code 0 for every source error, including 404s.
  if (const {
    -1001,
    -1003,
    -1004,
    -1005,
    -1006,
    -1009,
    2001,
    2002,
  }.contains(error.code)) {
    return true;
  }
  final message = error.message?.toLowerCase() ?? '';
  return const [
    'connection refused',
    'connection reset',
    'connection timed out',
    'network is unreachable',
    'failed host lookup',
    'unable to resolve host',
  ].any(message.contains);
}
