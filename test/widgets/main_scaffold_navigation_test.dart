import 'dart:async';

import 'package:echoes/app.dart';
import 'package:echoes/core/design/components/echo_page_route.dart';
import 'package:echoes/providers/auth_provider.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:echoes/providers/download_provider.dart';
import 'package:echoes/providers/offline_download_provider.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/providers/home_layout_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/navigation_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:echoes/widgets/main_scaffold.dart';
import 'package:echoes/widgets/echo_app_shell/echo_network_status_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  group('MainScaffold back decision', () {
    testWidgets(
      'Android reclaims back after engine reattachment and pops the detail before going home',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final harness = await _pumpMainScaffold(tester);
        await harness.container
            .read(homeLayoutProvider.notifier)
            .setLibraryMerged(true);
        await tester.pumpAndSettle();
        final messenger = tester.binding.defaultBinaryMessenger;
        final claims = <bool>[];
        var backgrounds = 0;
        const lifecycle = MethodChannel('com.az1n.echoes/app_lifecycle');
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
            claims.add(call.arguments as bool);
          }
          return null;
        });
        messenger.setMockMethodCallHandler(lifecycle, (call) async {
          if (call.method == 'moveTaskToBack') backgrounds++;
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
          messenger.setMockMethodCallHandler(lifecycle, null);
        });

        final context = tester.element(find.text('Home root'));
        Navigator.of(context).push(
          EchoPageRoute<void>(
            context: context,
            builder: (_) => const _BranchPage('Album detail'),
          ),
        );
        await tester.pumpAndSettle();
        expect(claims, isNotEmpty);
        expect(claims.last, isTrue);

        // Reuse the engine across Activity instances with no navigation change.
        claims.clear();
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.detached,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await tester.pumpAndSettle();
        expect(claims, isNotEmpty);
        expect(claims.last, isTrue);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Home root'), findsOneWidget);
        expect(find.text('Album detail'), findsNothing);
        expect(backgrounds, 0);
        expect(claims, isNotEmpty);
        expect(claims.last, isTrue);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(backgrounds, 1);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'back targets the visible branch and preserves the hidden detail',
      (tester) async {
        await _pumpMainScaffold(tester);
        Future<EchoPageRoute<void>> openDetail(String page) async {
          final context = tester.element(find.text('$page root'));
          final route = EchoPageRoute<void>(
            context: context,
            builder: (_) => _BranchPage('$page detail'),
          );
          Navigator.of(context).push(route);
          await tester.pumpAndSettle();
          return route;
        }

        final homeDetail = await openDetail('Home');
        await tester.tap(find.bySemanticsLabel('我的'));
        await tester.pumpAndSettle();
        final libraryDetail = await openDetail('Library');
        expect(homeDetail.popGestureEnabled, isFalse);
        expect(libraryDetail.popGestureEnabled, isTrue);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Library root'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Home detail'), findsOneWidget);
        expect(homeDetail.popGestureEnabled, isTrue);
      },
    );

    testWidgets(
      'switching tabs during an Android predictive back gesture does not lock touch',
      (tester) async {
        await _pumpMainScaffold(tester);
        Future<EchoPageRoute<void>> openDetail(String page) async {
          final context = tester.element(find.text('$page root'));
          final route = EchoPageRoute<void>(
            context: context,
            builder: (_) => _BranchPage('$page detail'),
          );
          Navigator.of(context).push(route);
          await tester.pumpAndSettle();
          return route;
        }

        final homeDetail = await openDetail('Home');
        final branchNavigator = homeDetail.navigator!;

        Future<void> backEvent(String method, [double? progress]) async {
          final message = const StandardMethodCodec().encodeMethodCall(
            MethodCall(
              method,
              progress == null
                  ? null
                  : <String, Object>{
                      'touchOffset': <double>[5, 200],
                      'progress': progress,
                      'swipeEdge': 0,
                    },
            ),
          );
          await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            SystemChannels.backGesture.name,
            message,
            (_) {},
          );
          await tester.pump();
        }

        await backEvent('startBackGesture', 0);
        await backEvent('updateBackGestureProgress', 0.45);
        expect(homeDetail.animation!.value, closeTo(0.55, 0.001));
        expect(branchNavigator.userGestureInProgress, isTrue);

        // User taps the Library tab in the root shell while Home detail is mid-gesture.
        await tester.tap(find.bySemanticsLabel('我的'));
        await tester.pumpAndSettle();
        expect(find.text('Library root'), findsOneWidget);
        expect(branchNavigator.userGestureInProgress, isFalse);

        final libraryDetail = await openDetail('Library');
        await backEvent('startBackGesture', 0);
        await backEvent('updateBackGestureProgress', 0.45);
        await backEvent('commitBackGesture');
        await tester.pumpAndSettle();
        expect(find.text('Library root'), findsOneWidget);
        expect(libraryDetail.isCurrent, isFalse);

        // Return to Home branch and verify detail recovered and back pops to interactive root.
        await tester.tap(find.bySemanticsLabel('音乐流'));
        await tester.pumpAndSettle();
        expect(find.text('Home detail'), findsOneWidget);
        expect(homeDetail.animation!.value, 1.0);
        expect(branchNavigator.userGestureInProgress, isFalse);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Home root'), findsOneWidget);
        expect(branchNavigator.userGestureInProgress, isFalse);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets(
      'opening a root route during a branch predictive back gesture recovers the branch route',
      (tester) async {
        await _pumpMainScaffold(tester);
        final homeContext = tester.element(find.text('Home root'));
        final detailRoute = EchoPageRoute<void>(
          context: homeContext,
          builder: (_) => const _BranchPage('Home detail'),
        );
        Navigator.of(homeContext).push(detailRoute);
        await tester.pumpAndSettle();
        final branchNavigator = detailRoute.navigator!;

        final startMsg = const StandardMethodCodec().encodeMethodCall(
          const MethodCall('startBackGesture', <String, Object>{
            'touchOffset': <double>[5, 200],
            'progress': 0.0,
            'swipeEdge': 0,
          }),
        );
        final updateMsg = const StandardMethodCodec().encodeMethodCall(
          const MethodCall('updateBackGestureProgress', <String, Object>{
            'touchOffset': <double>[5, 200],
            'progress': 0.45,
            'swipeEdge': 0,
          }),
        );
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.backGesture.name,
          startMsg,
          (_) {},
        );
        await tester.pump();
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.backGesture.name,
          updateMsg,
          (_) {},
        );
        await tester.pump();
        expect(branchNavigator.userGestureInProgress, isTrue);

        // Cover the shell on the root navigator while the branch route is mid-gesture.
        final rootNavigator = Navigator.of(
          tester.element(find.byType(MainScaffold)),
        );
        rootNavigator.push(
          EchoPageRoute<void>(
            context: tester.element(find.byType(MainScaffold)),
            builder: (_) => const _BranchPage('Root overlay'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Root overlay'), findsOneWidget);
        expect(branchNavigator.userGestureInProgress, isFalse);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Home detail'), findsOneWidget);
        expect(detailRoute.animation!.value, 1.0);
        expect(branchNavigator.userGestureInProgress, isFalse);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    test('checks the root and branch before switching home or leaving', () {
      expect(
        resolveEchoBackAction(
          rootCanPop: true,
          branchCanPop: true,
          currentBranchIndex: libraryBranchIndex,
        ),
        EchoBackAction.popRootNavigator,
      );
      expect(
        resolveEchoBackAction(
          rootCanPop: false,
          branchCanPop: true,
          currentBranchIndex: libraryBranchIndex,
        ),
        EchoBackAction.popBranchNavigator,
      );
      expect(
        resolveEchoBackAction(
          rootCanPop: false,
          branchCanPop: false,
          currentBranchIndex: libraryBranchIndex,
        ),
        EchoBackAction.switchToDiscover,
      );
      expect(
        resolveEchoBackAction(
          rootCanPop: false,
          branchCanPop: false,
          currentBranchIndex: discoverBranchIndex,
        ),
        EchoBackAction.moveAppToBackground,
      );
    });
  });

  testWidgets(
    'legacy Explore opens search and account routes remain reachable',
    (tester) async {
      final auth = _RouteAuth();
      final container = ProviderContainer(
        overrides: [authStateProvider.overrideWith((_) => auth)],
      );
      addTearDown(container.dispose);
      final router = container.read(routerProvider);
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final context = tester.element(find.byType(SizedBox).last);
      Future<String> resolve(String location) async {
        router.go(location);
        final match = await router.routeInformationParser
            .parseRouteInformationWithDependencies(
              router.routeInformationProvider.value,
              context,
            );
        expect(match.isError, isFalse);
        return match.uri.toString();
      }

      expect(await resolve('/explore'), '/home/search?source=explore');
      expect(await resolve('/library/edit/demo'), '/library/edit/demo');
      expect(await resolve('/login?add=true'), '/login?add=true');
      await auth.logout();
      expect(await resolve('/home'), '/login');
    },
  );

  group('MainScaffold destination mapping', () {
    testWidgets(
      'the library activity dot follows device and server downloads',
      (tester) async {
        final downloads = StreamController<int>.broadcast();
        final jobs = StreamController<List<EmbedJobStatus>>.broadcast();
        addTearDown(downloads.close);
        addTearDown(jobs.close);
        final harness = await _pumpMainScaffold(
          tester,
          downloads: downloads.stream,
          jobs: jobs.stream,
        );
        final dot = find.byKey(const ValueKey('echo-navigation-activity-1'));
        final accessible = find.bySemanticsLabel('我的，有下载任务进行中');
        expect(dot, findsNothing);
        downloads.add(2);
        await tester.pumpAndSettle();
        expect(tester.getSize(dot), const Size.square(6));
        expect(accessible, findsOneWidget);
        final date = DateTime(2026);
        jobs.add([
          EmbedJobStatus(
            jobId: '1',
            status: 'queued',
            createdAt: date,
            updatedAt: date,
          ),
        ]);
        downloads.add(0);
        await tester.pumpAndSettle();
        for (final width in [680.0, 960.0]) {
          tester.view.physicalSize = Size(width, 800);
          await tester.pumpAndSettle();
          expect(tester.getSize(dot), const Size.square(6));
          expect(accessible, findsOneWidget);
        }
        await harness.container
            .read(homeLayoutProvider.notifier)
            .setLibraryMerged(true);
        await tester.pumpAndSettle();
        expect(dot, findsNothing);
        await harness.container
            .read(homeLayoutProvider.notifier)
            .setLibraryMerged(false);
        await tester.pumpAndSettle();
        expect(dot, findsOneWidget);
        jobs.add([]);
        await tester.pumpAndSettle();
        expect(dot, findsNothing);
        expect(accessible, findsNothing);
        expect(find.bySemanticsLabel('我的'), findsOneWidget);
      },
    );

    testWidgets('preserves branch stacks and resets a reselected branch', (
      tester,
    ) async {
      final harness = await _pumpMainScaffold(tester);

      harness.router.go('/home/detail');
      await tester.pumpAndSettle();
      expect(find.text('Home detail'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('我的'));
      await tester.pump();
      final entryFade = tester.widget<FadeTransition>(
        find
            .descendant(
              of: find
                  .ancestor(
                    of: find.text('Library root'),
                    matching: find.byType(AnimatedOpacity),
                  )
                  .first,
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(entryFade.opacity.value, lessThan(1));
      await tester.pump(const Duration(milliseconds: 80));
      expect(entryFade.opacity.value, inExclusiveRange(0.72, 1));
      await tester.pump(const Duration(milliseconds: 80));
      expect(entryFade.opacity.value, 1);
      await tester.pumpAndSettle();
      expect(find.text('Library root'), findsOneWidget);
      expect(
        harness.container.read(currentVisibleBranchIndexProvider),
        libraryBranchIndex,
      );

      await tester.tap(find.bySemanticsLabel('音乐流'));
      await tester.pumpAndSettle();
      expect(find.text('Home detail'), findsOneWidget);
      expect(
        harness.container.read(currentVisibleBranchIndexProvider),
        discoverBranchIndex,
      );

      await tester.tap(find.bySemanticsLabel('音乐流'));
      await tester.pumpAndSettle();
      expect(find.text('Home root'), findsOneWidget);
      expect(find.text('Home detail'), findsNothing);
    });

    testWidgets(
      'merging My Library returns home and keeps the player and network status',
      (tester) async {
        final harness = await _pumpMainScaffold(tester);
        expect(find.bySemanticsLabel('探索'), findsNothing);
        await tester.tap(find.bySemanticsLabel('我的'));
        await tester.pumpAndSettle();
        expect(find.text('Library root'), findsOneWidget);
        final settings = harness.container.read(homeLayoutProvider.notifier);
        await settings.setLibraryMerged(true);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('echo-compact-navigation')),
          findsNothing,
        );
        expect(find.text('Home root'), findsOneWidget);
        expect(find.text('Player controls'), findsOneWidget);
        expect(find.textContaining('离线'), findsWidgets);
        expect(
          harness.container.read(currentVisibleBranchIndexProvider),
          discoverBranchIndex,
        );

        await settings.setLibraryMerged(false);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('我的'));
        await tester.pumpAndSettle();
        expect(find.text('Library root'), findsOneWidget);
      },
    );
  });
}

Future<_MainScaffoldHarness> _pumpMainScaffold(
  WidgetTester tester, {
  Stream<int> downloads = const Stream.empty(),
  Stream<List<EmbedJobStatus>> jobs = const Stream.empty(),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer(
    overrides: [
      librariesProvider.overrideWith((_) => Stream.value([])),
      activeDownloadCountProvider.overrideWith((_) => downloads),
      offlineDownloadJobsProvider.overrideWith((_) => jobs),
    ],
  );
  addTearDown(container.dispose);
  final branchNavigatorKeys = <GlobalKey<NavigatorState>>[
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  final router = GoRouter(
    initialLocation: '/home',
    routes: <RouteBase>[
      StatefulShellRoute(
        navigatorContainerBuilder: buildEchoBranchContainer,
        builder: (context, state, navigationShell) {
          return MainScaffold(
            navigationShell: navigationShell,
            branchNavigatorKeys: branchNavigatorKeys,
            showMiniPlayerOverride: true,
            networkStatusOverride: EchoNetworkStatus.offline,
            miniPlayerOverride: const SizedBox(
              height: 72,
              child: Text('Player controls'),
            ),
          );
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            navigatorKey: branchNavigatorKeys[discoverBranchIndex],
            routes: <RouteBase>[
              GoRoute(
                path: '/home',
                builder: (context, state) => const _BranchPage('Home root'),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'detail',
                    builder: (context, state) =>
                        const _BranchPage('Home detail'),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: branchNavigatorKeys[libraryBranchIndex],
            routes: <RouteBase>[
              GoRoute(
                path: '/library',
                builder: (context, state) => const _BranchPage('Library root'),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();

  return _MainScaffoldHarness(router: router, container: container);
}

class _MainScaffoldHarness {
  const _MainScaffoldHarness({required this.router, required this.container});

  final GoRouter router;
  final ProviderContainer container;
}

class _BranchPage extends StatelessWidget {
  const _BranchPage(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: Center(child: Text(label)));
  }
}

class _RouteAuth extends StateNotifier<AuthState> implements AuthNotifier {
  _RouteAuth() : super(AuthState(isAuthenticated: true, isInitializing: false));
  @override
  Future<void> logout() async {
    state = AuthState(isInitializing: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
