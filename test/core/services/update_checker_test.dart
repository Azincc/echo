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

  void installed(String version) {
    PackageInfo.setMockInitialValues(
      appName: 'Echoes',
      packageName: 'com.az1n.echoes',
      version: version,
      buildNumber: '17',
      buildSignature: '',
    );
  }

  setUp(() {
    requests.clear();
    installed('1.1.0');
  });

  const releases =
      'https://api.github.com/repos/Azincc/echo/releases?per_page=100';
  Map<String, dynamic> dev(String version) => {
    ...release(githubAsset.replaceFirst('v1.2.0', version)),
    'tag_name': version,
    'prerelease': true,
  };

  test('either channel can upgrade to the other, never downgrade', () async {
    for (final (current, target, expected) in [
      ('1.1.8', '1.1.9-dev.1', true),
      ('1.1.9-dev.9', '1.1.9-dev.10', true),
      ('1.1.9-dev.10', '1.1.9-dev.9', false),
      ('1.1.9-dev.10', '1.1.9', true),
      ('1.1.9-dev.10', '1.1.8', false),
      ('1.1.9', '1.1.9-dev.11', false),
      ('1.1.9', '1.1.10-dev.1', true),
      ('1.1.10-dev.1', '1.1.10-dev.1', false),
    ]) {
      installed(current);
      final development = target.contains('-dev.');
      final result = await UpdateChecker.check(
        development: development,
        client: clientFor({
          releases: [dev(target)],
          mirror: {...release(mirroredAsset), 'tag_name': 'v$target'},
        }),
      );
      expect(result.hasUpdate, expected, reason: '$current -> $target');
    }
  });

  test(
    'out-of-order builds, drafts and unrelated packages do not win',
    () async {
      final result = await UpdateChecker.check(
        development: true,
        client: clientFor({
          releases: [
            release(githubAsset),
            dev('1.1.9-dev.10'),
            dev('1.1.9-dev.9'),
            {...dev('1.1.9-dev.11'), 'assets': []},
            {...dev('1.1.9-dev.12'), 'draft': true},
            {...dev('1.1.9-dev.13'), 'prerelease': false},
            {
              ...dev('1.1.9-dev.14'),
              'assets': [
                {
                  'name': 'app.ipa',
                  'size': 24,
                  'browser_download_url': githubAsset,
                },
              ],
            },
            {
              ...dev('1.1.9-dev.15'),
              'assets': [
                {
                  'name': 'app.apk',
                  'size': 0,
                  'state': 'starter',
                  'browser_download_url': githubAsset,
                },
              ],
            },
          ],
        }),
      );
      expect(result.latestVersion, '1.1.9-dev.10');
      expect(result.githubReleaseUrl, endsWith('/tag/1.1.9-dev.10'));
    },
  );

  test('stable channel never offers preview releases', () async {
    final result = await UpdateChecker.check(
      client: clientFor({
        mirror: dev('1.2.1-dev.1'),
        github: release(githubAsset),
      }),
    );
    expect(requests, [mirror, github]);
    expect(result.latestVersion, '1.2.0');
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
