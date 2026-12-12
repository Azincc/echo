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
  static const _githubReleases =
      'https://api.github.com/repos/Azincc/echo/releases?per_page=100';
  static const _mirrorReleases = 'https://$_mirrorHost/api/releases';
  static final _releaseTag = RegExp(r'^v?(\d+\.\d+\.\d+)$');
  static final _devTag = RegExp(r'^\d+\.\d+\.\d+-dev\.[1-9]\d{0,3}$');

  // The iOS bundle only accepts numeric versions, unlike Android versionName.
  static String displayVersion(String nativeVersion) {
    const dev = String.fromEnvironment('ECHOES_DEV_VERSION');
    return dev.isNotEmpty ? dev : nativeVersion.trim();
  }

  static final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: {'Accept': 'application/vnd.github+json'},
    ),
  );

  static Future<UpdateCheckResult> check({
    Dio? client,
    bool development = false,
  }) async {
    final http = client ?? _dio;
    final current = displayVersion((await PackageInfo.fromPlatform()).version);
    Future<UpdateCheckResult> fetch(String endpoint) async {
      final data = (await http.get<Object?>(endpoint)).data;
      if (development) return _latestDev(data, current);
      if (data is! Map<String, dynamic> ||
          data['draft'] == true ||
          data['prerelease'] == true) {
        throw const FormatException('Invalid stable release');
      }
      final tag = data['tag_name'];
      final version = tag is String
          ? _releaseTag.firstMatch(tag)?.group(1)
          : null;
      if (version == null) throw const FormatException('Invalid release tag');
      return _result(data, current, version);
    }

    // The stable mirror has a dedicated endpoint. For development, query GitHub
    // first because the mirror's snapshot may predate the most recent commit.
    try {
      return await fetch(development ? _githubReleases : _mirrorUrl);
    } catch (error) {
      Logger.warnWithTag(_logTag, 'Retrying release check on fallback: $error');
    }
    return fetch(development ? _mirrorReleases : _githubUrl);
  }

  static UpdateCheckResult _latestDev(Object? data, String current) {
    if (data is! List) throw const FormatException('Invalid release list');
    UpdateCheckResult? latest;
    final extension = defaultTargetPlatform == TargetPlatform.iOS
        ? '.ipa'
        : '.apk';
    for (final release in data.whereType<Map<String, dynamic>>()) {
      final tag = release['tag_name'];
      if (tag is! String ||
          !_devTag.hasMatch(tag) ||
          release['prerelease'] != true ||
          release['draft'] == true) {
        continue;
      }
      if (latest != null && _compareVersions(tag, latest.latestVersion) <= 0) {
        continue;
      }
      final candidate = _result(release, current, tag);
      if (candidate.assets.any((file) => file.name.endsWith(extension))) {
        latest = candidate;
      }
    }
    if (latest == null) throw const FormatException('No development packages');
    return latest;
  }

  static UpdateCheckResult _result(
    Map<String, dynamic> data,
    String currentVersion,
    String version,
  ) {
    if (data['assets'] is! List) {
      throw const FormatException('Invalid release assets');
    }
    final tag = data['tag_name'] as String;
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

  // A stable patch follows all its development builds. Build numbers must be
  // compared numerically: 1.1.9-dev.9 < 1.1.9-dev.10 < 1.1.9 < 1.1.10-dev.1.
  static int _compareVersions(String a, String b) {
    List<int> parts(String value) {
      final split = value.split('-dev.');
      return [
        ...split.first.split('.').map((s) => int.tryParse(s) ?? 0),
        split.length == 1 ? 10000 : int.tryParse(split.last) ?? 0,
      ];
    }

    final left = parts(a);
    final right = parts(b);
    for (var i = 0; i < left.length && i < right.length; i++) {
      if (left[i] != right[i]) return left[i].compareTo(right[i]);
    }
    return left.length.compareTo(right.length);
  }
}
