import 'package:echoes/features/player/widgets/player_hero_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps the established Hero tag contract', () {
    expect(playerBackgroundHeroTag, 'player-background');
    expect(playerCoverHeroTag, 'player-cover');
    expect(playerTitleHeroTag, 'player-title');
    expect(playerSubtitleHeroTag, 'player-subtitle');
  });

  test('cover stays inside the backdrop and clears a full-width title', () {
    // Full-size and height-constrained portrait layouts. Check the actual
    // flight, not the type of the tween that happens to implement it.
    for (final (height, artwork) in [
      (890.0, const Rect.fromLTWH(24, 105, 363, 363)),
      (640.0, const Rect.fromLTWH(80, 96, 200, 200)),
    ]) {
      final width = artwork.center.dx * 2;
      final mini = Rect.fromLTWH(12, height - 184, width - 24, 72);
      final thumb = Rect.fromLTWH(24, mini.top + 12, 48, 48);
      final backdrop = playerBackgroundRectTween(
        mini,
        Rect.fromLTWH(0, 0, width, height),
      );
      final title = playerLinearRectTween(
        Rect.fromLTWH(84, thumb.top + 4, width - 200, 22),
        Rect.fromLTWH(24, artwork.bottom + 12, width - 48, 29),
      );
      final open = playerCoverRectTween(thumb, artwork);
      final close = playerCoverRectTween(artwork, thumb);
      var lastWidth = thumb.width;
      for (var i = 0; i <= 100; i++) {
        final t = i / 100;
        final frame = open.transform(t)!;
        final surface = backdrop.transform(t)!;
        expect(surface.contains(frame.topLeft), isTrue, reason: 't=$t');
        expect(surface.contains(frame.bottomRight), isTrue, reason: 't=$t');
        expect(frame.overlaps(title.transform(t)!), isFalse, reason: 't=$t');
        expect(frame.width, greaterThanOrEqualTo(lastWidth));
        expect(frame, rectMoreOrLessEquals(close.transform(1 - t)!));
        lastWidth = frame.width;
      }
    }
  });
}
