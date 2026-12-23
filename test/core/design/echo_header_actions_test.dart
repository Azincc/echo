import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show
        AdaptiveGlass,
        GlassAdaptiveScope,
        GlassButton,
        GlassQuality,
        LightweightLiquidGlass;

import '../../helpers/standard_glass_host.dart';

void main() {
  Widget app(Widget child) => MaterialApp(
    theme: AppTheme.light(),
    builder: (_, content) => StandardGlassHost(child: content!),
    home: Scaffold(body: child),
  );

  testWidgets(
    'bare icons stay round without allocating glass in a glass host',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        app(
          Row(
            children: [
              EchoIconButton(
                label: '更多',
                icon: AppIcons.more,
                onPressed: () => taps++,
              ),
              EchoIconButton(
                label: '关闭',
                icon: AppIcons.close,
                glass: true,
                backgroundColor: Colors.transparent,
                onPressed: () => taps++,
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final bare = find.byType(EchoIconButton).first;
      final target = find.descendant(
        of: bare,
        matching: find.byType(EchoPressable),
      );
      expect(
        tester.widget<EchoPressable>(target).borderRadius,
        tester.element(bare).echoRadii.pill,
      );
      expect(tester.getSize(bare), const Size.square(48));
      expect(
        find.descendant(of: bare, matching: find.byType(GlassButton)),
        findsNothing,
      );
      expect(find.byType(GlassButton), findsOneWidget);
      expect(find.byType(EchoGlassOrb), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('更多'));
      await tester.tap(find.bySemanticsLabel('关闭'));
      await tester.pumpAndSettle();
      expect(taps, 2);
    },
  );

  testWidgets('a standalone action matches back and a group shares one layer', (
    tester,
  ) async {
    final pin = Builder(
      builder: (_) =>
          EchoIconButton(label: '固定', icon: AppIcons.home, onPressed: () {}),
    );
    Future<void> show(List<Widget> actions) async {
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => EchoTopBar.back(
              context: context,
              title: '歌手',
              actions: actions,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show([pin]);
    expect(find.byType(EchoGlassOrb), findsNWidgets(2));
    expect(find.byType(EchoGlassSurface), findsNothing);
    await show([
      pin,
      EchoIconButton(
        icon: AppIcons.more,
        label: '更多',
        glass: true,
        onPressed: () {},
      ),
    ]);
    final capsule = find.byType(EchoGlassSurface);
    expect(capsule, findsOneWidget);
    expect(find.byType(EchoGlassOrb), findsOneWidget);
    final shell = find.descendant(
      of: capsule,
      matching: find.byType(GlassButton),
    );
    expect(shell, findsOneWidget);
    expect(tester.widget<GlassButton>(shell).useOwnLayer, isFalse);
    expect(tester.widget<GlassButton>(shell).canRequestFocus, isFalse);
    expect(
      find.descendant(of: capsule, matching: find.byType(AnimatedScale)),
      findsNothing,
      reason: 'The capsule already owns the press animation',
    );
    expect(find.byType(BackdropGroup), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNWidgets(2));
    final keys = tester
        .elementList(find.byType(BackdropFilter))
        .map((element) => BackdropGroup.of(element)?.backdropKey)
        .toSet();
    expect(keys.single, isNotNull);
    final left = tester.getRect(find.bySemanticsLabel('固定'));
    final right = tester.getRect(find.bySemanticsLabel('更多'));
    expect(right.left - left.right, closeTo(4, .001));
    for (final label in ['固定', '更多']) {
      expect(
        tester.getSize(find.bySemanticsLabel(label)),
        const Size.square(48),
      );
    }
    await tester.tap(find.bySemanticsLabel('固定'));
    await tester.pumpAndSettle();
  });

  testWidgets('the shared standard lens travels with the stretched icon', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        Center(
          child: EchoGlassCluster(
            child: EchoGlassOrb(
              icon: AppIcons.search,
              label: '搜索',
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final blur = find.byType(BackdropFilter);
    final glyph = find.byType(EchoIcon);
    final origin = tester.getCenter(glyph);
    expect(tester.getSize(blur), const Size.square(48));
    final gesture = await tester.startGesture(origin);
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(18, 7));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect((tester.getCenter(glyph) - origin).distance, greaterThan(.1));
    expect(
      tester.getCenter(blur),
      offsetMoreOrLessEquals(tester.getCenter(glyph)),
    );
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.getCenter(blur), offsetMoreOrLessEquals(origin, epsilon: .1));
  });

  testWidgets('minimum budget uses static glass without live blur or shaders', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: GlassAdaptiveScope(
          minQuality: GlassQuality.minimal,
          maxQuality: GlassQuality.minimal,
          initialQuality: GlassQuality.minimal,
          child: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  EchoTopBar.back(
                    context: context,
                    title: '歌单',
                    actions: [
                      EchoIconButton(
                        icon: AppIcons.more,
                        label: '更多',
                        onPressed: () {},
                      ),
                    ],
                  ),
                  EchoButton.primary(label: '保存', onPressed: () {}),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(LightweightLiquidGlass), findsNothing);
    final adaptive = tester
        .widgetList<AdaptiveGlass>(find.byType(AdaptiveGlass))
        .toList();
    expect(adaptive, isNotEmpty);
    expect(
      adaptive.every(
        (w) => w.quality == GlassQuality.minimal && w.settings.blur == 0,
      ),
      isTrue,
    );
    expect(
      tester
          .widgetList<GlassButton>(find.byType(GlassButton))
          .every((b) => b.stretch == 0),
      isTrue,
    );
    expect(find.bySemanticsLabel('保存'), findsOneWidget);
  });

  testWidgets(
    'EchoGlassHost applies static tier without shaders or live blur',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(
            appearance: const EchoAppearance(
              songRowStyle: EchoSongRowStyle.standard,
              glassQuality: EchoGlassQuality.minimal,
            ),
          ),
          builder: (_, content) => EchoGlassHost(child: content!),
          home: Scaffold(
            body: Column(
              children: [
                EchoGlassOrb(
                  icon: AppIcons.close,
                  label: '关闭',
                  onPressed: () {},
                ),
                EchoButton.primary(label: '确定', onPressed: () {}),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(LightweightLiquidGlass), findsNothing);
      expect(find.byType(GlassButton), findsNWidgets(2));
    },
  );

  testWidgets('canvas actions keep liquid feedback without live blur', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      app(
        Column(
          children: [
            EchoButton.primary(
              label: '保存',
              expand: true,
              onPressed: () => taps++,
            ),
            EchoButton.secondary(label: '加入歌单', onPressed: () => taps++),
            EchoButton.destructive(label: '移除', onPressed: () => taps++),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(GlassButton), findsNWidgets(3));
    expect(find.byType(BackdropFilter), findsNothing);
    for (final name in ['保存', '加入歌单', '移除']) {
      final action = find.bySemanticsLabel(name);
      expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      await tester.tap(action);
    }
    expect(taps, 3);
  });
}
