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
    'Android keeps the detail cover in its page during a held predictive back gesture',
    (tester) async {
      const tag = 'album-cover-test';
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            navigatorKey: navigator,
            home: const Scaffold(
              body: Align(
                alignment: Alignment.bottomLeft,
                child: EchoArtwork(
                  coverArtId: null,
                  semanticLabel: '列表封面',
                  heroTag: tag,
                  size: 56,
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
      final thumbnailRect = tester.getRect(listCover);
      final route = EchoPageRoute<void>(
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
      navigator.currentState!.push(route);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 105));
      final flyingThumbnail = find.byElementPredicate((element) {
        final w = element.widget;
        return w is CoverArtImage &&
            w.semanticLabel == '列表封面' &&
            element.findAncestorWidgetOfExactType<EchoArtwork>() == null;
      });
      expect(flyingThumbnail, findsOneWidget);
      final flyingRect = tester.getRect(flyingThumbnail);
      expect(flyingRect.width, inExclusiveRange(thumbnailRect.width, 240));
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
        expect(flyingThumbnail, findsNothing);
      }

      expectDetailCoverOnPage();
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
      await tester.pumpAndSettle();
      expect(route.isCurrent, isTrue);
      expectDetailCoverOnPage();

      await _backEvent(tester, 'startBackGesture', 0);
      await _backEvent(tester, 'updateBackGestureProgress', 0.65);
      expectDetailCoverOnPage();
      await _backEvent(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.byType(MediaDetailArtwork), findsNothing);
      expect(tester.getRect(listCover), thumbnailRect);
      expect(flyingThumbnail, findsNothing);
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
