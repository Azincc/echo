import 'package:flutter/material.dart';

import '../tokens/echo_colors.dart';
import '../tokens/echo_typography.dart';
import 'echo_media_visuals.dart';

enum EchoMediaSurfaceRole { stage, mini, panel }

/// Installs artwork-derived Echo tokens for one media-led subtree.
///
/// Only the two media tokens are inherited here. Material widgets and layout
/// tokens keep the app theme, even when opening a route from the player.
class EchoMediaColorScope extends StatefulWidget {
  const EchoMediaColorScope({
    super.key,
    required this.visuals,
    required this.role,
    required this.child,
  });

  final EchoMediaVisuals visuals;
  final EchoMediaSurfaceRole role;
  final Widget child;

  static EchoColors? maybeColorsOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_MediaToken<EchoColors>>()
      ?.value;

  static EchoTypography? maybeTypographyOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_MediaToken<EchoTypography>>()
      ?.value;

  @override
  State<EchoMediaColorScope> createState() => _EchoMediaColorScopeState();
}

class _EchoMediaColorScopeState extends State<EchoMediaColorScope> {
  (EchoColors, EchoTypography)? _tokens;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tokens = null;
  }

  @override
  void didUpdateWidget(EchoMediaColorScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visuals != widget.visuals || oldWidget.role != widget.role) {
      _tokens = null;
    }
  }

  (EchoColors, EchoTypography) _resolve() {
    // A sheet can inherit a captured player palette. Always derive its own
    // tokens from the live app theme so system appearance changes propagate.
    final parentTheme = Theme.of(context);
    final parentColors =
        parentTheme.extension<EchoColors>() ??
        (parentTheme.brightness == Brightness.dark
            ? EchoColors.dark()
            : EchoColors.light());
    final colors = _mediaColors(
      parentColors,
      widget.visuals,
      widget.role,
      highContrast: MediaQuery.highContrastOf(context),
    );
    final typography = _mediaTypography(
      parentTheme.extension<EchoTypography>() ??
          EchoTypography.standard(parentColors),
      colors,
    );
    return (colors, typography);
  }

  @override
  Widget build(BuildContext context) {
    final (colors, typography) = _tokens ??= _resolve();
    return _MediaToken<EchoColors>(
      value: colors,
      child: _MediaToken<EchoTypography>(
        value: typography,
        child: widget.child,
      ),
    );
  }
}

/// Separate inherited dependencies keep a change in surface colour from
/// invalidating text whose ink and typography have stayed the same.
class _MediaToken<T> extends InheritedTheme {
  const _MediaToken({required this.value, required super.child});
  final T value;

  @override
  bool updateShouldNotify(_MediaToken<T> oldWidget) => oldWidget.value != value;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      _MediaToken<T>(value: value, child: child);
}

EchoColors _mediaColors(
  EchoColors parent,
  EchoMediaVisuals visuals,
  EchoMediaSurfaceRole role, {
  required bool highContrast,
}) {
  final (canvas, surface, raised) = switch (role) {
    EchoMediaSurfaceRole.stage => (
      visuals.stageBase,
      visuals.stageBase,
      visuals.stageGlow,
    ),
    EchoMediaSurfaceRole.mini => (
      visuals.miniSurface,
      visuals.miniSurface,
      visuals.panelSurface,
    ),
    EchoMediaSurfaceRole.panel => (
      visuals.panelSurface,
      visuals.panelSurface,
      visuals.miniSurface,
    ),
  };
  final mediaSurfaces = <Color>[
    visuals.stageBase,
    visuals.stageGlow,
    visuals.stageReflection,
    visuals.stageBottom,
    visuals.miniSurface,
    visuals.panelSurface,
  ];
  final error = EchoColors.ensureColorContrastAcross(
    parent.error,
    backgrounds: mediaSurfaces,
  );
  final warning = EchoColors.ensureColorContrastAcross(
    parent.warning,
    backgrounds: mediaSurfaces,
  );
  final divider = EchoColors.ensureColorContrastAcross(
    parent.divider,
    backgrounds: mediaSurfaces,
    minimumRatio: 3,
  );
  final onDisabled = EchoColors.ensureColorContrastAcross(
    Color.lerp(visuals.mutedForeground, surface, 0.18)!,
    backgrounds: mediaSurfaces,
    minimumRatio: 3,
  );
  final onAccent = EchoColors.ensureColorContrast(
    EchoColors.readableOn(visuals.controlAccent),
    background: visuals.controlAccent,
  );

  return parent.copyWith(
    accent: visuals.controlAccent,
    onAccent: onAccent,
    primaryFill: visuals.controlAccent,
    onPrimaryFill: onAccent,
    primaryGlassAlpha: 0.78,
    contentTint: visuals.controlAccent,
    onContentTint: onAccent,
    canvas: canvas,
    surface: surface,
    raised: raised,
    ink: visuals.foreground,
    muted: highContrast ? visuals.foreground : visuals.mutedForeground,
    divider: divider,
    controlBoundary: visuals.controlAccent,
    error: error,
    onError: EchoColors.readableOn(error),
    warning: warning,
    onWarning: EchoColors.readableOn(warning),
    disabled: raised,
    onDisabled: onDisabled,
  );
}

EchoTypography _mediaTypography(EchoTypography parent, EchoColors colors) {
  return parent.copyWith(
    display: parent.display.copyWith(color: colors.ink),
    headline: parent.headline.copyWith(color: colors.ink),
    title: parent.title.copyWith(color: colors.ink),
    body: parent.body.copyWith(color: colors.ink),
    label: parent.label.copyWith(color: colors.ink),
    metadata: parent.metadata.copyWith(color: colors.muted),
  );
}
