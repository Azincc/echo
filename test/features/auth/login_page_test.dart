import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/data/repositories/auth_repository.dart';
import 'package:echoes/features/auth/pages/login_page.dart';
import 'package:echoes/providers/auth_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../helpers/mocks.dart';
import '../../helpers/standard_glass_host.dart';

class _FakeAuthRepository extends AuthRepository {
  ServerCapabilities Function(String url)? onDetect;
  LoginResult Function({
    required String serverUrl,
    required String username,
    required String password,
    String? libraryName,
    String? addressLabel,
  })?
  onPasswordLogin;
  LoginResult Function({
    required String serverUrl,
    required String username,
    required String apiKey,
    String? libraryName,
    String? addressLabel,
  })?
  onApiKeyLogin;

  @override
  Future<ServerCapabilities> detectServerCapabilities(String serverUrl) async {
    if (onDetect != null) return onDetect!(serverUrl);
    return ServerCapabilities(
      isOpenSubsonic: true,
      serverType: 'navidrome',
      serverVersion: '0.53.3',
      supportsApiKey: true,
      latencyMs: 18,
    );
  }

  @override
  Future<LoginResult> loginWithPassword({
    required String serverUrl,
    required String username,
    required String password,
    String? libraryName,
    String? addressLabel,
  }) async {
    if (onPasswordLogin != null) {
      return onPasswordLogin!(
        serverUrl: serverUrl,
        username: username,
        password: password,
        libraryName: libraryName,
        addressLabel: addressLabel,
      );
    }
    return LoginResult(
      success: true,
      library: _sampleLibrary(
        serverUrl: serverUrl,
        username: username,
        libraryName: libraryName,
        addressLabel: addressLabel,
        authType: MusicLibraryAuthType.token,
      ),
    );
  }

  @override
  Future<LoginResult> loginWithApiKey({
    required String serverUrl,
    required String username,
    required String apiKey,
    String? libraryName,
    String? addressLabel,
  }) async {
    if (onApiKeyLogin != null) {
      return onApiKeyLogin!(
        serverUrl: serverUrl,
        username: username,
        apiKey: apiKey,
        libraryName: libraryName,
        addressLabel: addressLabel,
      );
    }
    return LoginResult(
      success: true,
      library: _sampleLibrary(
        serverUrl: serverUrl,
        username: username,
        libraryName: libraryName,
        addressLabel: addressLabel,
        authType: MusicLibraryAuthType.apiKey,
      ),
    );
  }

  static MusicLibrary _sampleLibrary({
    required String serverUrl,
    required String username,
    required MusicLibraryAuthType authType,
    String? libraryName,
    String? addressLabel,
  }) {
    final now = DateTime(2026);
    return MusicLibrary(
      id: 'lib-1',
      name: (libraryName ?? '').isNotEmpty ? libraryName! : 'Navidrome',
      authType: authType,
      username: username,
      isActive: true,
      addresses: <ServerAddress>[
        ServerAddress(
          id: 'addr-1',
          libraryId: 'lib-1',
          label: (addressLabel ?? '').isNotEmpty ? addressLabel! : 'Primary',
          url: serverUrl,
          priority: 0,
        ),
      ],
      createdAt: now,
      updatedAt: now,
    );
  }
}

class _RecordingLibraryRepository extends EmptyLibraryRepository {
  final List<MusicLibrary> added = <MusicLibrary>[];
  String? activeId;

  @override
  Future<void> addLibrary(MusicLibrary library) async {
    added.add(library);
  }

  @override
  Future<void> setActiveLibrary(String libraryId) async {
    activeId = libraryId;
  }
}

void main() {
  group('URL quick-fill helpers', () {
    test('applyServerUrlScheme inserts or replaces protocol cleanly', () {
      expect(applyServerUrlScheme('', 'https'), 'https://');
      expect(
        applyServerUrlScheme('music.example.com', 'https'),
        'https://music.example.com',
      );
      expect(
        applyServerUrlScheme('http://192.168.1.10:4533', 'https'),
        'https://192.168.1.10:4533',
      );
      expect(
        applyServerUrlScheme('https://192.168.1.10:4533', 'http'),
        'http://192.168.1.10:4533',
      );
    });

    test('toggleServerUrlPort inserts, replaces, and removes port 4533', () {
      final fromEmpty = toggleServerUrlPort('', 4533);
      expect(fromEmpty.text, 'http://:4533');
      expect(fromEmpty.selection.baseOffset, 'http://'.length);

      final toggledOffEmptyHost = toggleServerUrlPort('http://:4533', 4533);
      expect(toggledOffEmptyHost.text, 'http://');

      final withHost = toggleServerUrlPort('http://192.168.1.8', 4533);
      expect(withHost.text, 'http://192.168.1.8:4533');

      final removedFromHost = toggleServerUrlPort(
        'http://192.168.1.8:4533/sub',
        4533,
      );
      expect(removedFromHost.text, 'http://192.168.1.8/sub');
    });
  });

  group('LoginPage Liquid Glass first-screen UX', () {
    Future<void> pumpLoginPage(
      WidgetTester tester, {
      required _FakeAuthRepository authRepository,
      _RecordingLibraryRepository? libraryRepository,
      ThemeData? theme,
      Size size = const Size(360, 800),
      double textScale = 1.0,
      bool highContrast = false,
      bool useGlass = true,
      bool withRouter = false,
      ValueChanged<String>? onHomeReached,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final libs = libraryRepository ?? _RecordingLibraryRepository();
      Widget app;
      if (withRouter) {
        final router = GoRouter(
          initialLocation: '/login',
          routes: <RouteBase>[
            GoRoute(path: '/login', builder: (_, _) => const LoginPage()),
            GoRoute(
              path: '/home',
              builder: (_, _) {
                onHomeReached?.call('/home');
                return const Scaffold(body: Text('HOME_SCREEN'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);
        app = MaterialApp.router(
          theme: theme ?? AppTheme.dark(),
          routerConfig: router,
          builder: (context, child) {
            final mq = MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              highContrast: highContrast,
            );
            return MediaQuery(
              data: mq,
              child: useGlass ? StandardGlassHost(child: child!) : child!,
            );
          },
        );
      } else {
        app = MaterialApp(
          theme: theme ?? AppTheme.dark(),
          home: const LoginPage(),
          builder: (context, child) {
            final mq = MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              highContrast: highContrast,
            );
            return MediaQuery(
              data: mq,
              child: useGlass ? StandardGlassHost(child: child!) : child!,
            );
          },
        );
      }

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            authRepositoryProvider.overrideWithValue(authRepository),
            libraryRepositoryProvider.overrideWithValue(libs),
          ],
          child: app,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'renders Liquid Glass surfaces and fits core connect flow above the fold on 360x800',
      (tester) async {
        final repo = _FakeAuthRepository();
        await pumpLoginPage(tester, authRepository: repo);

        expect(find.text('连接到服务器'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('connect-stage-atmosphere')),
          findsOneWidget,
        );
        expect(find.byType(EchoGlassSurface), findsWidgets);
        expect(find.byType(GlassSegmentedControl), findsOneWidget);
        expect(find.bySemanticsLabel('连接说明'), findsOneWidget);
        expect(find.bySemanticsLabel('外观与触觉'), findsOneWidget);

        // Optional fields stay collapsed on the first screen so core fields fit.
        expect(
          find.byKey(const ValueKey<String>('library-name-field')),
          findsNothing,
        );

        final submitRect = tester.getRect(
          find.byKey(const ValueKey<String>('connect-server-submit')),
        );
        expect(
          submitRect.bottom,
          lessThanOrEqualTo(800),
          reason:
              'Primary Connect CTA must be visible on the 360x800 first screen without scrolling.',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'quick-fill glass pills, server probe, and API Key login work end-to-end',
      (tester) async {
        String? detectedUrl;
        String? loggedInApiKey;
        String? loggedInUrl;
        String? navigatedTo;

        final repo = _FakeAuthRepository()
          ..onDetect = (url) {
            detectedUrl = url;
            return ServerCapabilities(
              isOpenSubsonic: true,
              serverType: 'navidrome',
              serverVersion: '0.53.3',
              supportsApiKey: true,
              latencyMs: 12,
            );
          }
          ..onApiKeyLogin =
              ({
                required serverUrl,
                required username,
                required apiKey,
                libraryName,
                addressLabel,
              }) {
                loggedInUrl = serverUrl;
                loggedInApiKey = apiKey;
                return LoginResult(
                  success: true,
                  library: _FakeAuthRepository._sampleLibrary(
                    serverUrl: serverUrl,
                    username: username,
                    libraryName: libraryName,
                    addressLabel: addressLabel,
                    authType: MusicLibraryAuthType.apiKey,
                  ),
                );
              };

        final libs = _RecordingLibraryRepository();
        await pumpLoginPage(
          tester,
          authRepository: repo,
          libraryRepository: libs,
          withRouter: true,
          onHomeReached: (route) => navigatedTo = route,
        );

        // Enter bare host and tap https:// quick pill.
        await tester.enterText(
          find.byKey(const ValueKey<String>('server-url-field')),
          'music.example.com',
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey<String>('quick-scheme-https')),
        );
        await tester.pumpAndSettle();

        // Tap probe pill to inspect server capabilities.
        await tester.tap(
          find.byKey(const ValueKey<String>('probe-server-pill')),
        );
        await tester.pumpAndSettle();

        expect(detectedUrl, 'https://music.example.com');
        expect(find.text('已连通 · Navidrome 0.53.3'), findsOneWidget);
        expect(
          find.textContaining('OpenSubsonic · 支持 API Key'),
          findsOneWidget,
        );

        // Switch Liquid Glass auth segment to API Key.
        await tester.tap(find.text('API Key'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('login-username-field')),
          'alice',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('login-api-key-field')),
          'nd-api-key-123',
        );
        await tester.pump();

        // Toggle visibility on API Key field.
        await tester.tap(
          find.byKey(const ValueKey<String>('toggle-api-key-visibility')),
        );
        await tester.pump();
        expect(find.bySemanticsLabel('隐藏 API Key'), findsOneWidget);

        final submit = find.byKey(
          const ValueKey<String>('connect-server-submit'),
        );
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        await tester.pumpAndSettle();

        expect(loggedInUrl, 'https://music.example.com');
        expect(loggedInApiKey, 'nd-api-key-123');
        expect(libs.added.length, 1);
        expect(navigatedTo, '/home');
      },
    );

    testWidgets(
      'requires confirmation for insecure HTTP and submits optional naming fields',
      (tester) async {
        String? capturedLibraryName;
        String? capturedAddressLabel;
        var loginCalls = 0;

        final repo = _FakeAuthRepository()
          ..onPasswordLogin =
              ({
                required serverUrl,
                required username,
                required password,
                libraryName,
                addressLabel,
              }) {
                loginCalls++;
                capturedLibraryName = libraryName;
                capturedAddressLabel = addressLabel;
                return LoginResult(
                  success: true,
                  library: _FakeAuthRepository._sampleLibrary(
                    serverUrl: serverUrl,
                    username: username,
                    libraryName: libraryName,
                    addressLabel: addressLabel,
                    authType: MusicLibraryAuthType.token,
                  ),
                );
              };

        await pumpLoginPage(tester, authRepository: repo);

        await tester.enterText(
          find.byKey(const ValueKey<String>('server-url-field')),
          '192.168.1.20',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('quick-scheme-http')),
        );
        await tester.tap(find.byKey(const ValueKey<String>('quick-port-4533')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('login-username-field')),
          'admin',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('login-password-field')),
          'secret',
        );

        // Expand optional naming section and fill custom names.
        await tester.tap(
          find.byKey(const ValueKey<String>('toggle-optional-naming')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('library-name-field')),
          '家庭 NAS',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('address-label-field')),
          '家里局域网',
        );
        await tester.pump();

        final submit = find.byKey(
          const ValueKey<String>('connect-server-submit'),
        );
        await tester.ensureVisible(submit);
        await tester.pumpAndSettle();
        await tester.tap(submit);
        await tester.pumpAndSettle();

        // Insecure HTTP sheet appears first; cancelling aborts login.
        expect(find.text('HTTP 连接不安全'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(loginCalls, 0);

        // Confirming HTTP proceeds with login.
        await tester.tap(submit);
        await tester.pumpAndSettle();
        await tester.tap(find.text('仍然继续'));
        await tester.pumpAndSettle();

        expect(loginCalls, 1);
        expect(capturedLibraryName, '家庭 NAS');
        expect(capturedAddressLabel, '家里局域网');
      },
    );

    testWidgets(
      'adapts cleanly to 200% large text, high-contrast solid mode, OLED, and expanded two-column layout',
      (tester) async {
        final repo = _FakeAuthRepository();

        // 1. 200% text scale on 360x800 compact screen: zero overflow.
        await pumpLoginPage(
          tester,
          authRepository: repo,
          theme: AppTheme.light(),
          size: const Size(360, 800),
          textScale: 2.0,
        );
        expect(find.text('连接到服务器'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 2. High-contrast solid fallback & OLED dark mode.
        await pumpLoginPage(
          tester,
          authRepository: repo,
          theme: AppTheme.dark(oled: true),
          highContrast: true,
        );
        expect(
          find.byKey(const ValueKey<String>('connect-stage-atmosphere')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);

        // 3. Expanded 1080x800 desktop two-column stage + connection guide sheet.
        await pumpLoginPage(
          tester,
          authRepository: repo,
          theme: AppTheme.dark(),
          size: const Size(1080, 800),
        );
        expect(find.text('自建曲库直连'), findsOneWidget);
        expect(find.text('多线路无感切换'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('连接说明'));
        await tester.pumpAndSettle();
        expect(find.text('连接说明'), findsOneWidget);
        expect(find.text('服务器地址格式'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
