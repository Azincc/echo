import 'dart:async';

import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (platform, physics) in [
    ('clamping', const ClampingScrollPhysics()),
    ('bouncing', const BouncingScrollPhysics()),
  ]) {
    testWidgets('browsing from the top keeps refresh hidden ($platform)', (
      tester,
    ) async {
      var refreshCount = 0;
      await _show(
        tester,
        physics: physics,
        onRefresh: () async {
          refreshCount++;
        },
      );

      final gesture = await _startDrag(tester, initialDelta: -20);
      await gesture.moveBy(const Offset(0, -120));
      await tester.pump();
      expect(_refreshLabels(), findsNothing);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      expect(position.pixels, greaterThan(position.minScrollExtent));

      await gesture.moveBy(const Offset(0, -60));
      await tester.pump();
      expect(_refreshLabels(), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(refreshCount, 0);
    });

    testWidgets('pull follows the finger and can be retracted ($platform)', (
      tester,
    ) async {
      var refreshCount = 0;
      await _show(
        tester,
        physics: physics,
        onRefresh: () async {
          refreshCount++;
        },
      );

      final gesture = await _startDrag(tester);
      await gesture.moveBy(const Offset(0, 15));
      await tester.pump();
      final prompt = find.text('下拉刷新');
      final firstY = tester.getCenter(prompt).dy;
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      expect(tester.getCenter(prompt).dy, greaterThan(firstY));

      await gesture.moveBy(const Offset(0, 240));
      await tester.pump();
      expect(find.text('松开刷新'), findsOneWidget);
      expect(refreshCount, 0);

      await gesture.moveBy(const Offset(0, -400));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(refreshCount, 0);
      expect(_refreshLabels(), findsNothing);
    });

    testWidgets('releasing an armed pull refreshes once ($platform)', (
      tester,
    ) async {
      final impacts = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.arguments == 'HapticFeedbackType.mediumImpact') {
            impacts.add(call);
          }
          return null;
        },
      );
      final refresh = Completer<void>();
      var refreshCount = 0;
      await _show(
        tester,
        physics: physics,
        onRefresh: () {
          refreshCount++;
          return refresh.future;
        },
      );
      final gesture = await _startDrag(tester);
      await gesture.moveBy(const Offset(0, 300));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      expect(impacts, hasLength(1));
      expect(find.text('松开刷新'), findsOneWidget);
      expect(refreshCount, 0);

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('正在刷新'), findsOneWidget);
      expect(_refreshLabels(), findsOneWidget);
      expect(refreshCount, 1);

      final icon = tester.renderObject<RenderBox>(
        find.byIcon(AppIcons.refresh),
      );
      Offset iconAxis() =>
          icon.localToGlobal(const Offset(10, 0)) -
          icon.localToGlobal(Offset.zero);
      final direction = iconAxis();
      await tester.pump(const Duration(milliseconds: 100));
      expect((iconAxis() - direction).distance, greaterThan(0.1));

      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pump(const Duration(milliseconds: 250));
      expect(refreshCount, 1);

      refresh.complete();
      await tester.pump();
      expect(find.text('刷新完成'), findsOneWidget);
      expect(_refreshLabels(), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('the result pill keeps its contents and size while exiting', (
    tester,
  ) async {
    final refresh = Completer<void>();
    await _show(tester, onRefresh: () => refresh.future);
    await _releasePull(tester);
    refresh.complete();
    await tester.pump();

    final result = find.text('刷新完成');
    final pill = find
        .ancestor(of: result, matching: find.byType(DecoratedBox))
        .first;
    final size = tester.getSize(pill);
    final settledY = tester.getCenter(result).dy;
    await tester.pump(EchoMotion.standard.scene + EchoMotion.standard.feedback);
    await tester.pump(EchoMotion.standard.feedback ~/ 2);

    expect(find.byIcon(AppIcons.check), findsOneWidget);
    expect(tester.getSize(pill), size);
    expect(tester.getCenter(result).dy, lessThan(settledY));

    await tester.pumpAndSettle();
    expect(_refreshLabels(), findsNothing);
    expect(find.byIcon(AppIcons.check), findsNothing);
  });

  testWidgets('a failed refresh shows the failure until dismissal', (
    tester,
  ) async {
    final refresh = Completer<void>();
    await _show(tester, onRefresh: () => refresh.future);
    await _releasePull(tester);
    refresh.completeError(StateError('network unavailable'));
    await tester.pump();

    expect(find.text('刷新失败'), findsOneWidget);
    expect(_refreshLabels(), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('刷新失败'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(_refreshLabels(), findsNothing);
  });

  testWidgets('a new pull supersedes completion feedback and can be canceled', (
    tester,
  ) async {
    final refresh = Completer<void>();
    var refreshCount = 0;
    await _show(
      tester,
      onRefresh: () {
        refreshCount++;
        return refresh.future;
      },
    );
    await _releasePull(tester);
    refresh.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('刷新完成'), findsOneWidget);

    final gesture = await _startDrag(tester);
    await gesture.moveBy(const Offset(0, 35));
    await tester.pump();
    expect(find.text('下拉刷新'), findsOneWidget);
    expect(_refreshLabels(), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('下拉刷新'), findsOneWidget);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(refreshCount, 1);
    expect(_refreshLabels(), findsNothing);
  });
}

Finder _refreshLabels() {
  const labels = {'下拉刷新', '松开刷新', '正在刷新', '刷新完成', '刷新失败'};
  return find.byWidgetPredicate(
    (widget) => widget is Text && labels.contains(widget.data),
  );
}

Future<void> _show(
  WidgetTester tester, {
  ScrollPhysics physics = const ClampingScrollPhysics(),
  required RefreshCallback onRefresh,
}) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: EchoRefreshView(
        onRefresh: onRefresh,
        child: ListView(
          physics: AlwaysScrollableScrollPhysics(parent: physics),
          children: const [SizedBox(height: 1600)],
        ),
      ),
    ),
  ),
);

Future<TestGesture> _startDrag(
  WidgetTester tester, {
  double initialDelta = 20,
}) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byType(ListView)),
  );
  await gesture.moveBy(Offset(0, initialDelta));
  return gesture;
}

Future<void> _releasePull(WidgetTester tester) async {
  await tester.drag(find.byType(ListView), const Offset(0, 300));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  expect(find.text('正在刷新'), findsOneWidget);
}
