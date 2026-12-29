import 'package:echoes/core/design/tokens/echo_appearance.dart';
import 'package:echoes/core/design/tokens/echo_breakpoints.dart';
import 'package:echoes/core/design/tokens/echo_colors.dart';
import 'package:echoes/core/design/tokens/echo_interaction.dart';
import 'package:echoes/core/design/tokens/echo_motion.dart';
import 'package:echoes/core/design/tokens/echo_radii.dart';
import 'package:echoes/core/design/tokens/echo_spacing.dart';
import 'package:echoes/core/design/tokens/echo_typography.dart';
import 'package:flutter/material.dart';

/// One theme for the app. Only darkness, density and interaction preferences vary.
abstract final class AppTheme {
  static ThemeData light({
    EchoColorTheme? colorTheme,
    EchoDensity density = EchoDensity.standard,
    EchoAppearance appearance = EchoAppearance.standard,
  }) {
    final resolvedTheme = colorTheme ?? appearance.colorTheme;
    final resolvedAppearance = appearance.colorTheme == resolvedTheme
        ? appearance
        : appearance.copyWith(colorTheme: resolvedTheme);
    return _build(
      Brightness.light,
      EchoColors.light(theme: resolvedTheme),
      density,
      resolvedAppearance,
    );
  }

  static ThemeData dark({
    bool oled = false,
    EchoColorTheme? colorTheme,
    EchoDensity density = EchoDensity.standard,
    EchoAppearance appearance = EchoAppearance.standard,
  }) {
    final resolvedTheme = colorTheme ?? appearance.colorTheme;
    final resolvedAppearance = appearance.colorTheme == resolvedTheme
        ? appearance
        : appearance.copyWith(colorTheme: resolvedTheme);
    return _build(
      Brightness.dark,
      EchoColors.dark(theme: resolvedTheme, oled: oled),
      density,
      resolvedAppearance,
    );
  }

  static ThemeData _build(
    Brightness brightness,
    EchoColors colors,
    EchoDensity density,
    EchoAppearance appearance,
  ) {
    // Flutter derives the remaining container and fixed roles from these colors.
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: colors.onAccent,
      secondary: colors.contentTint,
      onSecondary: colors.onContentTint,
      secondaryContainer: colors.raised,
      onSecondaryContainer: colors.ink,
      tertiary: colors.warning,
      onTertiary: colors.onWarning,
      error: colors.error,
      onError: colors.onError,
      surface: colors.surface,
      onSurface: colors.ink,
      surfaceDim: colors.canvas,
      surfaceContainerLowest: colors.canvas,
      surfaceContainer: colors.raised,
      surfaceContainerHigh: colors.raised,
      surfaceContainerHighest: colors.raised,
      onSurfaceVariant: colors.muted,
      outline: colors.controlBoundary,
      outlineVariant: colors.divider,
      shadow: Colors.transparent,
      scrim: colors.scrim,
      inverseSurface: colors.ink,
      onInverseSurface: colors.canvas,
      inversePrimary: EchoColors.ensureColorContrast(
        colors.accent,
        background: colors.ink,
      ),
      surfaceTint: Colors.transparent,
    );
    final typography = EchoTypography.standard(colors);
    final textTheme = TextTheme(
      displayLarge: typography.display,
      displayMedium: typography.display,
      displaySmall: typography.headline,
      headlineLarge: typography.headline,
      headlineMedium: typography.headline,
      headlineSmall: typography.title,
      titleLarge: typography.title,
      titleMedium: typography.title,
      titleSmall: typography.label,
      bodyLarge: typography.body,
      bodyMedium: typography.body,
      bodySmall: typography.metadata,
      labelLarge: typography.label,
      labelMedium: typography.label,
      labelSmall: typography.metadata,
    );

    return ThemeData(
      brightness: brightness,
      useMaterial3: true,
      colorScheme: colorScheme,
      primaryColor: colors.accent,
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      disabledColor: colors.onDisabled,
      dividerColor: Colors.transparent,
      focusColor: colors.accent,
      hoverColor: Colors.transparent,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      splashFactory: NoSplash.splashFactory,
      shadowColor: Colors.transparent,
      hintColor: colors.muted,
      unselectedWidgetColor: colors.muted,
      applyElevationOverlayColor: false,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[
        colors,
        typography,
        EchoSpacing.forDensity(density),
        EchoRadii.standard,
        EchoMotion.standard,
        EchoInteraction.forDensity(density),
        EchoBreakpoints.standard,
        appearance,
      ],
    );
  }
}
