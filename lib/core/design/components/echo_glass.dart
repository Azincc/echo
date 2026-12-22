import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../echo_context.dart';
import '../echo_haptics.dart';
import 'echo_icon.dart';
import 'echo_pressable.dart';
import '../tokens/echo_appearance.dart';

/// One application-level quality budget. Never put a separate performance
/// monitor in every playback surface or behind each item in a scroll view.
class EchoGlassHost extends StatefulWidget {
  const EchoGlassHost({super.key, required this.child});

  final Widget child;

  @override
  State<EchoGlassHost> createState() => _EchoGlassHostState();
}

class _EchoGlassHostState extends State<EchoGlassHost> {
  bool _failed = false;
  GlassWarmUpMode? _requested;
  Future<void>? _warming;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_failed || EchoGlass.useSolid(context)) return;
    // Auto preloads the lightweight programs too. A light start can upgrade
    // later, but toggling back must never queue another initialization.
    final mode =
        ImageFilter.isShaderFilterSupported &&
            context.echoAppearance.glassMode == EchoGlassMode.adaptive
        ? GlassWarmUpMode.auto
        : GlassWarmUpMode.never;
    if (_requested == mode || _requested == GlassWarmUpMode.auto) return;
    _requested = mode;
    _warming = _warm(mode, _warming);
  }

  Future<void> _warm(GlassWarmUpMode mode, Future<void>? previous) async {
    if (previous != null) await previous;
    if (!mounted || _failed) return;
    try {
      await LiquidGlassWidgets.initialize(
        enablePerformanceMonitor: false,
        warmUpMode: mode,
      );
    } catch (error) {
      debugPrint('Glass shaders unavailable. Using solid surfaces. $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LiquidGlassWidgets.wrap(
      adaptiveQuality: true,
      brightnessResolver: Theme.maybeBrightnessOf,
      child: GlassAccessibilityScope(
        reduceTransparency: _failed || EchoGlass.useSolid(context),
        child: widget.child,
      ),
    );
  }
}

/// The material belongs to floating controls. A surface outside a glass host
/// (e.g. a stand-alone route) always has an opaque, readable alternative.
abstract final class EchoGlass {
  static bool useSolid(BuildContext context) =>
      context.echoAppearance.glassMode == EchoGlassMode.solid ||
      MediaQuery.highContrastOf(context) ||
      context.echoReduceMotion;

  static GlassQuality? qualityOf(BuildContext context) {
    final budget = GlassAdaptiveScopeData.maybeOf(context);
    if (budget == null ||
        useSolid(context) ||
        GlassAccessibilityData.of(context).reduceTransparency) {
      return null;
    }
    if (budget.effectiveQuality == GlassQuality.minimal ||
        context.echoAppearance.glassMode == EchoGlassMode.light) {
      return GlassQuality.minimal;
    }
    return budget.effectiveQuality;
  }

  /// Canvas groups never request a shader. Navigation, transport and
  /// floating buttons all sample the same glass. Sheets are deeper.
  static LiquidGlassSettings material(
    Color base, {
    EchoGlassKind kind = EchoGlassKind.control,
  }) {
    final dark = base.computeLuminance() < .35;
    final sheet = kind == EchoGlassKind.sheet;
    return LiquidGlassSettings(
      glassColor: base.withValues(
        alpha: sheet ? (dark ? .58 : .61) : (dark ? .44 : .58),
      ),
      blur: sheet ? 30 : 16,
      thickness: 14,
      lightIntensity: dark ? .43 : .65,
      refractiveIndex: 1.17,
      chromaticAberration: .006,
      saturation: 1.22,
      glowIntensity: .26,
    );
  }

  static Color selectionFill(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Colors.white.withValues(alpha: .20)
      : Colors.white;

  static List<BoxShadow>? selectionShadow(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light &&
          !MediaQuery.highContrastOf(context)
      ? const [
          BoxShadow(
            color: Color(0x1A061623),
            blurRadius: 5,
            offset: Offset(0, 1),
          ),
        ]
      : null;

  static BoxDecoration rim(Color base, double radius) => BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: Colors.white.withValues(
        alpha: base.computeLuminance() < .35 ? .14 : .55,
      ),
      width: .65,
    ),
  );
}

enum EchoGlassKind { control, sheet }

/// One optical layer. An opaque fill is used exclusively for the solid
/// fallback. The rim is a stroke, so it cannot obscure the sampled backdrop.
class EchoGlassSurface extends StatelessWidget {
  const EchoGlassSurface({
    super.key,
    required this.color,
    required this.radius,
    this.child = const SizedBox.expand(),
    this.kind = EchoGlassKind.control,
    this.clip = false,
  });

  final Color color;
  final double radius;
  final Widget child;
  final EchoGlassKind kind;
  final bool clip;

  @override
  Widget build(BuildContext context) {
    final quality = EchoGlass.qualityOf(context);
    final corners = BorderRadius.circular(radius);
    if (quality == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: corners,
          border: MediaQuery.highContrastOf(context)
              ? Border.all(color: context.echoColors.controlBoundary)
              : null,
        ),
        child: clip ? ClipRRect(borderRadius: corners, child: child) : child,
      );
    }

    final dark = color.computeLuminance() < .35;
    final sheet = kind == EchoGlassKind.sheet;
    final tier = sheet && quality == GlassQuality.premium
        ? GlassQuality.standard
        : quality;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: [
          BoxShadow(
            color: const Color(0xff061623).withValues(alpha: dark ? .20 : .085),
            blurRadius: 16,
            offset: const Offset(0, 4),
            spreadRadius: -4,
          ),
        ],
      ),
      child: AdaptiveGlass(
        shape: LiquidRoundedRectangle(borderRadius: radius),
        quality: tier,
        settings: EchoGlass.material(color, kind: kind),
        allowElevation: false,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: EchoGlass.rim(color, radius),
          child: clip ? ClipRRect(borderRadius: corners, child: child) : child,
        ),
      ),
    );
  }
}

/// Standalone circular action with native glass stretch and a single accessible
/// action. A row of buttons can instead share one EchoGlassSurface.
class EchoGlassOrb extends StatelessWidget {
  const EchoGlassOrb({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.size = 48,
    this.iconSize = 22,
    this.foreground,
    this.fill,
    this.selected = false,
    this.autofocus = false,
    this.iconBuilder,
    this.haptic,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final Color? foreground;
  final Color? fill;
  final bool selected;
  final bool autofocus;
  final Widget Function(Icon icon)? iconBuilder;
  final EchoHaptic? haptic;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final quality = EchoGlass.qualityOf(context);
    final base = fill ?? colors.surface;
    final ink = foreground ?? (selected ? colors.accent : colors.ink);
    final glyph = EchoIcon(icon, size: iconSize, color: ink);
    final content = iconBuilder?.call(glyph) ?? glyph;
    final action = onPressed;
    void invoke() {
      if (action == null) return;
      if (haptic != null) EchoHaptics.play(context, haptic!);
      action();
    }

    if (quality == null ||
        action == null ||
        MediaQuery.accessibleNavigationOf(context)) {
      return EchoPressable(
        semanticLabel: label,
        selected: selected,
        onPressed: action == null ? null : invoke,
        autofocus: autofocus,
        scaleOnPress: true,
        borderRadius: context.echoRadii.pill,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: base),
          alignment: Alignment.center,
          child: content,
        ),
      );
    }
    return Semantics(
      container: true,
      label: label,
      button: true,
      selected: selected,
      excludeSemantics: true,
      onTap: invoke,
      child: SizedBox.square(
        dimension: size,
        child: GlassButton.custom(
          onTap: invoke,
          autofocus: autofocus,
          width: size,
          height: size,
          quality: quality,
          useOwnLayer: true,
          interactionScale: 1.055,
          stretch: .36,
          settings: EchoGlass.material(base),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: EchoGlass.rim(base, size / 2),
            child: Center(child: content),
          ),
        ),
      ),
    );
  }
}
