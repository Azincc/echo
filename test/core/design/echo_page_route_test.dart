import 'package:echoes/core/design/components/echo_page_route.dart';
import 'package:echoes/features/library/widgets/media_detail_components.dart';
import 'package:echoes/widgets/cover_art_image.dart';
import 'package:echoes/widgets/echo_artwork.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a retained declarative route renders its updated page', (
    tester,
  ) async {
    final label = ValueNotifier('search');
    addTearDown(label.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<String>(
          valueListenable: label,
          builder: (context, value, _) => Navigator(
            pages: [
              EchoTransitionPage<void>(
                key: const ValueKey('search'),
                child: Text(value),
              ),
            ],
            onDidRemovePage: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('search'), findsOneWidget);
    label.value = 'explore';
    await tester.pumpAndSettle();
    expect(find.text('explore'), findsOneWidget);
  });

  testWidgets(
    'Android keeps the covered shell mounted through other routes and drags',
    (tester) async {
      final key = GlobalKey<NavigatorState>();
      var builds = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Navigator(
            key: key,
            pages: [
              EchoTransitionPage<void>(
                child: Builder(
                  builder: (context) {
                    builds++;
                    return ColoredBox(color: Theme.of(context).canvasColor);
                  },
                ),
              ),
            ],
            onDidRemovePage: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initial = builds;
      final nav = key.currentState!;
      nav.push(
        EchoPageRoute<void>(
          context: nav.context,
          builder: (_) => const Text('detail'),
        ),
      );
      await tester.pumpAndSettle();
      nav.pop();
      await tester.pumpAndSettle();
      expect(builds, initial);

      // Match the player's dismissal, which holds the Navigator gesture
      // until the outgoing route's spring has settled.
      nav.push(
        RawDialogRoute<void>(pageBuilder: (_, _, _) => const Text('player')),
      );
      await tester.pumpAndSettle();
      nav.didStartUserGesture();
      nav.pop();
      await tester.pumpAndSettle();
      nav.didStopUserGesture();
      await tester.pumpAndSettle();
      expect(builds, initial);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'an edge swipe reveals the previous page and can be canceled or committed',
    (tester) async {
      final route = await _pushDetail(tester);
      final drag = await tester.startGesture(const Offset(2, 200));
      await drag.moveBy(const Offset(48, 0));
      await drag.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(route.popGestureInProgress, isTrue);
      expect(tester.getTopLeft(find.text('detail')).dx, greaterThan(0));
      expect(tester.getTopLeft(find.text('home')).dx, inExclusiveRange(-20, 0));

      await tester.pump(const Duration(milliseconds: 200));
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text('detail'), findsOneWidget);
      await tester.flingFrom(const Offset(2, 200), const Offset(620, 0), 1500);
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(find.text('detail'), findsNothing);
    },
    variant: TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'Android system back drives, cancels and commits the route',
    (tester) async {
      final route = await _pushDetail(tester);

      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.4);
      expect(route.popGestureInProgress, isTrue);
      expect(route.animation!.value, closeTo(0.6, 0.001));
      await _backEvent(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(route.isCurrent, isTrue);
      expect(route.animation!.isCompleted, isTrue);

      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.5);
      await _backEvent(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(find.text('detail'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Android keeps artwork on the held page and flies it only after back is committed',
    (tester) async {
      const tag = 'album-cover-test';
      final navigator = GlobalKey<NavigatorState>();
      EchoPageRoute<void> detailRoute() => EchoPageRoute<void>(
        context: navigator.currentContext!,
        builder: (_) => const Scaffold(
          body: Center(
            child: SizedBox.square(
              key: ValueKey('detail-cover-slot'),
              dimension: 240,
              child: MediaDetailArtwork(
                coverArtId: null,
                semanticLabel: '详情封面',
                heroTag: tag,
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Padding(
              padding: const EdgeInsets.fromLTRB(56, 40, 16, 20),
              child: HeroControllerScope(
                controller: MaterialApp.createMaterialHeroController(),
                child: Navigator(
                  key: navigator,
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: Align(
                        alignment: Alignment.bottomLeft,
                        child: GestureDetector(
                          onTap: () =>
                              navigator.currentState!.push(detailRoute()),
                          child: const EchoArtwork(
                            coverArtId: null,
                            semanticLabel: '列表封面',
                            heroTag: tag,
                            size: 56,
                            borderRadius: BorderRadius.all(Radius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final listCover = find.descendant(
        of: find.byType(EchoArtwork),
        matching: find.byType(CoverArtImage),
      );
      double radius(Finder cover) => tester
          .element(cover)
          .findAncestorWidgetOfExactType<ClipRRect>()!
          .borderRadius
          .resolve(TextDirection.ltr)
          .topLeft
          .x;
      expect(radius(listCover), 4);
      final thumbnailRect = tester.getRect(listCover);
      final route = detailRoute();
      navigator.currentState!.push(route);
      await tester.pump();
      final midpoint = route.transitionDuration ~/ 2;
      await tester.pump(midpoint);
      final flyingCover = find.byElementPredicate((element) {
        return element.widget is CoverArtImage &&
            element.findAncestorWidgetOfExactType<EchoArtwork>() == null &&
            element.findAncestorWidgetOfExactType<MediaDetailArtwork>() == null;
      });
      expect(flyingCover, findsOneWidget);
      final flyingRect = tester.getRect(flyingCover);
      expect(flyingRect.width, inExclusiveRange(thumbnailRect.width, 240));
      expect(radius(flyingCover), inExclusiveRange(4, 16));
      await tester.pump(midpoint - const Duration(milliseconds: 16));
      expect(radius(flyingCover), closeTo(16, .1));
      await tester.pumpAndSettle();

      final detailCover = find.descendant(
        of: find.byType(MediaDetailArtwork),
        matching: find.byType(CoverArtImage),
      );
      final slot = find.byKey(const ValueKey('detail-cover-slot'));
      void expectDetailCoverOnPage() {
        expect(
          detailCover,
          findsOneWidget,
          reason: 'The detail cover must still paint inside the detail page.',
        );
        expect(tester.getRect(detailCover), tester.getRect(slot));
        expect(radius(detailCover), 16);
        expect(flyingCover, findsNothing);
      }

      expectDetailCoverOnPage();
      final restingRect = tester.getRect(detailCover);
      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.4);
      await tester.pump(const Duration(milliseconds: 350));
      expect(route.popGestureInProgress, isTrue);
      expect(route.animation!.value, closeTo(0.6, 0.001));
      expectDetailCoverOnPage();
      expect(listCover, findsOneWidget);
      expect(
        tester.getRect(listCover),
        tester.getRect(find.byType(EchoArtwork)),
      );

      await _backEvent(tester, 'cancelBackGesture');
      expectDetailCoverOnPage();
      await tester.pump(const Duration(milliseconds: 45));
      expectDetailCoverOnPage();
      await tester.pumpAndSettle();
      expect(route.isCurrent, isTrue);
      expectDetailCoverOnPage();

      Future<void> expectConfirmedFlight(double progress) async {
        await _backEvent(tester, 'startBackGesture', 0);
        await _backEvent(tester, 'updateBackGestureProgress', progress);
        expectDetailCoverOnPage();
        final heldRect = tester.getRect(detailCover);
        expect(heldRect.width, lessThan(restingRect.width - 1));
        expect((heldRect.center - restingRect.center).distance, greaterThan(1));
        await _backEvent(tester, 'commitBackGesture');
        await tester
            .pump(); // Lay out the first overlay frame without advancing time.
        expect(
          flyingCover,
          findsOneWidget,
          reason: 'Committing starts the return flight.',
        );
        final startRect = tester.getRect(flyingCover);
        expect(radius(flyingCover), 16);
        expect((startRect.topLeft - heldRect.topLeft).distance, lessThan(1));
        expect(
          (startRect.bottomRight - heldRect.bottomRight).distance,
          lessThan(1),
        );
        await tester.pump(const Duration(milliseconds: 75));
        final midway = tester.getRect(flyingCover);
        expect(radius(flyingCover), inExclusiveRange(4, 16));
        expect(
          midway.width,
          inExclusiveRange(thumbnailRect.width, heldRect.width),
        );
        expect(
          (midway.center - thumbnailRect.center).distance,
          lessThan((heldRect.center - thumbnailRect.center).distance),
        );
        await tester.pumpAndSettle();
        expect(find.byType(MediaDetailArtwork), findsNothing);
        expect(tester.getRect(listCover), thumbnailRect);
        expect(radius(listCover), 4);
        expect(flyingCover, findsNothing);
        expect(navigator.currentState!.userGestureInProgress, isFalse);
      }

      await expectConfirmedFlight(0.65);
      // Navigate again through the list, then release at the very end of the gesture.
      await tester.tap(listCover);
      await tester.pumpAndSettle();
      expectDetailCoverOnPage();
      await expectConfirmedFlight(1);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'interrupted predictive back gesture does not freeze route halfway or lock touch',
    (tester) async {
      var homeTaps = 0;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => homeTaps++,
                child: const Text('home tap'),
              ),
            ),
          ),
        ),
      );
      final route = EchoPageRoute<void>(
        context: navigator.currentContext!,
        builder: (_) => const Scaffold(body: Center(child: Text('detail'))),
      );
      navigator.currentState!.push(route);
      await tester.pumpAndSettle();

      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.45);
      expect(route.animation!.value, closeTo(0.55, 0.001));
      expect(navigator.currentState!.userGestureInProgress, isTrue);

      // A new back gesture starts before cancel/commit finished the active one.
      await _backEvent(tester, 'startBackGesture', 0);
      await tester.pumpAndSettle();
      expect(route.animation!.value, 1.0);
      expect(navigator.currentState!.userGestureInProgress, isFalse);

      await _backEvent(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('detail'), findsNothing);
      expect(navigator.currentState!.userGestureInProgress, isFalse);

      await tester.tap(find.text('home tap'));
      await tester.pump();
      expect(homeTaps, 1);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'popping or removing EchoPageRoute mid-gesture releases navigator userGestureInProgress',
    (tester) async {
      var homeTaps = 0;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => homeTaps++,
                child: const Text('home tap'),
              ),
            ),
          ),
        ),
      );

      final firstRoute = EchoPageRoute<void>(
        context: navigator.currentContext!,
        builder: (_) => const Scaffold(body: Center(child: Text('detail-1'))),
      );
      navigator.currentState!.push(firstRoute);
      await tester.pumpAndSettle();

      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.45);
      expect(navigator.currentState!.userGestureInProgress, isTrue);

      await navigator.currentState!.maybePop();
      await tester.pumpAndSettle();
      expect(find.text('detail-1'), findsNothing);
      expect(navigator.currentState!.userGestureInProgress, isFalse);

      await tester.tap(find.text('home tap'));
      await tester.pump();
      expect(homeTaps, 1);

      final secondRoute = EchoPageRoute<void>(
        context: navigator.currentContext!,
        builder: (_) => const Scaffold(body: Center(child: Text('detail-2'))),
      );
      navigator.currentState!.push(secondRoute);
      await tester.pumpAndSettle();

      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.45);
      await _backEvent(tester, 'cancelBackGesture');
      await tester.pump(const Duration(milliseconds: 50));
      expect(navigator.currentState!.userGestureInProgress, isTrue);

      navigator.currentState!.removeRoute(secondRoute);
      await tester.pumpAndSettle();
      expect(find.text('detail-2'), findsNothing);
      expect(navigator.currentState!.userGestureInProgress, isFalse);

      await tester.tap(find.text('home tap'));
      await tester.pump();
      expect(homeTaps, 2);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'pushing another route during predictive back recovers the covered route',
    (tester) async {
      var detail1Taps = 0;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: Text('home')),
        ),
      );
      final detail1 = EchoPageRoute<void>(
        context: navigator.currentContext!,
        builder: (_) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => detail1Taps++,
              child: const Text('detail-1 tap'),
            ),
          ),
        ),
      );
      navigator.currentState!.push(detail1);
      await tester.pumpAndSettle();

      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.45);
      expect(detail1.animation!.value, closeTo(0.55, 0.001));

      final detail2 = EchoPageRoute<void>(
        context: navigator.currentContext!,
        builder: (_) => const Scaffold(body: Text('detail-2')),
      );
      navigator.currentState!.push(detail2);
      await tester.pumpAndSettle();

      await _backEvent(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();

      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(detail1.animation!.value, 1.0);
      expect(navigator.currentState!.userGestureInProgress, isFalse);

      await tester.tap(find.text('detail-1 tap'));
      await tester.pump();
      expect(detail1Taps, 1);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'non-artwork commit keeps popGestureInProgress through commit and double start at 0 still works',
    (tester) async {
      final route = await _pushDetail(tester);
      final navigator = route.navigator!;

      await _backEvent(tester, 'startBackGesture', 0);
      expect(navigator.userGestureInProgress, isTrue);

      // A second startBackGesture at progress 0 must re-arm rather than cancel itself.
      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.45);
      expect(route.animation!.value, closeTo(0.55, 0.001));
      expect(route.popGestureInProgress, isTrue);

      await _backEvent(tester, 'commitBackGesture');
      expect(route.popGestureInProgress, isTrue);
      expect(navigator.userGestureInProgress, isTrue);

      await tester.pumpAndSettle();
      expect(find.text('detail'), findsNothing);
      expect(navigator.userGestureInProgress, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'app lifecycle pause mid-gesture recovers route and unlocks touch',
    (tester) async {
      var detailTaps = 0;
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: Text('home')),
        ),
      );
      final route = EchoPageRoute<void>(
        context: navigator.currentContext!,
        builder: (_) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => detailTaps++,
              child: const Text('detail tap'),
            ),
          ),
        ),
      );
      navigator.currentState!.push(route);
      await tester.pumpAndSettle();

      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.5);
      expect(navigator.currentState!.userGestureInProgress, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      // Android may finish the abandoned gesture after the app has resumed.
      await _backEvent(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(route.isCurrent, isTrue);
      expect(route.animation!.value, 1.0);
      expect(navigator.currentState!.userGestureInProgress, isFalse);

      await tester.tap(find.text('detail tap'));
      await tester.pump();
      expect(detailTaps, 1);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}

Future<void> _backEvent(
  WidgetTester tester,
  String method, [
  double? progress,
]) async {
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

Future<EchoPageRoute<void>> _pushDetail(WidgetTester tester) async {
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      home: const Scaffold(body: Text('home')),
    ),
  );
  final route = EchoPageRoute<void>(
    context: navigator.currentContext!,
    builder: (_) => const Scaffold(body: Text('detail')),
  );
  navigator.currentState!.push(route);
  await tester.pumpAndSettle();
  return route;
}
