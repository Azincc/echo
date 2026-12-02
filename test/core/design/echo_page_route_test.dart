import 'package:echoes/core/design/components/echo_page_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      await backEvent('updateBackGestureProgress', 0.4);
      expect(route.popGestureInProgress, isTrue);
      expect(route.animation!.value, closeTo(0.6, 0.001));
      await backEvent('cancelBackGesture');
      await tester.pumpAndSettle();
      expect(route.isCurrent, isTrue);
      expect(route.animation!.isCompleted, isTrue);

      await backEvent('startBackGesture', 0);
      await backEvent('updateBackGestureProgress', 0.5);
      await backEvent('commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(find.text('detail'), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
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
