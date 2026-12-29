import 'dart:convert';

import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/services/update_checker.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/core/utils/logger.dart';
import 'package:echoes/data/models/appearance_settings.dart';
import 'package:echoes/data/sources/local_storage.dart';
import 'package:echoes/features/settings/pages/theme_settings_page.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/provider_config.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/features/settings/pages/app_settings_page.dart';
import 'package:echoes/features/settings/pages/cache_management_page.dart';
import 'package:echoes/features/settings/pages/cover_providers_page.dart';
import 'package:echoes/features/settings/pages/lyrics_providers_page.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/app_update_provider.dart';
import 'package:echoes/providers/audio_cache_provider.dart';
import 'package:echoes/providers/auth_provider.dart';
import 'package:echoes/providers/download_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/lyrics_cover_provider.dart';
import 'package:echoes/providers/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _TestAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CaptureShare extends SharePlatform {
  late XFile file;
  String? filename;

  @override
  Future<ShareResult> shareXFiles(
    List<XFile> files, {
    String? subject,
    String? text,
    Rect? sharePositionOrigin,
    List<String>? fileNameOverrides,
  }) async {
    file = files.single;
    filename = fileNameOverrides?.single;
    Logger.info('action while sharing');
    return const ShareResult('test', ShareResultStatus.success);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test(
    'legacy mode, OLED and reduced transparency survive an upgrade',
    () async {
      SharedPreferences.setMockInitialValues({
        'theme_mode': 'dark',
        'theme_seed_color': 0xFF884488,
        'appearance_settings_v1':
            '{"palette":"amoled","cornerStyle":"soft","glassMode":"solid",'
            '"textScale":1.2,"songRowStyle":"detailed","hapticLevel":"off"}',
      });
      final settings = await LocalStorage.getAppearanceSettings();
      expect(
        settings,
        const AppearanceSettings(
          mode: ThemeMode.dark,
          oled: true,
          glassQuality: EchoGlassQuality.minimal,
          textScale: 1.2,
          songRowStyle: EchoSongRowStyle.detailed,
          hapticLevel: EchoHapticLevel.off,
        ),
      );
      expect(settings.appearance.glassQuality, EchoGlassQuality.minimal);
      expect(
        AppearanceSettings.fromJson({'palette': 'contrast'}).glassQuality,
        EchoGlassQuality.minimal,
      );
      expect(
        AppearanceSettings.fromJson({'glassMode': 'light'}).glassQuality,
        EchoGlassQuality.minimal,
      );
      expect(
        AppearanceSettings.fromJson({'glassEnabled': false}).glassQuality,
        EchoGlassQuality.minimal,
      );
      expect(
        AppearanceSettings.fromJson({'glassEnabled': true}).glassQuality,
        EchoGlassQuality.auto,
      );
      expect(
        AppearanceSettings.fromJson({'glassQuality': 'standard'}).glassQuality,
        EchoGlassQuality.standard,
      );

      final updated = settings.copyWith(
        mode: ThemeMode.light,
        glassQuality: EchoGlassQuality.premium,
      );
      await LocalStorage.setAppearanceSettings(updated);
      expect(await LocalStorage.getAppearanceSettings(), updated);
      expect(updated.toJson()['glassQuality'], 'premium');
      expect(updated.toJson().keys, isNot(contains('palette')));
      expect(updated.toJson().keys, isNot(contains('cornerStyle')));
      expect(updated.toJson().keys, isNot(contains('glassMode')));
      expect(updated.toJson().keys, isNot(contains('glassEnabled')));
    },
  );

  test('invalid legacy settings and scales fall back safely', () async {
    for (final raw in ['NaN', 'Infinity', '-Infinity', null]) {
      expect(AppearanceSettings.fromJson({'textScale': raw}).textScale, 1.0);
    }
    expect(
      AppearanceSettings.fromJson({'textScale': 3}).textScale,
      AppearanceSettings.maxTextScale,
    );
    SharedPreferences.setMockInitialValues({
      'theme_mode': 2,
      'appearance_settings_v1': false,
    });
    expect(
      await LocalStorage.getAppearanceSettings(),
      const AppearanceSettings(),
    );
  });

  test('editing during initial load retains other saved preferences', () async {
    await LocalStorage.setAppearanceSettings(
      const AppearanceSettings(mode: ThemeMode.dark, textScale: 1.1),
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(themeSettingsProvider.notifier);
    await Future.wait([
      notifier.setDensity(EchoDensity.compact),
      notifier.setOled(true),
      notifier.setGlassQuality(EchoGlassQuality.minimal),
      notifier.setHapticLevel(EchoHapticLevel.strong),
    ]);

    const expected = AppearanceSettings(
      mode: ThemeMode.dark,
      textScale: 1.1,
      density: EchoDensity.compact,
      oled: true,
      glassQuality: EchoGlassQuality.minimal,
      hapticLevel: EchoHapticLevel.strong,
    );
    expect(container.read(themeSettingsProvider), expected);
    expect(await LocalStorage.getAppearanceSettings(), expected);
    await notifier.resetAppearance();
    expect(
      await LocalStorage.getAppearanceSettings(),
      const AppearanceSettings(mode: ThemeMode.dark),
    );
  });

  testWidgets('OLED switch and glass quality tier persist independently', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const ThemeSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['深色', '纯黑背景', '静态']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(
      await LocalStorage.getAppearanceSettings(),
      const AppearanceSettings(
        mode: ThemeMode.dark,
        oled: true,
        glassQuality: EchoGlassQuality.minimal,
      ),
    );
  });

  testWidgets(
    'accessible text size actions persist and reset the displayed scale',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const ThemeSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(EchoSlider),
        480,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.byType(EchoSlider));
      tester.semantics.increase(find.semantics.byLabel('文字大小'));
      await tester.pumpAndSettle();
      expect(
        (await LocalStorage.getAppearanceSettings()).textScale,
        greaterThan(1.0),
      );
      await tester.ensureVisible(find.text('恢复 100%'));
      await tester.tap(find.text('恢复 100%'));
      await tester.pumpAndSettle();
      expect((await LocalStorage.getAppearanceSettings()).textScale, 1.0);
      expect(find.text('100%'), findsOneWidget);
    },
  );

  testWidgets('startup shows a quiet update badge and ignoring clears it', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'Echoes',
      packageName: 'com.az1n.echoes',
      version: '1.1.9-dev.3',
      buildNumber: '292003',
      buildSignature: '',
    );
    final requests = <bool>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((_) => _TestAuthNotifier(AuthState())),
          librariesProvider.overrideWith((_) => Stream.value([])),
          availableUpdateProvider.overrideWith(
            (_) => AppUpdateNotifier(
              fetch: ({required bool development}) async {
                requests.add(development);
                return UpdateCheckResult(
                  currentVersion: '1.1.9-dev.3',
                  hasUpdate: development,
                  latestVersion: development ? '1.1.9-dev.4' : '1.1.8',
                  githubReleaseUrl:
                      'https://github.com/Azincc/echo/releases/tag/1.1.9-dev.4',
                );
              },
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Consumer(
            builder: (context, ref, _) {
              ref.watch(updateLifecycleProvider);
              return const Scaffold(body: AppSettingsButton());
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, [false, true]);
    expect(find.byType(Badge), findsOneWidget);
    expect(find.byType(EchoBottomSheet), findsNothing);
    await tester.tap(find.byType(AppSettingsButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('v1.1.9-dev.4'), findsOneWidget);
    await tester.tap(find.text('发现新开发版'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('忽略此版本'));
    await tester.pumpAndSettle();
    expect(find.text('发现新开发版'), findsNothing);
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(Badge), findsNothing);
    expect(requests, [false, true]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings shares all displayed diagnostics as a UTF-8 snapshot', (
    tester,
  ) async {
    final previous = SharePlatform.instance;
    final capture = _CaptureShare();
    SharePlatform.instance = capture;
    addTearDown(() {
      SharePlatform.instance = previous;
      Logger.clearBuffer();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((_) => _TestAuthNotifier(AuthState())),
          librariesProvider.overrideWith((_) => Stream.value([])),
          appVersionLabelProvider.overrideWith((_) async => 'v1.0.5'),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const AppSettingsPage(),
        ),
      ),
    );
    final export = find.text('导出诊断日志');
    await tester.scrollUntilVisible(
      export,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    Logger.clearBuffer();
    Logger.infoWithTag('NAV', '打开播放队列');
    Logger.infoWithTag('PLAYER', 'next requested');
    await tester.pumpAndSettle();
    expect(find.text('2 条'), findsOneWidget);

    final snapshot = Logger.exportLogs();
    await tester.tap(export);
    await tester.pumpAndSettle();

    expect(capture.file.mimeType, 'text/plain');
    expect(capture.filename, matches(r'^echoes_log_.*\.txt$'));
    expect(utf8.decode(await capture.file.readAsBytes()), snapshot);
    expect(snapshot.split('\n'), hasLength(2));
    expect(snapshot, contains('打开播放队列'));
    expect(snapshot, contains('next requested'));
    expect(Logger.exportLogs(), contains('exported 2 lines'));
    expect(find.text('4 条'), findsOneWidget);
  });

  testWidgets(
    'settings page groups sections cleanly and adapts library row for single vs multiple libraries',
    (tester) async {
      const address = ServerAddress(
        id: 'lan',
        libraryId: 'lib-1',
        label: '内网直连',
        url: 'https://music.local:4533',
        priority: 0,
        status: ServerAddressStatus.ok,
        lastLatencyMs: 9,
      );
      final primaryLib = MusicLibrary(
        id: 'lib-1',
        name: '主力曲库',
        username: 'alice',
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
        addresses: const [address],
      );
      final secondLib = MusicLibrary(
        id: 'lib-2',
        name: '古典精选',
        username: 'alice',
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      );

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<String>('single-lib-scope'),
          overrides: [
            authStateProvider.overrideWith(
              (_) => _TestAuthNotifier(
                AuthState(isAuthenticated: true, currentLibrary: primaryLib),
              ),
            ),
            activeAddressProvider.overrideWith((_) => address),
            librariesProvider.overrideWith((_) => Stream.value([primaryLib])),
            appVersionLabelProvider.overrideWith((_) async => 'v1.0.5'),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AppSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('服务器与连接'), findsOneWidget);
      expect(find.text('主力曲库'), findsOneWidget);
      expect(find.text('添加新音乐库'), findsOneWidget);
      expect(find.text('切换或添加音乐库'), findsNothing);
      expect(find.text('界面与外观'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('音频与播放'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('音频与播放'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<String>('multi-lib-scope'),
          overrides: [
            authStateProvider.overrideWith(
              (_) => _TestAuthNotifier(
                AuthState(isAuthenticated: true, currentLibrary: primaryLib),
              ),
            ),
            activeAddressProvider.overrideWith((_) => address),
            librariesProvider.overrideWith(
              (_) => Stream.value([primaryLib, secondLib]),
            ),
            appVersionLabelProvider.overrideWith((_) async => 'v1.0.5'),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AppSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('切换或添加音乐库'), findsOneWidget);
      expect(find.text('已存 2 个'), findsOneWidget);

      final aboutFinder = find.text('关于 Echoes');
      await tester.scrollUntilVisible(
        aboutFinder,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(aboutFinder);
      await tester.pumpAndSettle();
      await tester.tap(aboutFinder);
      await tester.pumpAndSettle();

      expect(find.text('v1.0.5 · MIT 开源许可'), findsOneWidget);
      expect(find.text('访问产品官网'), findsOneWidget);
      expect(find.text('GitHub 开源仓库'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'custom lyrics and cover providers expose URL template configuration',
    (tester) async {
      final lyricsConfigs = <ProviderConfig>[
        ProviderConfig(
          id: 'l-sub',
          sourceId: 'subsonic',
          enabled: true,
          priority: 0,
        ),
        ProviderConfig(
          id: 'l-custom',
          sourceId: 'custom',
          enabled: true,
          priority: 1,
        ),
      ];
      final coverConfigs = <ProviderConfig>[
        ProviderConfig(
          id: 'c-fanart',
          sourceId: 'fanart',
          enabled: true,
          priority: 0,
        ),
        ProviderConfig(
          id: 'c-custom',
          sourceId: 'custom',
          enabled: false,
          priority: 1,
          config: {'url': 'https://covers.example.org/{artist}/{album}'},
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<String>('lyrics-scope'),
          overrides: [
            lyricsProviderConfigsProvider.overrideWith(
              (_) => Stream.value(lyricsConfigs),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const LyricsProvidersPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('未配置地址'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('配置自定义源'));
      await tester.pumpAndSettle();
      expect(find.text('配置自定义歌词源'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'not-a-valid-url');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('请输入以 http:// 或 https:// 开头的有效地址'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey<String>('cover-scope'),
          overrides: [
            coverProviderConfigsProvider.overrideWith(
              (_) => Stream.value(coverConfigs),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const CoverProvidersPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('已配置'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('配置自定义源'));
      await tester.pumpAndSettle();
      expect(find.text('配置自定义封面源'), findsOneWidget);
      expect(
        find.text('https://covers.example.org/{artist}/{album}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cache management page switches cache limits with segmented bar',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            audioCacheSizeProvider.overrideWith((_) async => 128 * 1024 * 1024),
            imageCacheSizeProvider.overrideWith((_) async => 0),
            lyricsCacheCountProvider.overrideWith((_) async => 24),
            downloadedSongsProvider.overrideWith((_) async => const []),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const CacheManagementPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('128.0 MB'), findsOneWidget);
      expect(find.text('24 条歌词'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('缓存上限 4 GB'));
      await tester.pumpAndSettle();
      expect(find.text('上限 4.0 GB'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'vertical mode picker choices inherit outer group slot corners cleanly',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: ThemeSettingsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      const sceneCorner = Radius.circular(26);
      final systemRow = find.ancestor(
        of: find.text('跟随系统'),
        matching: find.byType(EchoPressable),
      );
      final lightRow = find.ancestor(
        of: find.text('浅色'),
        matching: find.byType(EchoPressable),
      );
      final darkRow = find.ancestor(
        of: find.text('深色'),
        matching: find.byType(EchoPressable),
      );
      expect(
        tester.widget<EchoPressable>(systemRow).borderRadius,
        const BorderRadius.vertical(top: sceneCorner),
      );
      expect(
        tester.widget<EchoPressable>(lightRow).borderRadius,
        BorderRadius.zero,
      );
      expect(
        tester.widget<EchoPressable>(darkRow).borderRadius,
        BorderRadius.zero,
      );
    },
  );

  testWidgets(
    'color theme picker orders celadon, crystal, cobalt, quartz with celadon default and persists',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              final settings = ref.watch(themeSettingsProvider);
              return MaterialApp(
                theme: AppTheme.light(appearance: settings.appearance),
                darkTheme: AppTheme.dark(
                  oled: settings.oled,
                  appearance: settings.appearance,
                ),
                themeMode: ThemeMode.dark,
                home: const ThemeSettingsPage(),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default is celadon (雾霭青玉), ordered 2 -> 1 -> 3 -> 4.
      expect(
        (await LocalStorage.getAppearanceSettings()).colorTheme,
        EchoColorTheme.celadon,
      );
      final celadonRect = tester.getRect(
        find.byKey(const ValueKey<String>('color-theme-celadon')),
      );
      final crystalRect = tester.getRect(
        find.byKey(const ValueKey<String>('color-theme-crystal')),
      );
      final cobaltRect = tester.getRect(
        find.byKey(const ValueKey<String>('color-theme-cobalt')),
      );
      final quartzRect = tester.getRect(
        find.byKey(const ValueKey<String>('color-theme-quartz')),
      );
      expect(celadonRect.left, lessThan(crystalRect.left));
      expect(celadonRect.top, lessThan(cobaltRect.top));
      expect(cobaltRect.left, lessThan(quartzRect.left));

      // Select crystal, cobalt, quartz and verify persistence + live theme swap.
      for (final theme in <EchoColorTheme>[
        EchoColorTheme.crystal,
        EchoColorTheme.cobalt,
        EchoColorTheme.quartz,
      ]) {
        await tester.tap(
          find.byKey(ValueKey<String>('color-theme-${theme.name}')),
        );
        await tester.pumpAndSettle();
        expect((await LocalStorage.getAppearanceSettings()).colorTheme, theme);
        final liveColors = tester
            .element(find.byType(ThemeSettingsPage))
            .echoColors;
        expect(liveColors, EchoColors.dark(theme: theme));
      }

      // Resetting appearance restores celadon default while preserving mode.
      final resetButton = find.text('恢复默认外观');
      await tester.scrollUntilVisible(
        resetButton,
        320,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(resetButton);
      await tester.pumpAndSettle();
      expect(
        (await LocalStorage.getAppearanceSettings()).colorTheme,
        EchoColorTheme.celadon,
      );

      // 200% text scale renders grouped choice rows cleanly without overflow.
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: ThemeSettingsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('雾霭青玉（默认）'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
