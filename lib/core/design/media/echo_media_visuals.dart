import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:palette_generator/palette_generator.dart';

import '../tokens/echo_colors.dart';

/// Semantic, artwork-derived colours for media-led surfaces.
///
/// The model deliberately describes usage instead of exposing palette swatch
/// names. Consumers can therefore render a coherent player stage, compact
/// playback surface, or adjacent panel without deciding whether a particular
/// cover should use its dominant, vibrant, or muted colour.
@immutable
class EchoMediaVisuals {
  const EchoMediaVisuals._({
    required this.stageBase,
    required this.stageGlow,
    required this.stageReflection,
    required this.stageBottom,
    required this.foreground,
    required this.mutedForeground,
    required this.controlAccent,
    required this.miniSurface,
    required this.panelSurface,
  });

  /// Resolves semantic media colours from all useful PaletteGenerator roles.
  ///
  /// Palette extraction is shared between appearances. UI consumers resolve
  /// the same swatches against the active theme, including system changes.
  factory EchoMediaVisuals.fromPalette(
    PaletteGenerator? palette, {
    required Brightness brightness,
    Color fallbackSeed = EchoColors.contentTintFallback,
  }) {
    final paletteColors = _MediaCandidates.fromPalette(palette);
    final stage = _normalizeSeed(
      paletteColors.stageSeed ?? fallbackSeed,
      maximumSaturation: .82,
    );
    final tone = HSLColor.fromColor(stage).lightness;
    final dark = brightness == Brightness.dark;
    final ink = dark ? _lightMediaInk : _darkMediaInk;
    // Preserve the hue and chroma relationships, not the brightness of a
    // photograph. All night surfaces stay inside the same HSL lightness band.
    Color tint(Color source, double lightness, double strength) {
      final hsl = HSLColor.fromColor(source);
      return hsl
          .withLightness(lightness)
          .withSaturation((hsl.saturation * strength).clamp(0.0, .62))
          .toColor()
          .withValues(alpha: 1);
    }

    final base = tint(
      stage,
      dark ? .105 + .075 * tone : .835 + .055 * tone,
      .74,
    );
    final glow = tint(
      Color.lerp(stage, paletteColors.glowSeed ?? stage, .58)!,
      dark ? .155 + .06 * tone : .755 + .075 * tone,
      .85,
    );
    final reflection = tint(
      _secondaryHue(palette, stage),
      dark ? .182 : .797,
      .69,
    );
    final bottom = tint(
      Color.lerp(stage, paletteColors.bottomSeed ?? stage, .32)!,
      dark ? .085 + .02 * tone : .936,
      .51,
    );
    final mini = tint(stage, dark ? .111 : .965, .34);
    final panel = tint(stage, dark ? .125 : .95, .29);
    final surfaces = [base, glow, bottom, mini, panel, reflection];
    return EchoMediaVisuals._(
      stageBase: base,
      stageGlow: glow,
      stageReflection: reflection,
      stageBottom: bottom,
      miniSurface: mini,
      panelSurface: panel,
      foreground: ink,
      mutedForeground: _ensureContrastAcrossToward(
        Color.lerp(ink, base, .23)!,
        target: ink,
        backgrounds: surfaces,
        minimumRatio: 4.5,
      ),
      controlAccent: _ensureContrastAcrossToward(
        tint(paletteColors.accentSeed ?? stage, dark ? .76 : .265, .82),
        target: ink,
        backgrounds: surfaces,
        minimumRatio: dark ? 6 : 4.5,
      ),
    );
  }

  /// An explicit appearance is also required while artwork loads.
  factory EchoMediaVisuals.fallback({
    required Brightness brightness,
    Color seed = EchoColors.contentTintFallback,
  }) => EchoMediaVisuals.fromPalette(
    null,
    fallbackSeed: seed,
    brightness: brightness,
  );

  final Color stageBase;
  final Color stageGlow;
  final Color stageReflection;
  final Color stageBottom;
  final Color foreground;
  final Color mutedForeground;

  /// A foreground-only accent for glyphs, progress tracks, and boundaries.
  ///
  /// This is not a filled-control surface. No contrast guarantee is made for
  /// [foreground] drawn on top of this colour.
  final Color controlAccent;
  final Color miniSurface;
  final Color panelSurface;

  /// Same-appearance palettes already share a bounded lightness range and
  /// ink. A cover change needs only the colour mixes, with no contrast search
  /// in the frame loop. Mixed-appearance Hero flights still resolve polarity.
  static EchoMediaVisuals lerp(
    EchoMediaVisuals a,
    EchoMediaVisuals b,
    double t,
  ) {
    if (t <= 0 || a == b) return a;
    if (t >= 1) return b;
    Color mix(Color from, Color to) => Color.lerp(from, to, t)!;
    final base = mix(a.stageBase, b.stageBase);
    if (a.foreground == b.foreground) {
      return EchoMediaVisuals._(
        stageBase: base,
        stageGlow: mix(a.stageGlow, b.stageGlow),
        stageReflection: mix(a.stageReflection, b.stageReflection),
        stageBottom: mix(a.stageBottom, b.stageBottom),
        miniSurface: mix(a.miniSurface, b.miniSurface),
        panelSurface: mix(a.panelSurface, b.panelSurface),
        foreground: b.foreground,
        mutedForeground: mix(a.mutedForeground, b.mutedForeground),
        controlAccent: mix(a.controlAccent, b.controlAccent),
      );
    }
    final ink = _foregroundFor(base);
    Color surface(Color from, Color to) => _readableSurface(mix(from, to), ink);
    final surfaces = [
      _readableSurface(base, ink),
      surface(a.stageGlow, b.stageGlow),
      surface(a.stageBottom, b.stageBottom),
      surface(a.miniSurface, b.miniSurface),
      surface(a.panelSurface, b.panelSurface),
      surface(a.stageReflection, b.stageReflection),
    ];
    return EchoMediaVisuals._(
      stageBase: surfaces[0],
      stageGlow: surfaces[1],
      stageBottom: surfaces[2],
      miniSurface: surfaces[3],
      panelSurface: surfaces[4],
      stageReflection: surfaces[5],
      foreground: ink,
      mutedForeground: _ensureContrastAcrossToward(
        mix(a.mutedForeground, b.mutedForeground),
        target: ink,
        backgrounds: surfaces,
        minimumRatio: 4.5,
      ),
      controlAccent: _ensureContrastAcrossToward(
        mix(a.controlAccent, b.controlAccent),
        target: ink,
        backgrounds: surfaces,
        minimumRatio: 3,
      ),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is EchoMediaVisuals &&
        other.stageBase == stageBase &&
        other.stageGlow == stageGlow &&
        other.stageReflection == stageReflection &&
        other.stageBottom == stageBottom &&
        other.foreground == foreground &&
        other.mutedForeground == mutedForeground &&
        other.controlAccent == controlAccent &&
        other.miniSurface == miniSurface &&
        other.panelSurface == panelSurface;
  }

  @override
  int get hashCode => Object.hash(
    stageBase,
    stageGlow,
    stageReflection,
    stageBottom,
    foreground,
    mutedForeground,
    controlAccent,
    miniSurface,
    panelSurface,
  );
}

const Color _lightMediaInk = Color(0xFFF7F9FA);
const Color _darkMediaInk = Color(0xFF101316);

Color _foregroundFor(Color background) {
  final lightRatio = EchoColors.contrastRatio(_lightMediaInk, background);
  final darkRatio = EchoColors.contrastRatio(_darkMediaInk, background);
  return lightRatio >= darkRatio ? _lightMediaInk : _darkMediaInk;
}

Color _readableSurface(Color color, Color foreground) {
  return EchoColors.ensureForegroundContrast(
    color.withValues(alpha: 1),
    foreground: foreground,
    minimumRatio: 4.5,
  );
}

Color _normalizeSeed(Color color, {required double maximumSaturation}) {
  final hsl = HSLColor.fromColor(color.withValues(alpha: 1));
  return hsl
      .withSaturation(math.min(maximumSaturation, hsl.saturation))
      .withLightness(hsl.lightness.clamp(0.04, 0.96))
      .toColor()
      .withValues(alpha: 1);
}

Color _ensureContrastAcrossToward(
  Color color, {
  required Color target,
  required Iterable<Color> backgrounds,
  required double minimumRatio,
}) {
  final surfaces = backgrounds.toList(growable: false);
  assert(surfaces.isNotEmpty);

  bool passes(Color candidate) => surfaces.every(
    (surface) => EchoColors.contrastRatio(candidate, surface) >= minimumRatio,
  );

  final opaque = color.withValues(alpha: 1);
  if (passes(opaque)) return opaque;
  if (!passes(target)) return target;

  var failing = 0.0;
  var passing = 1.0;
  for (var iteration = 0; iteration < 20; iteration += 1) {
    final midpoint = (failing + passing) / 2;
    final candidate = Color.lerp(opaque, target, midpoint)!;
    if (passes(candidate)) {
      passing = midpoint;
    } else {
      failing = midpoint;
    }
  }
  return Color.lerp(opaque, target, passing)!.withValues(alpha: 1);
}

/// Prefer a second, visibly different hue already present on the cover.
/// A monochrome photograph keeps its original restrained palette.
Color _secondaryHue(PaletteGenerator? palette, Color base) {
  if (palette == null) return base;
  final count = math.max(1, palette.dominantColor?.population ?? 1);
  final primary = HSLColor.fromColor(base);
  var best = base;
  var score = 0.0;
  for (final sample in palette.paletteColors) {
    final fraction = sample.population / count;
    if (fraction < .045) continue;
    final hsl = HSLColor.fromColor(sample.color);
    if (hsl.saturation < .16 || hsl.lightness < .10 || hsl.lightness > .90) {
      continue;
    }
    final delta = (hsl.hue - primary.hue).abs();
    final separation = math.min(delta, 360 - delta);
    final candidate = separation * (.5 + hsl.saturation) * math.sqrt(fraction);
    if (separation > 32 && candidate > score) {
      best = sample.color;
      score = candidate;
    }
  }
  return best;
}

class _MediaCandidates {
  const _MediaCandidates({
    this.stageSeed,
    this.glowSeed,
    this.bottomSeed,
    this.accentSeed,
  });

  factory _MediaCandidates.fromPalette(PaletteGenerator? palette) {
    if (palette == null || palette.paletteColors.isEmpty) {
      return const _MediaCandidates();
    }

    final dominant = palette.dominantColor;
    final expressive = _bestExpressiveSwatch(palette);
    final stageSeed = _blendDominantWithIdentity(dominant, expressive);
    final lightVibrant = _meaningfulSwatch(palette.lightVibrantColor, dominant);
    final vibrant = _meaningfulSwatch(palette.vibrantColor, dominant);
    final darkVibrant = _meaningfulSwatch(palette.darkVibrantColor, dominant);
    final lightMuted = _meaningfulSwatch(palette.lightMutedColor, dominant);
    final muted = _meaningfulSwatch(palette.mutedColor, dominant);
    final darkMuted = _meaningfulSwatch(palette.darkMutedColor, dominant);

    return _MediaCandidates(
      stageSeed: stageSeed,
      glowSeed:
          lightVibrant?.color ??
          vibrant?.color ??
          lightMuted?.color ??
          expressive?.color,
      bottomSeed:
          darkMuted?.color ??
          darkVibrant?.color ??
          muted?.color ??
          dominant?.color,
      accentSeed:
          vibrant?.color ??
          lightVibrant?.color ??
          darkVibrant?.color ??
          expressive?.color ??
          dominant?.color,
    );
  }

  final Color? stageSeed;
  final Color? glowSeed;
  final Color? bottomSeed;
  final Color? accentSeed;
}

PaletteColor? _bestExpressiveSwatch(PaletteGenerator palette) {
  final dominantPopulation = math.max(
    1,
    palette.dominantColor?.population ?? 1,
  );
  final candidates = <(PaletteColor?, double)>[
    (palette.vibrantColor, 0.44),
    (palette.lightVibrantColor, 0.34),
    (palette.darkVibrantColor, 0.34),
    (palette.mutedColor, 0.28),
    (palette.lightMutedColor, 0.18),
    (palette.darkMutedColor, 0.18),
    for (final swatch in palette.paletteColors) (swatch, 0.10),
  ];

  PaletteColor? best;
  var bestScore = double.negativeInfinity;
  final seen = <Color>{};
  for (final (swatch, roleWeight) in candidates) {
    if (swatch == null || !seen.add(swatch.color)) continue;
    final population = (swatch.population / dominantPopulation).clamp(0, 1);
    if (swatch.color != palette.dominantColor?.color &&
        population < _minimumExpressivePopulationRatio) {
      continue;
    }
    final hsl = HSLColor.fromColor(swatch.color);
    final extremePenalty = (hsl.lightness - 0.5).abs() * 0.08;
    final score =
        roleWeight + hsl.saturation * 0.34 + population * 0.26 - extremePenalty;
    if (score > bestScore) {
      best = swatch;
      bestScore = score;
    }
  }
  return best;
}

Color? _blendDominantWithIdentity(
  PaletteColor? dominant,
  PaletteColor? expressive,
) {
  if (dominant == null) return expressive?.color;
  if (expressive == null || expressive.color == dominant.color) {
    return dominant.color;
  }

  final populationRatio =
      (expressive.population / math.max(1, dominant.population)).clamp(
        0.0,
        1.0,
      );
  if (populationRatio < _minimumExpressivePopulationRatio) {
    return dominant.color;
  }

  final dominantHsl = HSLColor.fromColor(dominant.color);
  final expressiveHsl = HSLColor.fromColor(expressive.color);
  var influence = 0.26;
  influence +=
      math.max(0, expressiveHsl.saturation - dominantHsl.saturation) * 0.34;
  if (dominantHsl.saturation < 0.10) influence += 0.10;
  if (dominantHsl.lightness < 0.08 || dominantHsl.lightness > 0.92) {
    influence += 0.08;
  }
  influence *= math.sqrt(populationRatio);
  return Color.lerp(
    dominant.color,
    expressive.color,
    influence.clamp(0.0, 0.60),
  );
}

const double _minimumExpressivePopulationRatio = 0.02;

PaletteColor? _meaningfulSwatch(PaletteColor? swatch, PaletteColor? dominant) {
  if (swatch == null || dominant == null || swatch.color == dominant.color) {
    return swatch;
  }
  final ratio = swatch.population / math.max(1, dominant.population);
  return ratio >= _minimumExpressivePopulationRatio ? swatch : null;
}
