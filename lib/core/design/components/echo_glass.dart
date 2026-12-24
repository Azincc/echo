import 'dart:ui' show Canvas, ColorFilter, ImageFilter, Paint, PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../echo_context.dart';
import '../echo_haptics.dart';
import '../tokens/echo_appearance.dart';
import '../tokens/echo_colors.dart';
import 'echo_icon.dart';
import 'echo_pressable.dart';

/// One application-level quality budget. Never put a separate performance
/// monitor in every playback surface or behind each item in a scroll view.
class EchoGlassHost extends StatefulWidget {
  const EchoGlassHost({super.key, required this.child});

  final Widget child;

  @override
  State<EchoGlassHost> createState() => _EchoGlassHostState();
}

class _EchoGlassHostState extends State<EchoGlassHost> {
  static bool _pipelinesWarmed = false;

  bool _failed = false;
  GlassWarmUpMode? _warmedMode;
  Future<void>? _warming;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (EchoGlass.useSolid(context)) return;
    final tier = context.echoAppearance.glassQuality;
    if (tier == EchoGlassQuality.minimal) return;
    final desired =
        ImageFilter.isShaderFilterSupported &&
            (tier == EchoGlassQuality.auto || tier == EchoGlassQuality.premium)
        ? GlassWarmUpMode.auto
        : GlassWarmUpMode.never;
    if (_warmedMode == desired || _warmedMode == GlassWarmUpMode.auto) return;
    _warmedMode = desired;
    _warming = _warm(desired, _warming);
  }

  Future<void> _warm(GlassWarmUpMode mode, Future<void>? previous) async {
    if (previous != null) await previous;
    if (!mounted) return;
    try {
      await LiquidGlassWidgets.initialize(
        enablePerformanceMonitor: false,
        warmUpMode: mode,
      );
      if (mounted && !_pipelinesWarmed && !EchoGlass.useSolid(context)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _pipelinesWarmed || EchoGlass.useSolid(context)) {
            return;
          }
          _warmRasterPipelines();
        });
      }
    } catch (error) {
      debugPrint('Glass shaders unavailable. Using solid surfaces. $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  // Warm the radial atmosphere shader, Gaussian blur, and saturated cover
  // filter on a tiny offscreen surface once so first player expansion avoids
  // cold Impeller/Skia pipeline compilation mid-flight.
  void _warmRasterPipelines() {
    _pipelinesWarmed = true;
    try {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      const area = Rect.fromLTWH(0, 0, 16, 16);
      canvas.drawRect(
        area,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(0, -.2),
            radius: 1.34,
            colors: [Color(0x0007101A), Color(0x3D07101A)],
            stops: [.36, 1],
          ).createShader(area),
      );
      canvas.drawRect(
        area,
        Paint()
          ..shader = const RadialGradient(
            radius: .5,
            colors: [Color(0x66FFFFFF), Color(0x33FFFFFF), Color(0x00000000)],
            stops: [0, .48, 1],
          ).createShader(area),
      );
      final atmosphereBlur = Paint()
        ..imageFilter = ImageFilter.blur(sigmaX: 16, sigmaY: 16);
      canvas.saveLayer(area, atmosphereBlur);
      canvas.drawRect(area, Paint()..color = const Color(0x40FFFFFF));
      canvas.restore();
      final artworkFilter = Paint()
        ..colorFilter = const ColorFilter.matrix(<double>[
          1.15,
          -0.08,
          -0.08,
          0,
          0,
          -0.08,
          1.15,
          -0.08,
          0,
          0,
          -0.08,
          -0.08,
          1.15,
          0,
          0,
          0,
          0,
          0,
          1,
          0,
        ])
        ..imageFilter = ImageFilter.blur(sigmaX: 3.5, sigmaY: 3.5);
      canvas.saveLayer(area, artworkFilter);
      canvas.drawRect(area, Paint()..color = const Color(0x40000000));
      canvas.restore();
      final picture = recorder.endRecording();
      try {
        final image = picture.toImageSync(16, 16);
        image.dispose();
      } finally {
        picture.dispose();
      }
    } catch (_) {
      // Best-effort pipeline warmup; never fail on headless/software tests.
    }
  }

  static GlassAdaptiveScopeConfig _configFor(EchoGlassQuality tier) =>
      switch (tier) {
        EchoGlassQuality.auto => const GlassAdaptiveScopeConfig(
          minQuality: GlassQuality.minimal,
          maxQuality: GlassQuality.premium,
          allowStepUp: true,
        ),
        EchoGlassQuality.minimal => const GlassAdaptiveScopeConfig(
          minQuality: GlassQuality.minimal,
          maxQuality: GlassQuality.minimal,
          initialQuality: GlassQuality.minimal,
          allowStepUp: false,
        ),
        EchoGlassQuality.standard => const GlassAdaptiveScopeConfig(
          minQuality: GlassQuality.standard,
          maxQuality: GlassQuality.standard,
          initialQuality: GlassQuality.standard,
          allowStepUp: false,
        ),
        EchoGlassQuality.premium => GlassAdaptiveScopeConfig(
          minQuality: ImageFilter.isShaderFilterSupported
              ? GlassQuality.premium
              : GlassQuality.standard,
          maxQuality: GlassQuality.premium,
          initialQuality: ImageFilter.isShaderFilterSupported
              ? GlassQuality.premium
              : GlassQuality.standard,
          allowStepUp: false,
        ),
      };

  @override
  Widget build(BuildContext context) {
    final tier = context.echoAppearance.glassQuality;
    return LiquidGlassWidgets.wrap(
      adaptiveQuality: true,
      adaptiveConfig: _configFor(tier),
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
      MediaQuery.highContrastOf(context) || context.echoReduceMotion;

  static bool isMinimal(BuildContext context) =>
      qualityOf(context) == GlassQuality.minimal;

  static GlassQuality? qualityOf(BuildContext context) {
    final budget = GlassAdaptiveScopeData.maybeOf(context);
    if (budget == null ||
        useSolid(context) ||
        GlassAccessibilityData.of(context).reduceTransparency) {
      return null;
    }
    if (budget.effectiveQuality == GlassQuality.minimal) {
      return GlassQuality.minimal;
    }
    return ImageFilter.isShaderFilterSupported
        ? budget.effectiveQuality
        : GlassQuality.standard;
  }

  /// Whether [context] currently renders through Impeller's multi-pass shader pipeline.
  static bool isPremium(BuildContext context) =>
      qualityOf(context) == GlassQuality.premium;

  /// Canvas groups never request a shader. Navigation, transport and
  /// floating buttons all sample the same glass. Sheets are deeper.
  static LiquidGlassSettings material(
    Color base, {
    EchoGlassKind kind = EchoGlassKind.control,
    bool blurBackdrop = true,
    GlassQuality? quality,
    double visibility = 1.0,
  }) {
    final dark = base.computeLuminance() < .35;
    final sheet = kind == EchoGlassKind.sheet;
    final minimal = quality == GlassQuality.minimal;
    // Keep a hint of the artwork in controls. The colour directly underneath
    // the lens supplies the rest, especially over a two-tone player stage.
    final tint = sheet || base == Colors.black
        ? base
        : Color.lerp(
            dark ? EchoColors.nightSurface : EchoColors.daySurface,
            base,
            .22,
          )!;
    final alpha = minimal
        ? (sheet ? (dark ? .94 : .96) : (dark ? .86 : .92))
        : (sheet ? (dark ? .58 : .61) : (dark ? .44 : .58));
    return LiquidGlassSettings(
      visibility: visibility.clamp(0.0, 1.0),
      glassColor: tint.withValues(alpha: alpha),
      blur: minimal ? 0 : (sheet ? 30 : (blurBackdrop ? 16 : 0)),
      thickness: 14,
      lightIntensity: dark ? .43 : .65,
      refractiveIndex: 1.17,
      chromaticAberration: .006,
      saturation: 1.22,
      glowIntensity: minimal ? 0 : .26,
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

/// Supplies a tier-aware fade factor to descendant glass surfaces so Impeller
/// shader layers dissolve through [LiquidGlassSettings.visibility] instead of
/// an offscreen [Opacity] pass.
class EchoGlassOpacity extends InheritedWidget {
  const EchoGlassOpacity({
    super.key,
    required this.opacity,
    required super.child,
  });

  final double opacity;

  /// Returns the effective glass visibility factor in `[0, 1]`.
  static double of(BuildContext context) => maybeOf(context) ?? 1.0;

  /// Returns the inherited glass visibility factor, or `null` outside an
  /// [EchoGlassOpacity] scope.
  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EchoGlassOpacity>()?.opacity;

  @override
  bool updateShouldNotify(EchoGlassOpacity oldWidget) =>
      opacity != oldWidget.opacity;
}

/// Fades mixed glass/content subtrees without placing [EchoGlass] shader
/// layers inside a compositor [Opacity] layer on `GlassQuality.premium`.
class EchoGlassFade extends StatelessWidget {
  const EchoGlassFade({super.key, required this.opacity, this.child});

  final double opacity;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final resolved = opacity.clamp(0.0, 1.0).toDouble();
    if (!EchoGlass.isPremium(context)) {
      return Opacity(opacity: resolved, child: child);
    }
    final inherited = EchoGlassOpacity.of(context);
    return EchoGlassOpacity(
      opacity: (inherited * resolved).clamp(0.0, 1.0),
      child: child ?? const SizedBox.shrink(),
    );
  }
}

/// Fades non-glass siblings inside an [EchoGlassOpacity] scope without creating
/// an ancestor save layer above neighbouring glass widgets.
class EchoGlassContentOpacity extends StatelessWidget {
  const EchoGlassContentOpacity({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final opacity = EchoGlassOpacity.maybeOf(context);
    if (opacity == null) return child;
    return Opacity(opacity: opacity.clamp(0.0, 1.0), child: child);
  }
}

/// Propagates transition motion tokens to descendant glass layers so shader
/// geometry offsets repaint synchronously on the frame a parent layout moves.
class EchoGlassMotion extends InheritedWidget {
  const EchoGlassMotion({super.key, required this.token, required super.child});

  /// Changing motion token while transitioning, or `null` when settled.
  final Object? token;

  static Object? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EchoGlassMotion>()?.token;

  @override
  bool updateShouldNotify(EchoGlassMotion oldWidget) =>
      token != oldWidget.token;
}

/// Marks the enclosing glass repaint boundary dirty on frames where an
/// ancestor [EchoGlassMotion] token changes, avoiding 1-frame transform lag.
class EchoGlassMotionSync extends StatelessWidget {
  const EchoGlassMotionSync({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final token = EchoGlass.isPremium(context)
        ? EchoGlassMotion.of(context)
        : null;
    return _EchoGlassMotionSyncBox(token: token, child: child);
  }
}

class _EchoGlassMotionSyncBox extends SingleChildRenderObjectWidget {
  const _EchoGlassMotionSyncBox({required this.token, required super.child});

  final Object? token;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderEchoGlassMotionSync(token);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderEchoGlassMotionSync renderObject,
  ) {
    renderObject.token = token;
  }
}

class _RenderEchoGlassMotionSync extends RenderProxyBox {
  _RenderEchoGlassMotionSync(this._token);

  Object? _token;
  set token(Object? value) {
    if (_token == value) return;
    _token = value;
    markNeedsPaint();
  }
}

/// One band of adjacent, non-overlapping controls. Never span routes,
/// overlapping sheets, or a scrollable and its floating dock with one group.
class EchoGlassCluster extends StatelessWidget {
  const EchoGlassCluster({
    super.key,
    required this.child,
    this.enabled = true,
    this.blurBackdrop = true,
  });

  final Widget child;
  final bool enabled;

  /// Flat canvas and prefiltered artwork need no additional blur. Keep
  /// refraction, illumination, shadows and press interactions on both.
  final bool blurBackdrop;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final quality = EchoGlass.qualityOf(context);
    if (quality == null || _glassParent(context) != null) return child;
    final settings = EchoGlass.material(
      context.echoColors.surface,
      blurBackdrop: blurBackdrop,
      quality: quality,
      visibility: EchoGlassOpacity.of(context),
    );
    if (quality == GlassQuality.premium) {
      // The public layer installs LiquidGlassBlendGroup. Child controls with
      // useOwnLayer=false become LiquidGlass.grouped on Impeller.
      return GlassBackdropGroup(
        joinEnclosing: true,
        child: AdaptiveLiquidGlassLayer(
          quality: quality,
          settings: settings,
          blendAmount: 5,
          clipExpansion: const EdgeInsets.all(10),
          child: EchoGlassMotionSync(child: child),
        ),
      );
    }
    // The lightweight renderer doesn't participate in GlassBackdropGroup.
    // Supply one Flutter backdrop key and suppress its per-button blur.
    return BackdropGroup(
      child: InheritedLiquidGlass(
        settings: settings,
        quality: quality,
        isBlurProvidedByAncestor: true,
        child: child,
      ),
    );
  }
}

InheritedLiquidGlass? _glassParent(BuildContext context) =>
    context.dependOnInheritedWidgetOfExactType<InheritedLiquidGlass>();

// Standard clusters supply their own blur. Sheet descendants already have
// a blurred backdrop, and premium clusters do their sampling in the layer.
bool _needsSharedBlur(InheritedLiquidGlass? parent) =>
    parent != null &&
    !parent.avoidsRefraction &&
    parent.isBlurProvidedByAncestor &&
    parent.settings.blur > 0 &&
    parent.quality == GlassQuality.standard;

Widget _sharedBlur(InheritedLiquidGlass parent, Widget child) {
  final blur = parent.settings.blur;
  return BackdropFilter.grouped(
    filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
    child: child,
  );
}

/// An inert control retains the same lens and backdrop key as its neighbours.
Widget _staticGlass({
  required InheritedLiquidGlass? parent,
  required LiquidShape shape,
  required GlassQuality quality,
  required LiquidGlassSettings settings,
  required Widget child,
  bool allowElevation = true,
}) {
  final surface = AdaptiveGlass(
    shape: shape,
    quality: quality,
    settings: settings,
    useOwnLayer: parent == null,
    allowElevation: allowElevation,
    child: child,
  );
  if (!_needsSharedBlur(parent)) return surface;
  return ClipPath(
    clipper: ShapeBorderClipper(shape: shape),
    child: _sharedBlur(parent!, surface),
  );
}

/// Keep the grouped filter, lens and content inside the same LiquidStretch.
/// A transparent GlassButton supplies the moving clip and interactions when
/// we draw the standard lens ourselves. Premium keeps its native grouped lens.
Widget _glassButton({
  required InheritedLiquidGlass? parent,
  required LiquidShape shape,
  required GlassQuality quality,
  required LiquidGlassSettings settings,
  required VoidCallback onTap,
  required Widget child,
  double? diameter,
  bool embedded = false,
  bool autofocus = false,
}) {
  final shell = diameter == null;
  final staticGlass = quality == GlassQuality.minimal;
  final shared = !embedded && _needsSharedBlur(parent);
  final content = !embedded && parent == null
      ? EchoGlassMotionSync(child: child)
      : child;
  return GlassButton.custom(
    onTap: onTap,
    excludeFromSemantics: true,
    canRequestFocus: !shell,
    autofocus: autofocus,
    shape: shape,
    width: diameter,
    height: diameter,
    quality: quality,
    settings: settings,
    style: embedded || shared
        ? GlassButtonStyle.transparent
        : GlassButtonStyle.filled,
    useOwnLayer: !embedded && parent == null,
    interactionScale: staticGlass ? 1.0 : (shell ? 1.025 : 1.055),
    stretch: staticGlass ? 0.0 : (shell ? .16 : .36),
    child: shared
        ? _sharedBlur(
            parent!,
            AdaptiveGlass(
              shape: shape,
              quality: quality,
              settings: settings,
              useOwnLayer: false,
              isInteractive: true,
              child: content,
            ),
          )
        : content,
  );
}

/// A group shell owns the spring and specular highlight. Its descendants
/// retain their individual semantic actions, keyboard targets and haptics.
class EchoGlassSurface extends StatelessWidget {
  const EchoGlassSurface({
    super.key,
    required this.color,
    required this.radius,
    this.child = const SizedBox.expand(),
    this.kind = EchoGlassKind.control,
    this.clip = false,
    this.interactive = false,
  });

  final Color color;
  final double radius;
  final Widget child;
  final EchoGlassKind kind;
  final bool clip;
  final bool interactive;

  static void _groupTap() {}

  @override
  Widget build(BuildContext context) {
    final quality = EchoGlass.qualityOf(context);
    final corners = BorderRadius.circular(radius);
    final content = clip
        ? ClipRRect(borderRadius: corners, child: child)
        : child;
    if (quality == null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: corners,
          border: MediaQuery.highContrastOf(context)
              ? Border.all(color: context.echoColors.controlBoundary)
              : null,
        ),
        child: content,
      );
    }

    final sheet = kind == EchoGlassKind.sheet;
    final parent = sheet ? null : _glassParent(context);
    final shape = LiquidRoundedRectangle(borderRadius: radius);
    final tier = sheet && quality != GlassQuality.minimal
        ? GlassQuality.standard
        : quality;
    final settings = EchoGlass.material(
      color,
      kind: kind,
      blurBackdrop: parent?.settings.blur != 0,
      quality: tier,
      visibility: EchoGlassOpacity.of(context),
    );
    final face = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: EchoGlass.rim(color, radius),
      child: sheet
          ? InheritedLiquidGlass(
              settings: settings,
              quality: tier,
              isBlurProvidedByAncestor: true,
              avoidsRefraction: true,
              child: content,
            )
          : content,
    );

    // Like GlassButtonGroup.icons, a mixed group uses a single stretch
    // controller. It must not add another focus or screen-reader stop.
    if (interactive && !sheet && !MediaQuery.accessibleNavigationOf(context)) {
      return _glassButton(
        parent: parent,
        onTap: _groupTap,
        shape: shape,
        quality: tier,
        settings: settings,
        child: EchoSharedPressFeedback(child: face),
      );
    }
    final surface = _staticGlass(
      parent: parent,
      shape: shape,
      quality: tier,
      settings: settings,
      allowElevation: false,
      child: face,
    );
    if (parent != null) return surface;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: corners,
        boxShadow: [
          BoxShadow(
            color: const Color(
              0xff061623,
            ).withValues(alpha: color.computeLuminance() < .35 ? .20 : .085),
            blurRadius: 16,
            offset: const Offset(0, 4),
            spreadRadius: -4,
          ),
        ],
      ),
      child: surface,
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
    this.embedded = false,
    this.iconSize = 22,
    this.foreground,
    this.fill,
    this.emphasized = false,
    this.inCollection = false,
    this.selected = false,
    this.autofocus = false,
    this.iconBuilder,
    this.haptic,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;
  final bool embedded;
  final double iconSize;
  final Color? foreground;
  final Color? fill;
  final bool emphasized;

  /// Repeated, standalone artwork controls each sample a different image.
  /// Keep the live frost and spring without a full refraction pass per tile.
  final bool inCollection;
  final bool selected;
  final bool autofocus;
  final Widget Function(Icon icon)? iconBuilder;
  final EchoHaptic? haptic;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final quality = EchoGlass.qualityOf(context);
    final base = embedded ? fill ?? Colors.transparent : fill ?? colors.surface;
    final action = onPressed;
    final ink =
        foreground ??
        (action == null
            ? colors.onDisabled
            : selected
            ? colors.accent
            : colors.ink);
    final glyph = EchoIcon(icon, size: iconSize, color: ink);
    final content = iconBuilder?.call(glyph) ?? glyph;
    void invoke() {
      if (action == null) return;
      if (haptic != null) EchoHaptics.play(context, haptic!);
      action();
    }

    if (quality == null || MediaQuery.accessibleNavigationOf(context)) {
      return EchoPressable(
        semanticLabel: label,
        selected: selected,
        onPressed: action == null ? null : invoke,
        autofocus: autofocus,
        scaleOnPress: true,
        decoration: BoxDecoration(shape: BoxShape.circle, color: base),
        child: SizedBox.square(
          dimension: size,
          child: Center(child: content),
        ),
      );
    }
    final parent = _glassParent(context);
    final lensQuality =
        inCollection && parent == null && quality == GlassQuality.premium
        ? GlassQuality.standard
        : quality;
    final settings = EchoGlass.material(
      base,
      blurBackdrop: parent?.settings.blur != 0,
      quality: lensQuality,
      visibility: EchoGlassOpacity.of(context),
    );
    const shape = LiquidOval();
    Widget face = Center(child: content);
    // A premium blend group has one material. Paint the primary key's tint
    // inside its lens so it survives grouping without an extra backdrop.
    if (embedded || emphasized) {
      face = DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: emphasized
              ? colors.ink.withValues(
                  alpha: Theme.of(context).brightness == Brightness.dark
                      ? .14
                      : .09,
                )
              : base,
        ),
        child: face,
      );
    }
    if (!embedded) {
      face = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: EchoGlass.rim(base, size / 2),
        child: face,
      );
    }
    if (action != null) {
      face = _glassButton(
        parent: parent,
        shape: shape,
        diameter: size,
        embedded: embedded,
        quality: lensQuality,
        settings: settings,
        autofocus: autofocus,
        onTap: invoke,
        child: face,
      );
    } else if (!embedded) {
      face = _staticGlass(
        parent: parent,
        shape: shape,
        quality: lensQuality,
        settings: settings,
        child: face,
      );
    }
    return Semantics(
      container: true,
      label: label,
      button: true,
      enabled: action != null,
      focusable: action != null,
      selected: selected,
      excludeSemantics: true,
      onTap: action == null ? null : invoke,
      child: SizedBox.square(dimension: size, child: face),
    );
  }
}
