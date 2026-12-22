import 'package:flutter/material.dart';

import '../../theme/app_icons.dart';

/// Centers the visible glyph without translating its button or hit target.
/// Keep the correction inside the icon so a cross-fading pause symbol or a
/// replacement loading indicator never inherits the play triangle's offset.
class EchoIcon extends Icon {
  const EchoIcon(super.icon, {super.key, required double size, super.color})
    : super(size: size);

  @override
  Widget build(BuildContext context) {
    final glyph = super.build(context);
    // Fractions of the Remix em. The triangle's ink center is 9.2% left
    // of the advance center. Paired outlines and fills share a baseline.
    final offset = switch (icon) {
      AppIcons.play => const Offset(.09, 0),
      AppIcons.previous => const Offset(-.016, 0),
      AppIcons.next => const Offset(.016, 0),
      AppIcons.heart ||
      AppIcons.heartOutline ||
      AppIcons.lyrics ||
      AppIcons.lyricsFilled => const Offset(0, .04),
      _ => Offset.zero,
    };
    if (offset == Offset.zero) return glyph;
    return Transform.translate(
      offset: offset * size!,
      transformHitTests: false,
      child: glyph,
    );
  }
}
