import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'core/design/echo_design.dart';
import 'core/utils/toast_notifier.dart';
import 'core/theme/app_theme.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

import 'features/auth/pages/login_page.dart';
import 'providers/app_update_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/theme_provider.dart';
import 'widgets/main_scaffold.dart';
import 'features/discover/pages/discover_page.dart';
import 'features/discover/pages/search_page.dart';
import 'features/library/pages/library_page.dart';
import 'features/library/pages/edit_library_page.dart';

/// 应用主入口 Widget
class App extends ConsumerWidget {
  const App({super.key});

  bool _isDesktopScaledPlatform() {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS;
  }

  double _resolveDesktopTextScale(MediaQueryData mediaQueryData) {
    final width = mediaQueryData.size.width;
    final shortestSide = mediaQueryData.size.shortestSide;
    final longestPhysicalSide =
        mediaQueryData.size.longestSide * mediaQueryData.devicePixelRatio;

    if (longestPhysicalSide >= 3800 || width >= 2200 || shortestSide >= 1400) {
      return 0.86;
    }
    if (longestPhysicalSide >= 3000 || width >= 1800 || shortestSide >= 1100) {
      return 0.90;
    }
    if (longestPhysicalSide >= 2400 || width >= 1440 || shortestSide >= 900) {
      return 0.95;
    }
    return 1.0;
  }

  VisualDensity _resolveDesktopVisualDensity(double scaleFactor) {
    if (scaleFactor <= 0.86) {
      return const VisualDensity(horizontal: -2, vertical: -2);
    }
    if (scaleFactor <= 0.90) {
      return const VisualDensity(horizontal: -1.5, vertical: -1.5);
    }
    if (scaleFactor < 1.0) {
      return const VisualDensity(horizontal: -1, vertical: -1);
    }
    return VisualDensity.standard;
  }

  SystemUiOverlayStyle _systemUiOverlayStyle(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarColor: theme.scaffoldBackgroundColor,
      systemNavigationBarDividerColor: theme.dividerColor,
      systemNavigationBarIconBrightness: dark
          ? Brightness.light
          : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(updateLifecycleProvider);
    final router = ref.watch(routerProvider);
    final themeSettings = ref.watch(themeSettingsProvider);
    final appearance = themeSettings.appearance;

    return MaterialApp.router(
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        overscroll: false,
        scrollbars: false,
      ),
      title: 'echoes',
      theme: AppTheme.light(
        seedColor: themeSettings.seedColor,
        palette: appearance.palette,
        cornerStyle: appearance.cornerStyle,
        density: appearance.density,
        appearance: appearance.appearance,
      ),
      darkTheme: AppTheme.dark(
        seedColor: themeSettings.seedColor,
        palette: appearance.palette,
        cornerStyle: appearance.cornerStyle,
        density: appearance.density,
        appearance: appearance.appearance,
      ),
      themeMode: themeSettings.mode,
      routerConfig: router,
      scaffoldMessengerKey: rootScaffoldMessengerKey,
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          ToastNotifier.flush();
        });
        final mediaQueryData = MediaQuery.of(context);
        Widget content = child!;

        // High-DPI desktop windows can feel oversized with the default
        // metrics. Apply a mild adaptive scale-down for Windows/macOS while
        // leaving smaller desktop windows untouched. The in-app text scale
        // composes with the platform scaler instead of replacing it, so
        // non-linear system font scaling keeps working.
        final desktopTextScale = _isDesktopScaledPlatform()
            ? _resolveDesktopTextScale(mediaQueryData)
            : 1.0;
        final combinedTextScale = appearance.textScale * desktopTextScale;
        if (combinedTextScale != 1.0) {
          content = MediaQuery(
            data: mediaQueryData.copyWith(
              textScaler: _ScaledTextScaler(
                mediaQueryData.textScaler,
                combinedTextScale,
              ),
            ),
            child: content,
          );
        }
        if (desktopTextScale < 1.0) {
          content = Theme(
            data: Theme.of(context).copyWith(
              visualDensity: _resolveDesktopVisualDensity(desktopTextScale),
            ),
            child: content,
          );
        }

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: _systemUiOverlayStyle(context),
          child: EchoGlassHost(child: content),
        );
      },
    );
  }
}

/// Multiplies an existing scaler so in-app text scaling composes with the
/// platform's font scaling, including Android's non-linear curve.
class _ScaledTextScaler extends TextScaler {
  const _ScaledTextScaler(this._base, this._factor);

  final TextScaler _base;
  final double _factor;

  @override
  bool operator ==(Object other) =>
      other is _ScaledTextScaler &&
      other._base == _base &&
      other._factor == _factor;

  @override
  int get hashCode => Object.hash(_base, _factor);

  @override
  double scale(double fontSize) => _base.scale(fontSize) * _factor;

  @override
  @Deprecated('Use scale instead')
  double get textScaleFactor => _base.textScaleFactor * _factor;
}

/// 路由配置
final _homeBranchNavigatorKey = GlobalKey<NavigatorState>();
final _libraryBranchNavigatorKey = GlobalKey<NavigatorState>();

final _branchNavigatorKeys = <GlobalKey<NavigatorState>>[
  _homeBranchNavigatorKey,
  _libraryBranchNavigatorKey,
];

Page<void> _echoRoutePage(GoRouterState state, Widget child) {
  return EchoTransitionPage<void>(
    key: state.pageKey,
    name: state.name ?? state.path,
    arguments: <String, String>{
      ...state.pathParameters,
      ...state.uri.queryParameters,
    },
    restorationId: state.pageKey.value,
    child: child,
  );
}

Widget buildEchoBranchContainer(
  BuildContext context,
  StatefulNavigationShell shell,
  List<Widget> branches,
) {
  final active = shell.currentIndex;
  final motion = context.echoMotion;
  final duration = motion.resolve(context, motion.feedback);

  return IndexedStack(
    index: active,
    sizing: StackFit.expand,
    children: [
      for (var i = 0; i < branches.length; i++)
        AnimatedOpacity(
          opacity: i == active || duration == Duration.zero ? 1 : 0.72,
          duration: i == active ? duration : Duration.zero,
          curve: motion.easeOut,
          child: TickerMode(
            enabled: i == active,
            child: HeroMode(enabled: i == active, child: branches[i]),
          ),
        ),
    ],
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  // 定义 NavigatorKey，以便在 ShellRoute 中使用
  final rootNavigatorKey = GlobalKey<NavigatorState>();

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/home',
    errorPageBuilder: (context, state) => _echoRoutePage(
      state,
      EchoScaffold(
        body: EchoErrorState(
          icon: AppIcons.help,
          title: '找不到这个页面',
          description: '请检查链接，或返回音乐流。',
          actionLabel: '返回音乐流',
          onAction: () => context.go('/home'),
        ),
      ),
    ),
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      final isGoingToLogin = state.matchedLocation == '/login';
      final isAddingLibrary = state.uri.queryParameters['add'] == 'true';

      // 初始化中，不做任何重定向，保持在 /home
      if (authState.isInitializing) {
        return null;
      }

      // 如果已认证且正在去登录页，且不是为了添加新库，重定向到主页
      if (authState.isAuthenticated && isGoingToLogin && !isAddingLibrary) {
        return '/home';
      }

      // 如果未认证且不在登录页，重定向到登录页
      if (!authState.isAuthenticated && !isGoingToLogin) {
        return '/login';
      }

      return null;
    },
    routes: [
      // 登录页
      GoRoute(
        path: '/login',
        pageBuilder: (context, state) =>
            _echoRoutePage(state, const LoginPage()),
      ),
      // Library Edit
      GoRoute(
        path: '/library/edit/:id',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _echoRoutePage(
          state,
          EditLibraryPage(libraryId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/explore',
        redirect: (context, state) => '/home/search?source=explore',
      ),
      // StatefulShellRoute 为主要导航结构
      StatefulShellRoute(
        navigatorContainerBuilder: buildEchoBranchContainer,
        builder: (context, state, navigationShell) {
          return MainScaffold(
            navigationShell: navigationShell,
            branchNavigatorKeys: _branchNavigatorKeys,
          );
        },
        branches: [
          // Tab 1: 音乐流
          StatefulShellBranch(
            navigatorKey: _homeBranchNavigatorKey,
            routes: [
              GoRoute(
                path: '/home',
                pageBuilder: (context, state) =>
                    _echoRoutePage(state, const DiscoverPage()),
                routes: [
                  GoRoute(
                    path: 'search',
                    pageBuilder: (context, state) => _echoRoutePage(
                      state,
                      SearchPage(
                        explore:
                            state.uri.queryParameters['source'] == 'explore',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          // Tab 2: 我的
          StatefulShellBranch(
            navigatorKey: _libraryBranchNavigatorKey,
            routes: [
              GoRoute(
                path: '/library',
                pageBuilder: (context, state) =>
                    _echoRoutePage(state, const LibraryPage()),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.listen<AuthState>(authStateProvider, (previous, next) {
    if (previous?.isAuthenticated != next.isAuthenticated ||
        previous?.isInitializing != next.isInitializing) {
      router.refresh();
    }
  });
  ref.onDispose(router.dispose);
  return router;
});
