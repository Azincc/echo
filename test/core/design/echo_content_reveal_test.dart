import 'package:echoes/core/design/echo_design.dart';
import 'package:echoes/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'a loaded section fades and grows once, respecting reduced motion',
    (tester) async {
      Future<void> show({required bool loading, bool reducedMotion = false}) =>
          tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reducedMotion),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: EchoContentReveal(
                    loading: loading,
                    skeleton: const EchoSkeleton(width: 100, height: 40),
                    child: const SizedBox(width: 200, height: 120),
                  ),
                ),
              ),
            ),
          );
      final reveal = find.byType(EchoContentReveal);
      final fade = find.descendant(
        of: reveal,
        matching: find.byType(FadeTransition),
      );
      double opacity() => tester.widget<FadeTransition>(fade).opacity.value;
      await show(loading: false);
      expect(opacity(), 1, reason: 'Cached content is immediately visible');
      await show(loading: true);
      await tester.pump(EchoMotion.standard.scene);
      expect(tester.getSize(reveal), const Size(100, 40));
      await show(loading: false);
      expect(opacity(), 0);
      expect(find.byType(EchoSkeleton), findsNothing);
      await tester.pump(const Duration(milliseconds: 60));
      final midway = opacity();
      expect(midway, inExclusiveRange(0, 1));
      await show(loading: false);
      expect(opacity(), midway, reason: 'A rebuild must not restart the fade');
      expect(tester.getSize(reveal).height, inExclusiveRange(40, 120));
      await tester.pumpAndSettle();
      expect(opacity(), 1);
      expect(tester.getSize(reveal), const Size(200, 120));

      await show(loading: true, reducedMotion: true);
      await show(loading: false, reducedMotion: true);
      expect(tester.getSize(reveal), const Size(200, 120));
      expect(fade, findsNothing);
      expect(
        find.descendant(of: reveal, matching: find.byType(ScaleTransition)),
        findsNothing,
      );
    },
  );
}
