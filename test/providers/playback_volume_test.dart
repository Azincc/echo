import 'package:echoes/providers/player/playback_volume.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('track fades, gain edits and sleep share the same output level', (
    tester,
  ) async {
    final levels = <double>[];
    final volume = PlaybackVolume(levels.add);
    addTearDown(volume.dispose);

    volume.setTarget(0.4, smooth: false);
    volume.fadeIn(const Duration(milliseconds: 200));
    expect(levels.last, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(levels.last, closeTo(0.2, 0.001));
    await tester.pump(const Duration(milliseconds: 100));
    expect(levels.last, 0.4);

    volume.setTarget(0.8, smooth: true);
    await tester.pump(const Duration(milliseconds: 80));
    expect(levels.last, inExclusiveRange(0.4, 0.8));
    volume.setSleepLevel(0.5);
    await tester.pump(const Duration(milliseconds: 100));
    expect(levels.last, 0.4);

    final fading = volume.fadeOut(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 100));
    volume.restore();
    await fading;
    expect(levels.last, 0.4);
    volume.setSleepLevel(0);
    expect(levels.last, 0);
    volume.setSleepLevel(1);
    expect(levels.last, 0.8);
    expect(levels, everyElement(lessThanOrEqualTo(0.8)));
  });
}
