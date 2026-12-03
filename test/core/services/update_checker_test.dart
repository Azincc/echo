import 'package:dio/dio.dart';
import 'package:echoes/core/services/update_checker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  const mirror = 'https://echoesmusic.app/api/releases/latest';
  const github = 'https://api.github.com/repos/Azincc/echo/releases/latest';
  const page = 'https://github.com/Azincc/echo/releases/tag/v1.2.0';
  const mirroredAsset = 'https://echoesmusic.app/download/v1.2.0/app.apk';
  const githubAsset =
      'https://github.com/Azincc/echo/releases/download/v1.2.0/app.apk';

  Map<String, dynamic> release(String downloadUrl) => {
    'tag_name': 'v1.2.0',
    'html_url': page,
    'body': 'Release notes',
    'assets': [
      {'name': 'app.apk', 'size': 42, 'browser_download_url': downloadUrl},
    ],
  };

  final requests = <String>[];
  Dio clientFor(Map<String, Object> responses) {
    return Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final url = options.uri.toString();
            requests.add(url);
            final data = responses[url];
            if (data == null) {
              handler.reject(DioException(requestOptions: options));
            } else {
              handler.resolve(Response(requestOptions: options, data: data));
            }
          },
        ),
      );
  }

  setUp(() {
    requests.clear();
    PackageInfo.setMockInitialValues(
      appName: 'Echoes',
      packageName: 'com.az1n.echoes',
      version: '1.1.0',
      buildNumber: '17',
      buildSignature: '',
    );
  });

  test('prefers the official mirror and preserves its download URLs', () async {
    final result = await UpdateChecker.check(
      client: clientFor({
        mirror: {
          ...release(mirroredAsset),
          'html_url': 'https://echoesmusic.app/releases/',
        },
      }),
    );
    expect(requests, [mirror]);
    expect(result.hasUpdate, isTrue);
    expect(result.latestVersion, '1.2.0');
    expect(
      UpdateChecker.officialDownloadsUrl,
      'https://echoesmusic.app/releases/',
    );
    expect(result.githubReleaseUrl, page);
    expect(result.releaseNotes, 'Release notes');
    expect(result.assets.single.downloadUrl, mirroredAsset);
  });

  test(
    'falls back on invalid mirror data and keeps GitHub downloads',
    () async {
      for (final invalid in [
        '<html>Not found</html>',
        release('https://example.com/app.apk'),
      ]) {
        requests.clear();
        final result = await UpdateChecker.check(
          client: clientFor({mirror: invalid, github: release(githubAsset)}),
        );
        expect(requests, [mirror, github]);
        expect(result.githubReleaseUrl, page);
        expect(result.assets.single.downloadUrl, githubAsset);
      }
    },
  );

  test('reports failure when both sources are unavailable', () async {
    await expectLater(
      UpdateChecker.check(client: clientFor({})),
      throwsA(isA<DioException>()),
    );
    expect(requests, [mirror, github]);
  });
}
