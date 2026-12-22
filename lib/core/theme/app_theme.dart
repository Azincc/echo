import 'package:echoes/core/design/tokens/echo_appearance.dart';
import 'package:echoes/core/design/tokens/echo_breakpoints.dart';
import 'package:echoes/core/design/tokens/echo_interaction.dart';
import 'package:echoes/core/design/tokens/echo_motion.dart';
import 'package:echoes/core/design/tokens/echo_radii.dart';
import 'package:echoes/core/design/tokens/echo_spacing.dart';
import 'package:echoes/core/design/tokens/echo_typography.dart';
import 'package:echoes/core/theme/color_scheme.dart';
import 'package:flutter/material.dart';

/// Flutter compatibility theme backed entirely by Echo semantic tokens.
///
/// Visible component silhouettes belong to Echo components, not this class.
/// Personalization enters here: the selected palette, corner style, density,
/// and content preferences resolve into the token extensions every Echo widget
/// reads. Media surfaces override only the colors local to that scene.
abstract final class AppTheme {
  static ThemeData light({
    Color? seedColor,
    EchoPaletteId palette = EchoPaletteId.neutral,
    EchoCornerStyle cornerStyle = EchoCornerStyle.standard,
    EchoDensity density = EchoDensity.standard,
    EchoAppearance appearance = EchoAppearance.standard,
  }) {
    return _build(
      Brightness.light,
      seedColor,
      palette,
      cornerStyle,
      density,
      appearance,
    );
  }

  static ThemeData dark({
    Color? seedColor,
    EchoPaletteId palette = EchoPaletteId.neutral,
    EchoCornerStyle cornerStyle = EchoCornerStyle.standard,
    EchoDensity density = EchoDensity.standard,
    EchoAppearance appearance = EchoAppearance.standard,
  }) {
    return _build(
      Brightness.dark,
      seedColor,
      palette,
      cornerStyle,
      density,
      appearance,
    );
  }

  static ThemeData _build(
    Brightness brightness,
    Color? seedColor,
    EchoPaletteId palette,
    EchoCornerStyle cornerStyle,
    EchoDensity density,
    EchoAppearance appearance,
  ) {
    final colors = AppColorScheme.colorsFor(brightness, seedColor, palette);
    final typography = EchoTypography.standard(colors);
    final colorScheme = AppColorScheme.materialBridge(colors, brightness);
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
        EchoRadii.forStyle(cornerStyle),
        EchoMotion.standard,
        EchoInteraction.forDensity(density),
        EchoBreakpoints.standard,
        appearance,
      ],
    );
  }
}
