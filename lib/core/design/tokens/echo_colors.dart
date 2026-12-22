import 'package:flutter/material.dart';

/// Stable colors for application surfaces. Media scenes can override a copy.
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

  /// Persistent selection in lists and menus. The checkmark or active
  /// icon carries the accent while the surface stays neutral.
  Color get selectionFill => ink.withValues(alpha: .10);

  factory EchoColors.light() => _light;
  factory EchoColors.dark({bool oled = false}) => oled ? _oled : _dark;

  // Resolve the shared brand colors once per brightness, including previews.
  static final _light = _resolve(dark: false);
  static final _dark = _resolve(dark: true);
  // Keep the same foreground colors when switching to a darker OLED canvas.
  static final _oled = _dark.copyWith(
    canvas: Colors.black,
    surface: Colors.black,
    raised: const Color(0xFF141414),
    disabled: const Color(0xFF141414),
    divider: const Color(0xFF222222),
  );

  static EchoColors _resolve({required bool dark}) {
    final canvas = dark ? nightCanvas : dayCanvas;
    final surface = dark ? nightSurface : daySurface;
    final raised = dark ? nightRaised : dayRaised;
    final muted = dark ? nightMuted : dayMuted;
    final surfaces = [canvas, surface, raised];
    final accent = ensureColorContrastAcross(
      echoAccent,
      backgrounds: surfaces,
      minimumRatio: dark ? 6 : 4.5,
    );
    final tint = ensureColorContrast(
      contentTintFallback,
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
      contentTint: tint,
      onContentTint: readableOn(tint),
      canvas: canvas,
      surface: surface,
      raised: raised,
      ink: dark ? nightInk : dayInk,
      muted: muted,
      divider: dark ? nightDivider : dayDivider,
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
