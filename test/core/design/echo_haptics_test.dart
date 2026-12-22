import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:echoes/features/settings/widgets/echo_settings_components.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassSegmentedControl;

import '../../helpers/standard_glass_host.dart';

void main() {
  final pulses = <String>[];

  setUp(() {
    pulses.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            pulses.add(call.arguments as String);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets('off is silent and soft skips selection ticks', (tester) async {
    Future<void> send(EchoHapticLevel level) async {
      await tester.pumpWidget(
        MaterialApp(
          themeAnimationDuration: Duration.zero,
          theme: AppTheme.light(
            appearance: EchoAppearance.standard.copyWith(hapticLevel: level),
          ),
          home: const SizedBox(key: Key('target')),
        ),
      );
      final context = tester.element(find.byKey(const Key('target')));
      EchoHaptics.play(context, EchoHaptic.selection);
      EchoHaptics.play(context, EchoHaptic.detent);
    }

    await send(EchoHapticLevel.off);
    expect(pulses, isEmpty);
    await send(EchoHapticLevel.soft);
    expect(pulses, ['HapticFeedbackType.selectionClick']);
    EchoHaptics.preview(EchoHapticLevel.standard);
    EchoHaptics.preview(EchoHapticLevel.strong);
    expect(pulses.skip(1), [
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.mediumImpact',
    ]);
  });

  testWidgets('glass selection survives a rebuild while its parent saves', (
    tester,
  ) async {
    final requests = <int>[];
    Future<void> show(int selected) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => StandardGlassHost(child: child!),
        home: Scaffold(
          body: EchoSegments(
            labels: ['专辑', '单曲'],
            selected: selected,
            onSelected: requests.add,
          ),
        ),
      ),
    );
    void select(int i) => tester
        .widget<GlassSegmentedControl>(find.byType(GlassSegmentedControl))
        .onSegmentSelected(i);
    await show(0);
    select(1);
    await show(0);
    select(1);
    await show(1);
    select(1);
    select(0);
    expect(requests, [1, 0]);
  });

  testWidgets('fallback tabs pulse once only on a user change', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: DefaultTabController(
            length: 2,
            child: EchoSegmentedControl(labels: ['歌曲', '专辑']),
          ),
        ),
      ),
    );
    await tester.tap(find.text('专辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('专辑'));
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsNothing);
    final segments = find.byType(EchoSegments);
    expect(tester.widget<EchoSegments>(segments).selected, 1);
    DefaultTabController.of(tester.element(segments)).index = 0;
    await tester.pumpAndSettle();
    expect(tester.widget<EchoSegments>(segments).selected, 0);
    expect(pulses, ['HapticFeedbackType.selectionClick']);
  });

  testWidgets('one glass switch gesture sends exactly one pulse', (
    tester,
  ) async {
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => StandardGlassHost(child: child!),
        home: Scaffold(
          body: EchoToggleSettingRow(
            icon: AppIcons.settings,
            title: '测试选项',
            value: false,
            onChanged: (_) => changes++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(EchoToggleIndicator));
    await tester.pumpAndSettle();
    expect(changes, 1);
    expect(pulses, ['HapticFeedbackType.selectionClick']);
  });
}
