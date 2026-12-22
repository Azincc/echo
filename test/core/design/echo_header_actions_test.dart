import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassButton;

void main() {
  Widget app(Widget child) => MaterialApp(
    theme: AppTheme.light(),
    builder: (_, content) => EchoGlassHost(child: content!),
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
    expect(
      find.descendant(of: capsule, matching: find.byType(GlassButton)),
      findsNothing,
    );
    final left = tester.getRect(find.bySemanticsLabel('固定'));
    final right = tester.getRect(find.bySemanticsLabel('更多'));
    expect(right.left - left.right, greaterThanOrEqualTo(4));
    expect(left.size, const Size.square(48));
    expect(right.size, left.size);
  });
}
