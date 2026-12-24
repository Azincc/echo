import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  group('EchoGlass fade and motion helpers', () {
    test('material forwards and clamps visibility', () {
      expect(EchoGlass.material(Colors.white).visibility, 1.0);
      expect(EchoGlass.material(Colors.white, visibility: .42).visibility, .42);
      expect(EchoGlass.material(Colors.white, visibility: -1).visibility, 0.0);
      expect(EchoGlass.material(Colors.white, visibility: 3).visibility, 1.0);
    });

    testWidgets(
      'EchoGlassFade uses Opacity outside premium without double-fading content',
      (tester) async {
        double? inheritedOpacity = -1;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(
              appearance: EchoAppearance.standard.copyWith(
                glassQuality: EchoGlassQuality.standard,
              ),
            ),
            home: EchoGlassHost(
              child: EchoGlassFade(
                opacity: .45,
                child: Builder(
                  builder: (context) {
                    inheritedOpacity = EchoGlassOpacity.maybeOf(context);
                    return const EchoGlassContentOpacity(
                      child: SizedBox.square(dimension: 24),
                    );
                  },
                ),
              ),
            ),
          ),
        );

        expect(inheritedOpacity, isNull);
        final opacities = tester.widgetList<Opacity>(find.byType(Opacity));
        expect(opacities.length, 1);
        expect(opacities.single.opacity, .45);
      },
    );

    testWidgets(
      'EchoGlassOpacity drives EchoGlassContentOpacity and glass settings',
      (tester) async {
        late double clusterVisibility;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: EchoGlassOpacity(
              opacity: .6,
              child: Row(
                children: [
                  Builder(
                    builder: (context) {
                      clusterVisibility = EchoGlass.material(
                        context.echoColors.surface,
                        quality: GlassQuality.premium,
                        visibility: EchoGlassOpacity.of(context),
                      ).visibility;
                      return const SizedBox.square(dimension: 24);
                    },
                  ),
                  const EchoGlassContentOpacity(
                    child: SizedBox(key: ValueKey('text-sibling'), width: 20),
                  ),
                ],
              ),
            ),
          ),
        );

        expect(clusterVisibility, .6);
        final opacity = tester.widget<Opacity>(
          find.ancestor(
            of: find.byKey(const ValueKey('text-sibling')),
            matching: find.byType(Opacity),
          ),
        );
        expect(opacity.opacity, .6);
      },
    );

    testWidgets(
      'EchoGlassMotion updates EchoGlassMotionSync without remounting child',
      (tester) async {
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: EchoGlassMotion(
              token: 0.5,
              child: EchoGlassMotionSync(child: SizedBox(key: key)),
            ),
          ),
        );
        final element = key.currentContext;
        expect(EchoGlassMotion.of(element!), 0.5);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: EchoGlassMotion(
              token: 0.8,
              child: EchoGlassMotionSync(child: SizedBox(key: key)),
            ),
          ),
        );
        expect(key.currentContext, same(element));
        expect(EchoGlassMotion.of(element), 0.8);
      },
    );
  });
}
