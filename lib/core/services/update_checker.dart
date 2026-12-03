import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../utils/logger.dart';

/// Represents the result of an update check.
@immutable
class UpdateCheckResult {
  /// Whether a newer version is available.
  final bool hasUpdate;

  /// Current app version string (e.g. "0.3.2").
  final String currentVersion;

  /// Latest release version string from GitHub (e.g. "0.4.0").
  final String latestVersion;

  /// GitHub page for the exact tag offered by the update check.
  final String githubReleaseUrl;

  /// Release notes body (markdown).
  final String? releaseNotes;

  /// Direct download URLs for release assets (APK, etc.).
  final List<ReleaseAsset> assets;

  const UpdateCheckResult({
    required this.hasUpdate,
    required this.currentVersion,
    required this.latestVersion,
    required this.githubReleaseUrl,
    this.releaseNotes,
    this.assets = const [],
  });
}

@immutable
class ReleaseAsset {
  final String name;
  final String downloadUrl;
  final int size;

  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.size,
  });
}

/// Reads the official release mirror with GitHub Releases as a fallback.
class UpdateChecker {
  static const _logTag = 'UPDATE';
  static const _mirrorHost = 'echoesmusic.app';
  static const officialDownloadsUrl = 'https://$_mirrorHost/releases/';
  static const _mirrorUrl = 'https://$_mirrorHost/api/releases/latest';
  static const _githubUrl =
      'https://api.github.com/repos/Azincc/echo/releases/latest';
  static final _releaseTag = RegExp(r'^v?(\d+\.\d+\.\d+)$');

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: {'Accept': 'application/vnd.github+json'},
    ),
  );

  static Future<UpdateCheckResult> check({Dio? client}) async {
    final http = client ?? _dio;
    final currentVersion = (await PackageInfo.fromPlatform()).version;
    try {
      return await _fetchLatest(http, _mirrorUrl, currentVersion);
    } catch (error) {
      Logger.warnWithTag(
        _logTag,
        'Release mirror unavailable, trying GitHub: $error',
      );
    }
    return _fetchLatest(http, _githubUrl, currentVersion);
  }

  static Future<UpdateCheckResult> _fetchLatest(
    Dio http,
    String endpoint,
    String currentVersion,
  ) async {
    final response = await http.get<Object?>(endpoint);
    final data = response.data;
    if (data is! Map<String, dynamic> ||
        data['tag_name'] is! String ||
        data['assets'] is! List) {
      throw const FormatException('Invalid release response');
    }
    final tag = data['tag_name'] as String;
    final version = _releaseTag.firstMatch(tag)?.group(1);
    if (version == null) throw const FormatException('Invalid release tag');
    final assets = <ReleaseAsset>[];
    for (final asset in data['assets'] as List) {
      if (asset case {
        'name': String name,
        'size': int size,
      } when name.trim().isNotEmpty && size >= 0) {
        assets.add(
          ReleaseAsset(
            name: name,
            size: size,
            downloadUrl: _releaseLink(asset['browser_download_url']),
          ),
        );
      } else {
        throw const FormatException('Invalid release asset');
      }
    }
    return UpdateCheckResult(
      hasUpdate: _compareVersions(currentVersion, version) < 0,
      currentVersion: currentVersion,
      latestVersion: version,
      githubReleaseUrl: 'https://github.com/Azincc/echo/releases/tag/$tag',
      releaseNotes: data['body'] as String?,
      assets: assets,
    );
  }

  static String _releaseLink(Object? value) {
    final url = value is String ? Uri.tryParse(value) : null;
    if (url == null ||
        url.scheme != 'https' ||
        url.userInfo.isNotEmpty ||
        url.port != 443 ||
        !(url.host == _mirrorHost ||
            (url.host == 'github.com' &&
                url.path.toLowerCase().startsWith('/azincc/echo/releases/')))) {
      throw const FormatException('Invalid release URL');
    }
    return url.toString();
  }

  /// Compare two semver-like version strings.
  /// Returns negative if a < b, 0 if equal, positive if a > b.
  static int _compareVersions(String a, String b) {
    final aParts = a.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final bParts = b.split('.').map((s) => int.tryParse(s) ?? 0).toList();
    final length = aParts.length > bParts.length
        ? aParts.length
        : bParts.length;

    for (var i = 0; i < length; i++) {
      final av = i < aParts.length ? aParts[i] : 0;
      final bv = i < bParts.length ? bParts[i] : 0;
      if (av != bv) return av.compareTo(bv);
    }
    return 0;
  }
}
