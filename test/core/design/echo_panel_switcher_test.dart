import 'package:animations/animations.dart';
import 'package:echoes/core/design/components/echo_panel_switcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('rapid step changes preserve one form per step', (tester) async {
    final firstKey = GlobalKey<FormState>();
    final secondKey = GlobalKey<FormState>();
    Future<void> show(bool second) => tester.pumpWidget(
      MaterialApp(
        home: EchoPanelSwitcher(
          showSecond: second,
          sharedAxis: SharedAxisTransitionType.horizontal,
          first: Form(key: firstKey, child: const Text('服务器')),
          second: Form(key: secondKey, child: const Text('认证')),
        ),
      ),
    );

    await show(false);
    final initial = firstKey.currentState;
    expect(initial, isNotNull);
    expect(secondKey.currentState, isNull);
    await show(true);
    await tester.pump(const Duration(milliseconds: 80));
    expect(firstKey.currentState, same(initial));
    expect(secondKey.currentState, isNotNull);
    await show(false);
    await tester.pumpAndSettle();
    expect(firstKey.currentState, same(initial));
    expect(secondKey.currentState, isNull);
  });
}
