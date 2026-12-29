import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'echo_appearance.dart';

/// Stable colors for application surfaces. Media scenes can override a copy.
@immutable
class EchoColors extends ThemeExtension<EchoColors> {
  const EchoColors({
    required this.accent,
    required this.onAccent,
    Color? primaryFill,
    Color? onPrimaryFill,
    this.primaryGlassAlpha = 0.76,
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
  }) : primaryFill = primaryFill ?? accent,
       onPrimaryFill = onPrimaryFill ?? onAccent;

  /// Default Mist Celadon sea-glass brand accent (replaces heavy `#087661`).
  static const Color echoAccent = Color(0xFF236660);
  static const Color contentTintFallback = Color(0xFF2B5456);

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

  /// Translucent Liquid Glass base fill for primary CTA capsules, decoupled
  /// from foreground [accent] so dark themes avoid chalky pastel slabs.
  final Color primaryFill;
  final Color onPrimaryFill;
  final double primaryGlassAlpha;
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

  /// Persistent selection in lists and menus. The checkmark or active
  /// icon carries the accent while the surface stays neutral.
  Color get selectionFill => ink.withValues(alpha: .10);

  factory EchoColors.light({EchoColorTheme theme = EchoColorTheme.celadon}) =>
      _lightByTheme[theme]!;

  factory EchoColors.dark({
    EchoColorTheme theme = EchoColorTheme.celadon,
    bool oled = false,
  }) => oled ? _oledByTheme[theme]! : _darkByTheme[theme]!;

  static final Map<EchoColorTheme, EchoColors> _lightByTheme = {
    for (final theme in EchoColorTheme.values)
      theme: _resolve(theme: theme, dark: false),
  };

  static final Map<EchoColorTheme, EchoColors> _darkByTheme = {
    for (final theme in EchoColorTheme.values)
      theme: _resolve(theme: theme, dark: true),
  };

  // Keep the same foreground colors when switching to a darker OLED canvas.
  static final Map<EchoColorTheme, EchoColors> _oledByTheme = {
    for (final theme in EchoColorTheme.values)
      theme: _darkByTheme[theme]!.copyWith(
        canvas: Colors.black,
        surface: Colors.black,
        raised: const Color(0xFF141414),
        disabled: const Color(0xFF141414),
        divider: const Color(0xFF222222),
      ),
  };

  static EchoColors _resolve({
    required EchoColorTheme theme,
    required bool dark,
  }) {
    final spec = _PaletteSpec.of(theme);
    final canvas = dark ? spec.nightCanvas : spec.dayCanvas;
    final surface = dark ? spec.nightSurface : spec.daySurface;
    final raised = dark ? spec.nightRaised : spec.dayRaised;
    final ink = dark ? spec.nightInk : spec.dayInk;
    final divider = dark ? spec.nightDivider : spec.dayDivider;
    final surfaces = [canvas, surface, raised];
    final muted = ensureColorContrastAcross(
      dark ? spec.nightMuted : spec.dayMuted,
      backgrounds: surfaces,
      minimumRatio: 4.5,
    );
    final accent = ensureColorContrastAcross(
      dark ? spec.darkSignal : spec.lightSignal,
      backgrounds: surfaces,
      minimumRatio: dark ? 6 : 4.5,
    );
    final primaryFill = dark ? spec.darkPrimaryFill : spec.lightPrimaryFill;
    final rawOnPrimary = dark
        ? spec.darkOnPrimaryFill
        : spec.lightOnPrimaryFill;
    final onPrimaryFill = ensureColorContrast(
      rawOnPrimary,
      background: primaryFill,
    );
    final tint = ensureColorContrast(
      spec.contentTint,
      background: canvas,
      minimumRatio: 3,
    );
    final error = ensureColorContrastAcross(clearError, backgrounds: surfaces);
    final warning = ensureColorContrastAcross(
      measuredWarning,
      backgrounds: surfaces,
    );
    return EchoColors(
      accent: accent,
      onAccent: readableOn(accent),
      primaryFill: primaryFill,
      onPrimaryFill: onPrimaryFill,
      primaryGlassAlpha: dark
          ? spec.darkPrimaryGlassAlpha
          : spec.lightPrimaryGlassAlpha,
      contentTint: tint,
      onContentTint: readableOn(tint),
      canvas: canvas,
      surface: surface,
      raised: raised,
      ink: ink,
      muted: muted,
      divider: divider,
      controlBoundary: muted,
      error: error,
      onError: readableOn(error),
      warning: warning,
      onWarning: readableOn(warning),
      disabled: raised,
      onDisabled: muted,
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
      other.primaryFill == primaryFill &&
      other.onPrimaryFill == onPrimaryFill &&
      other.primaryGlassAlpha == primaryGlassAlpha &&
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
  int get hashCode => Object.hashAll(<Object>[
    accent,
    onAccent,
    primaryFill,
    onPrimaryFill,
    primaryGlassAlpha,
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
  ]);

  @override
  EchoColors copyWith({
    Color? accent,
    Color? onAccent,
    Color? primaryFill,
    Color? onPrimaryFill,
    double? primaryGlassAlpha,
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
      primaryFill: primaryFill ?? this.primaryFill,
      onPrimaryFill: onPrimaryFill ?? this.onPrimaryFill,
      primaryGlassAlpha: primaryGlassAlpha ?? this.primaryGlassAlpha,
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
      primaryFill: Color.lerp(primaryFill, other.primaryFill, t)!,
      onPrimaryFill: Color.lerp(onPrimaryFill, other.onPrimaryFill, t)!,
      primaryGlassAlpha: lerpDouble(
        primaryGlassAlpha,
        other.primaryGlassAlpha,
        t,
      )!,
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

class _PaletteSpec {
  const _PaletteSpec({
    required this.dayCanvas,
    required this.daySurface,
    required this.dayRaised,
    required this.dayInk,
    required this.dayMuted,
    required this.dayDivider,
    required this.nightCanvas,
    required this.nightSurface,
    required this.nightRaised,
    required this.nightInk,
    required this.nightMuted,
    required this.nightDivider,
    required this.lightSignal,
    required this.darkSignal,
    required this.lightPrimaryFill,
    required this.lightOnPrimaryFill,
    required this.lightPrimaryGlassAlpha,
    required this.darkPrimaryFill,
    required this.darkOnPrimaryFill,
    required this.darkPrimaryGlassAlpha,
    required this.contentTint,
  });

  final Color dayCanvas;
  final Color daySurface;
  final Color dayRaised;
  final Color dayInk;
  final Color dayMuted;
  final Color dayDivider;

  final Color nightCanvas;
  final Color nightSurface;
  final Color nightRaised;
  final Color nightInk;
  final Color nightMuted;
  final Color nightDivider;

  final Color lightSignal;
  final Color darkSignal;

  final Color lightPrimaryFill;
  final Color lightOnPrimaryFill;
  final double lightPrimaryGlassAlpha;

  final Color darkPrimaryFill;
  final Color darkOnPrimaryFill;
  final double darkPrimaryGlassAlpha;

  final Color contentTint;

  static _PaletteSpec of(EchoColorTheme theme) => switch (theme) {
    // 2. 雾霭青玉（默认）
    EchoColorTheme.celadon => const _PaletteSpec(
      dayCanvas: EchoColors.dayCanvas,
      daySurface: EchoColors.daySurface,
      dayRaised: EchoColors.dayRaised,
      dayInk: EchoColors.dayInk,
      dayMuted: EchoColors.dayMuted,
      dayDivider: EchoColors.dayDivider,
      nightCanvas: EchoColors.nightCanvas,
      nightSurface: EchoColors.nightSurface,
      nightRaised: EchoColors.nightRaised,
      nightInk: EchoColors.nightInk,
      nightMuted: EchoColors.nightMuted,
      nightDivider: EchoColors.nightDivider,
      lightSignal: Color(0xFF236660),
      darkSignal: Color(0xFF82CFC7),
      lightPrimaryFill: Color(0xFF236660),
      lightOnPrimaryFill: Colors.white,
      lightPrimaryGlassAlpha: 0.80,
      darkPrimaryFill: Color(0xFF246862),
      darkOnPrimaryFill: Color(0xFFF4FBFA),
      darkPrimaryGlassAlpha: 0.68,
      contentTint: EchoColors.contentTintFallback,
    ),
    // 1. 冰晶曜石
    EchoColorTheme.crystal => const _PaletteSpec(
      dayCanvas: Color(0xFFF4F6F9),
      daySurface: Color(0xFFFFFFFF),
      dayRaised: Color(0xFFE8EDF3),
      dayInk: Color(0xFF0F1620),
      dayMuted: Color(0xFF566373),
      dayDivider: Color(0xFFD9E1EA),
      nightCanvas: Color(0xFF0A0D12),
      nightSurface: Color(0xFF131820),
      nightRaised: Color(0xFF1D2430),
      nightInk: Color(0xFFF3F6FA),
      nightMuted: Color(0xFFA8B4C2),
      nightDivider: Color(0xFF27303D),
      lightSignal: Color(0xFF1C6491),
      darkSignal: Color(0xFF7CC8F8),
      lightPrimaryFill: Color(0xFF18212D),
      lightOnPrimaryFill: Colors.white,
      lightPrimaryGlassAlpha: 0.84,
      darkPrimaryFill: Color(0xFFEAF0F7),
      darkOnPrimaryFill: Color(0xFF0A0E14),
      darkPrimaryGlassAlpha: 0.86,
      contentTint: Color(0xFF2D3E50),
    ),
    // 3. 冰川钴蓝
    EchoColorTheme.cobalt => const _PaletteSpec(
      dayCanvas: Color(0xFFF3F6FA),
      daySurface: Color(0xFFFFFFFF),
      dayRaised: Color(0xFFE6ECF5),
      dayInk: Color(0xFF0E1522),
      dayMuted: Color(0xFF556275),
      dayDivider: Color(0xFFD8E0EC),
      nightCanvas: Color(0xFF090D14),
      nightSurface: Color(0xFF121824),
      nightRaised: Color(0xFF1C2434),
      nightInk: Color(0xFFF2F6FC),
      nightMuted: Color(0xFFA7B4C7),
      nightDivider: Color(0xFF263144),
      lightSignal: Color(0xFF245CA6),
      darkSignal: Color(0xFF85B8FF),
      lightPrimaryFill: Color(0xFF245CA6),
      lightOnPrimaryFill: Colors.white,
      lightPrimaryGlassAlpha: 0.82,
      darkPrimaryFill: Color(0xFF2B63B8),
      darkOnPrimaryFill: Color(0xFFF5F9FF),
      darkPrimaryGlassAlpha: 0.68,
      contentTint: Color(0xFF264063),
    ),
    // 4. 钛金暖石英
    EchoColorTheme.quartz => const _PaletteSpec(
      dayCanvas: Color(0xFFF6F5F2),
      daySurface: Color(0xFFFFFFFF),
      dayRaised: Color(0xFFECEAE4),
      dayInk: Color(0xFF161514),
      dayMuted: Color(0xFF635F59),
      dayDivider: Color(0xFFE0DDD5),
      nightCanvas: Color(0xFF0D0D10),
      nightSurface: Color(0xFF16161B),
      nightRaised: Color(0xFF222229),
      nightInk: Color(0xFFF6F4F0),
      nightMuted: Color(0xFFB5B0A8),
      nightDivider: Color(0xFF2E2E36),
      lightSignal: Color(0xFF7D552D),
      darkSignal: Color(0xFFE3C39D),
      lightPrimaryFill: Color(0xFF201E1D),
      lightOnPrimaryFill: Color(0xFFFAF8F5),
      lightPrimaryGlassAlpha: 0.84,
      darkPrimaryFill: Color(0xFFDFD1BE),
      darkOnPrimaryFill: Color(0xFF121110),
      darkPrimaryGlassAlpha: 0.84,
      contentTint: Color(0xFF4A3F35),
    ),
  };
}
