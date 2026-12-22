import 'package:flutter/material.dart';

import 'echo_appearance.dart';

/// One neutral colour family for Echo's application chrome.
///
/// A palette only replaces the quiet surfaces and inks. Accent, content tint,
/// error, warning, and scrim stay shared so semantic meaning never depends on
/// the chosen family. Every ink is normalized for contrast in
/// [EchoColors.light] and [EchoColors.dark].
@immutable
class EchoNeutralPalette {
  const EchoNeutralPalette({
    required this.lightCanvas,
    required this.lightSurface,
    required this.lightRaised,
    required this.lightInk,
    required this.lightMuted,
    required this.lightDivider,
    required this.darkCanvas,
    required this.darkSurface,
    required this.darkRaised,
    required this.darkInk,
    required this.darkMuted,
    required this.darkDivider,
  });

  /// Echo's shipped cool-neutral chrome.
  static const EchoNeutralPalette neutral = EchoNeutralPalette(
    lightCanvas: EchoColors.dayCanvas,
    lightSurface: EchoColors.daySurface,
    lightRaised: EchoColors.dayRaised,
    lightInk: EchoColors.dayInk,
    lightMuted: EchoColors.dayMuted,
    lightDivider: EchoColors.dayDivider,
    darkCanvas: EchoColors.nightCanvas,
    darkSurface: EchoColors.nightSurface,
    darkRaised: EchoColors.nightRaised,
    darkInk: EchoColors.nightInk,
    darkMuted: EchoColors.nightMuted,
    darkDivider: EchoColors.nightDivider,
  );

  /// Warm paper and sand neutrals.
  static const EchoNeutralPalette warm = EchoNeutralPalette(
    lightCanvas: Color(0xFFF7F4F0),
    lightSurface: Color(0xFFFFFFFF),
    lightRaised: Color(0xFFEDE7E0),
    lightInk: Color(0xFF1D1A17),
    lightMuted: Color(0xFF6B625A),
    lightDivider: Color(0xFFE0D8CF),
    darkCanvas: Color(0xFF120F0D),
    darkSurface: Color(0xFF1A1613),
    darkRaised: Color(0xFF251F1B),
    darkInk: Color(0xFFF5F1EC),
    darkMuted: Color(0xFFB5ABA0),
    darkDivider: Color(0xFF332C26),
  );

  /// Ink-blue neutrals.
  static const EchoNeutralPalette cool = EchoNeutralPalette(
    lightCanvas: Color(0xFFF2F6FA),
    lightSurface: Color(0xFFFFFFFF),
    lightRaised: Color(0xFFE4EBF3),
    lightInk: Color(0xFF111821),
    lightMuted: Color(0xFF5A6675),
    lightDivider: Color(0xFFD2DBE6),
    darkCanvas: Color(0xFF0A0E14),
    darkSurface: Color(0xFF111722),
    darkRaised: Color(0xFF1A2230),
    darkInk: Color(0xFFEDF2F8),
    darkMuted: Color(0xFFA2AFBE),
    darkDivider: Color(0xFF27313F),
  );

  /// Maximum separation between ink and surface.
  static const EchoNeutralPalette contrast = EchoNeutralPalette(
    lightCanvas: Color(0xFFFFFFFF),
    lightSurface: Color(0xFFFFFFFF),
    lightRaised: Color(0xFFECECEC),
    lightInk: Color(0xFF000000),
    lightMuted: Color(0xFF474747),
    lightDivider: Color(0xFFC4C4C4),
    darkCanvas: Color(0xFF000000),
    darkSurface: Color(0xFF0A0A0A),
    darkRaised: Color(0xFF1E1E1E),
    darkInk: Color(0xFFFFFFFF),
    darkMuted: Color(0xFFBDBDBD),
    darkDivider: Color(0xFF303030),
  );

  /// True black for OLED panels. Light mode keeps the neutral family because
  /// pure black has no daylight counterpart.
  static const EchoNeutralPalette amoled = EchoNeutralPalette(
    lightCanvas: EchoColors.dayCanvas,
    lightSurface: EchoColors.daySurface,
    lightRaised: EchoColors.dayRaised,
    lightInk: EchoColors.dayInk,
    lightMuted: EchoColors.dayMuted,
    lightDivider: EchoColors.dayDivider,
    darkCanvas: Color(0xFF000000),
    darkSurface: Color(0xFF000000),
    darkRaised: Color(0xFF141414),
    darkInk: Color(0xFFF5F5F5),
    darkMuted: Color(0xFFB0B0B0),
    darkDivider: Color(0xFF222222),
  );

  factory EchoNeutralPalette.forId(EchoPaletteId id) {
    return switch (id) {
      EchoPaletteId.neutral => neutral,
      EchoPaletteId.warm => warm,
      EchoPaletteId.cool => cool,
      EchoPaletteId.contrast => contrast,
      EchoPaletteId.amoled => amoled,
    };
  }

  final Color lightCanvas;
  final Color lightSurface;
  final Color lightRaised;
  final Color lightInk;
  final Color lightMuted;
  final Color lightDivider;
  final Color darkCanvas;
  final Color darkSurface;
  final Color darkRaised;
  final Color darkInk;
  final Color darkMuted;
  final Color darkDivider;
}

/// Stable, semantic colors for Echo's quiet application chrome.
///
/// Material color roles are deliberately absent here. Framework roles are
/// derived from this extension in `AppColorScheme`, never the other way round.
@immutable
class EchoColors extends ThemeExtension<EchoColors> {
  const EchoColors({
    required this.accent,
    required this.onAccent,
    required this.contentTint,
    required this.onContentTint,
    required this.canvas,
    required this.surface,
    required this.raised,
    required this.ink,
    required this.muted,
    required this.divider,
    required this.controlBoundary,
    required this.error,
    required this.onError,
    required this.warning,
    required this.onWarning,
    required this.disabled,
    required this.onDisabled,
    required this.scrim,
  });

  static const Color echoAccent = Color(0xFF087661);
  static const Color defaultAccent = echoAccent;
  static const Color contentTintFallback = Color(0xFF274C50);

  static const Color dayCanvas = Color(0xFFF3F5F6);
  static const Color daySurface = Color(0xFFFFFFFF);
  static const Color dayRaised = Color(0xFFE6EBED);
  static const Color dayInk = Color(0xFF10191E);
  static const Color dayMuted = Color(0xFF56636C);
  static const Color dayDivider = Color(0xFFDAE1E4);

  static const Color nightCanvas = Color(0xFF0B1014);
  static const Color nightSurface = Color(0xFF151C21);
  static const Color nightRaised = Color(0xFF202A31);
  static const Color nightInk = Color(0xFFF5F8FA);
  static const Color nightMuted = Color(0xFFAEBDC5);
  static const Color nightDivider = Color(0xFF2A353C);

  static const Color clearError = Color(0xFFB84B48);
  static const Color measuredWarning = Color(0xFF9F6B20);
  static const Color stageScrim = Color(0x85071019);

  final Color accent;
  final Color onAccent;
  final Color contentTint;
  final Color onContentTint;
  final Color canvas;
  final Color surface;
  final Color raised;
  final Color ink;
  final Color muted;
  final Color divider;
  final Color controlBoundary;
  final Color error;
  final Color onError;
  final Color warning;
  final Color onWarning;
  final Color disabled;
  final Color onDisabled;
  final Color scrim;

  factory EchoColors.light({
    Color accent = defaultAccent,
    EchoNeutralPalette palette = EchoNeutralPalette.neutral,
  }) {
    final canvas = palette.lightCanvas;
    final surface = palette.lightSurface;
    final raised = palette.lightRaised;
    final surfaces = <Color>[canvas, surface, raised];
    final resolvedAccent = ensureColorContrastAcross(
      accent,
      backgrounds: surfaces,
    );
    final resolvedContentTint = ensureColorContrast(
      contentTintFallback,
      background: canvas,
      minimumRatio: 3,
    );
    final resolvedError = ensureColorContrastAcross(
      clearError,
      backgrounds: surfaces,
    );
    final resolvedWarning = ensureColorContrastAcross(
      measuredWarning,
      backgrounds: surfaces,
    );
    final resolvedControlBoundary = ensureColorContrastAcross(
      palette.lightMuted,
      backgrounds: surfaces,
      minimumRatio: 3,
    );

    return EchoColors(
      accent: resolvedAccent,
      onAccent: readableOn(resolvedAccent),
      contentTint: resolvedContentTint,
      onContentTint: readableOn(resolvedContentTint),
      canvas: canvas,
      surface: surface,
      raised: raised,
      ink: ensureColorContrastAcross(palette.lightInk, backgrounds: surfaces),
      muted: ensureColorContrastAcross(
        palette.lightMuted,
        backgrounds: surfaces,
      ),
      divider: palette.lightDivider,
      controlBoundary: resolvedControlBoundary,
      error: resolvedError,
      onError: readableOn(resolvedError),
      warning: resolvedWarning,
      onWarning: readableOn(resolvedWarning),
      disabled: raised,
      onDisabled: ensureColorContrast(palette.lightMuted, background: raised),
      scrim: stageScrim,
    );
  }

  factory EchoColors.dark({
    Color accent = defaultAccent,
    EchoNeutralPalette palette = EchoNeutralPalette.neutral,
  }) {
    final canvas = palette.darkCanvas;
    final surface = palette.darkSurface;
    final raised = palette.darkRaised;
    final surfaces = <Color>[canvas, surface, raised];
    final resolvedAccent = ensureColorContrastAcross(
      accent,
      backgrounds: [...surfaces, const Color(0xFF151C21)],
      minimumRatio: 6,
    );
    final resolvedContentTint = ensureColorContrast(
      contentTintFallback,
      background: canvas,
      minimumRatio: 3,
    );
    final resolvedError = ensureColorContrastAcross(
      clearError,
      backgrounds: surfaces,
    );
    final resolvedWarning = ensureColorContrastAcross(
      measuredWarning,
      backgrounds: surfaces,
    );
    final resolvedControlBoundary = ensureColorContrastAcross(
      palette.darkMuted,
      backgrounds: surfaces,
      minimumRatio: 3,
    );

    return EchoColors(
      accent: resolvedAccent,
      onAccent: readableOn(resolvedAccent),
      contentTint: resolvedContentTint,
      onContentTint: readableOn(resolvedContentTint),
      canvas: canvas,
      surface: surface,
      raised: raised,
      ink: ensureColorContrastAcross(palette.darkInk, backgrounds: surfaces),
      muted: ensureColorContrastAcross(
        palette.darkMuted,
        backgrounds: surfaces,
      ),
      divider: palette.darkDivider,
      controlBoundary: resolvedControlBoundary,
      error: resolvedError,
      onError: readableOn(resolvedError),
      warning: resolvedWarning,
      onWarning: readableOn(resolvedWarning),
      disabled: raised,
      onDisabled: ensureColorContrast(palette.darkMuted, background: raised),
      scrim: stageScrim,
    );
  }

  /// Returns the WCAG contrast ratio for [foreground] over [background].
  ///
  /// Translucent colors are composited before luminance is measured so this
  /// helper remains safe for focus rings, scrims, and media-derived colors.
  static double contrastRatio(Color foreground, Color background) {
    final opaqueBackground = _flatten(background, Colors.white);
    final opaqueForeground = _flatten(foreground, opaqueBackground);
    final foregroundLuminance = opaqueForeground.computeLuminance();
    final backgroundLuminance = opaqueBackground.computeLuminance();
    final lighter = foregroundLuminance > backgroundLuminance
        ? foregroundLuminance
        : backgroundLuminance;
    final darker = foregroundLuminance > backgroundLuminance
        ? backgroundLuminance
        : foregroundLuminance;
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// Chooses a black or white foreground with the strongest contrast.
  static Color readableOn(Color background) {
    const dark = Colors.black;
    const light = Colors.white;
    return contrastRatio(light, background) >= contrastRatio(dark, background)
        ? light
        : dark;
  }

  /// Adjusts [color] only as far as needed to contrast with [background].
  ///
  /// The adjustment travels toward black or white, whichever offers the
  /// larger available contrast. This preserves the original hue for as long
  /// as WCAG permits while guaranteeing a deterministic accessible result.
  static Color ensureColorContrast(
    Color color, {
    required Color background,
    double minimumRatio = 4.5,
  }) {
    assert(minimumRatio >= 1);
    final opaqueBackground = _flatten(background, Colors.white);
    final opaqueColor = _flatten(color, opaqueBackground);
    if (contrastRatio(opaqueColor, opaqueBackground) >= minimumRatio) {
      return opaqueColor;
    }

    const darkTarget = Colors.black;
    const lightTarget = Colors.white;
    final target =
        contrastRatio(darkTarget, opaqueBackground) >=
            contrastRatio(lightTarget, opaqueBackground)
        ? darkTarget
        : lightTarget;

    if (contrastRatio(target, opaqueBackground) < minimumRatio) {
      return target;
    }

    var failing = 0.0;
    var passing = 1.0;
    for (var index = 0; index < 18; index += 1) {
      final midpoint = (failing + passing) / 2;
      final candidate = Color.lerp(opaqueColor, target, midpoint)!;
      if (contrastRatio(candidate, opaqueBackground) >= minimumRatio) {
        passing = midpoint;
      } else {
        failing = midpoint;
      }
    }
    return Color.lerp(opaqueColor, target, passing)!;
  }

  /// Normalizes one semantic ink color against every surface it may appear on.
  static Color ensureColorContrastAcross(
    Color color, {
    required Iterable<Color> backgrounds,
    double minimumRatio = 4.5,
  }) {
    final surfaces = backgrounds.toList(growable: false);
    assert(surfaces.isNotEmpty);
    var candidate = color;
    for (var pass = 0; pass < surfaces.length * 3; pass += 1) {
      var weakestSurface = surfaces.first;
      var weakestRatio = contrastRatio(candidate, weakestSurface);
      for (final surface in surfaces.skip(1)) {
        final ratio = contrastRatio(candidate, surface);
        if (ratio < weakestRatio) {
          weakestRatio = ratio;
          weakestSurface = surface;
        }
      }
      if (weakestRatio >= minimumRatio) return candidate;
      candidate = ensureColorContrast(
        candidate,
        background: weakestSurface,
        minimumRatio: minimumRatio,
      );
    }
    return candidate;
  }

  /// Normalizes a background while keeping [foreground] unchanged.
  static Color ensureForegroundContrast(
    Color background, {
    required Color foreground,
    double minimumRatio = 4.5,
  }) {
    return ensureColorContrast(
      background,
      background: foreground,
      minimumRatio: minimumRatio,
    );
  }

  static Color _flatten(Color color, Color backdrop) {
    if (color.a >= 1) {
      return color;
    }
    return Color.alphaBlend(color, backdrop).withAlpha(0xFF);
  }

  @override
  bool operator ==(Object other) =>
      other is EchoColors &&
      other.accent == accent &&
      other.onAccent == onAccent &&
      other.contentTint == contentTint &&
      other.onContentTint == onContentTint &&
      other.canvas == canvas &&
      other.surface == surface &&
      other.raised == raised &&
      other.ink == ink &&
      other.muted == muted &&
      other.divider == divider &&
      other.controlBoundary == controlBoundary &&
      other.error == error &&
      other.onError == onError &&
      other.warning == warning &&
      other.onWarning == onWarning &&
      other.disabled == disabled &&
      other.onDisabled == onDisabled &&
      other.scrim == scrim;

  @override
  int get hashCode => Object.hash(
    accent,
    onAccent,
    contentTint,
    onContentTint,
    canvas,
    surface,
    raised,
    ink,
    muted,
    divider,
    controlBoundary,
    error,
    onError,
    warning,
    onWarning,
    disabled,
    onDisabled,
    scrim,
  );

  @override
  EchoColors copyWith({
    Color? accent,
    Color? onAccent,
    Color? contentTint,
    Color? onContentTint,
    Color? canvas,
    Color? surface,
    Color? raised,
    Color? ink,
    Color? muted,
    Color? divider,
    Color? controlBoundary,
    Color? error,
    Color? onError,
    Color? warning,
    Color? onWarning,
    Color? disabled,
    Color? onDisabled,
    Color? scrim,
  }) {
    return EchoColors(
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      contentTint: contentTint ?? this.contentTint,
      onContentTint: onContentTint ?? this.onContentTint,
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      raised: raised ?? this.raised,
      ink: ink ?? this.ink,
      muted: muted ?? this.muted,
      divider: divider ?? this.divider,
      controlBoundary: controlBoundary ?? this.controlBoundary,
      error: error ?? this.error,
      onError: onError ?? this.onError,
      warning: warning ?? this.warning,
      onWarning: onWarning ?? this.onWarning,
      disabled: disabled ?? this.disabled,
      onDisabled: onDisabled ?? this.onDisabled,
      scrim: scrim ?? this.scrim,
    );
  }

  @override
  EchoColors lerp(covariant EchoColors? other, double t) {
    if (other == null) {
      return this;
    }
    return EchoColors(
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      contentTint: Color.lerp(contentTint, other.contentTint, t)!,
      onContentTint: Color.lerp(onContentTint, other.onContentTint, t)!,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      controlBoundary: Color.lerp(controlBoundary, other.controlBoundary, t)!,
      error: Color.lerp(error, other.error, t)!,
      onError: Color.lerp(onError, other.onError, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      disabled: Color.lerp(disabled, other.disabled, t)!,
      onDisabled: Color.lerp(onDisabled, other.onDisabled, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
    );
  }
}
