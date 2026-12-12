import 'dart:async';

import 'package:echoes/core/services/update_checker.dart';
import 'package:echoes/providers/app_update_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  var now = DateTime(2026, 12, 12, 23, 59);
  final requests = <bool>[];
  late String installed;
  late String stable;
  late String dev;
  var offline = <bool>{};

  void install(String version) {
    installed = version;
    PackageInfo.setMockInitialValues(
      appName: 'Echoes',
      packageName: 'com.az1n.echoes',
      version: version,
      buildNumber: '29',
      buildSignature: '',
    );
  }

  Future<UpdateCheckResult> fetch({required bool development}) async {
    requests.add(development);
    if (offline.contains(development)) throw StateError('offline');
    final version = development ? dev : stable;
    final tag = development ? version : 'v$version';
    return UpdateCheckResult(
      currentVersion: installed,
      latestVersion: version,
      hasUpdate: UpdateChecker.compareVersions(installed, version) < 0,
      githubReleaseUrl: 'https://github.com/Azincc/echo/releases/tag/$tag',
      assets: [
        ReleaseAsset(
          name: 'app.apk',
          size: 42,
          downloadUrl:
              'https://github.com/Azincc/echo/releases/download/$tag/app.apk',
        ),
      ],
    );
  }

  ProviderContainer launch() {
    final container = ProviderContainer(
      overrides: [
        availableUpdateProvider.overrideWith(
          (_) => AppUpdateNotifier(fetch: fetch, now: () => now),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests.clear();
    offline = {};
    now = DateTime(2026, 12, 12, 23, 59);
    install('1.1.9-dev.3');
    stable = '1.1.8';
    dev = '1.1.9-dev.4';
  });

  test(
    'stable never subscribes to dev, even after a manual preview check',
    () async {
      install('1.1.8');
      final app = launch();
      final updates = app.read(availableUpdateProvider.notifier);
      await Future.wait([updates.checkDaily(), updates.checkDaily()]);
      expect(requests, [false]);
      expect((await updates.check(development: true)).hasUpdate, isTrue);
      expect(app.read(availableUpdateProvider), isNull);
      now = now.add(const Duration(minutes: 2));
      stable = '1.1.9';
      await updates.checkDaily();
      expect(requests, [false, true, false]);
      expect(app.read(availableUpdateProvider)?.latestVersion, stable);
    },
  );

  test(
    'dev selects the highest compatible version and rechecks after midnight',
    () async {
      final app = launch();
      final updates = app.read(availableUpdateProvider.notifier);
      stable = '1.1.9';
      await updates.checkDaily();
      expect(app.read(availableUpdateProvider)?.latestVersion, stable);
      final reopened = launch();
      final next = reopened.read(availableUpdateProvider.notifier);
      await next.checkDaily();
      expect(reopened.read(availableUpdateProvider)?.latestVersion, stable);
      expect(requests, [false, true]);
      now = now.add(const Duration(minutes: 2));
      dev = '1.1.10-dev.1';
      await next.checkDaily();
      expect(reopened.read(availableUpdateProvider)?.latestVersion, dev);
      expect(requests, [false, true, false, true]);
      install('1.1.9');
      final upgraded = launch();
      await upgraded.read(availableUpdateProvider.notifier).checkDaily();
      expect(upgraded.read(availableUpdateProvider), isNull);
    },
  );

  test(
    'ignore survives relaunch, not a new release or explicit check',
    () async {
      final app = launch();
      final updates = app.read(availableUpdateProvider.notifier);
      await updates.checkDaily();
      final current = app.read(availableUpdateProvider)!;
      expect(await updates.ignore(current), isTrue);
      expect(app.read(availableUpdateProvider), isNull);
      final reopened = launch();
      final next = reopened.read(availableUpdateProvider.notifier);
      await next.checkDaily();
      expect(reopened.read(availableUpdateProvider), isNull);
      expect((await next.check(development: true)).latestVersion, dev);
      expect(reopened.read(availableUpdateProvider), isNull);
      dev = '1.1.9-dev.5';
      now = now.add(const Duration(days: 1));
      await next.checkDaily();
      expect(reopened.read(availableUpdateProvider)?.latestVersion, dev);
    },
  );

  test(
    'failed daily requests do not lose a working channel or retry on resume',
    () async {
      offline.add(false);
      final app = launch();
      final updates = app.read(availableUpdateProvider.notifier);
      await updates.checkDaily();
      expect(app.read(availableUpdateProvider)?.latestVersion, dev);
      now = now.add(const Duration(days: 1));
      offline.add(true);
      await updates.checkDaily();
      await updates.checkDaily();
      expect(app.read(availableUpdateProvider)?.latestVersion, dev);
      expect(requests, [false, true, false, true]);
    },
  );

  test('manual request shares an unfinished daily lookup', () async {
    install('1.1.8');
    final gate = Completer<void>();
    final started = Completer<void>();
    final updates = AppUpdateNotifier(
      fetch: ({required development}) async {
        started.complete();
        await gate.future;
        return fetch(development: development);
      },
    );
    addTearDown(updates.dispose);
    final background = updates.checkDaily();
    await started.future;
    final manual = updates.check(development: false);
    gate.complete();
    await background;
    await manual;
    expect(requests, [false]);
  });
}
