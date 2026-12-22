import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../echo_context.dart';
import '../echo_haptics.dart';
import '../tokens/echo_motion.dart';

/// Controls how [EchoPressable] exposes the semantics of its
/// [EchoPressable.child].
enum EchoPressableSemanticsMode {
  /// Exposes the pressable as one semantic node.
  ///
  /// When [EchoPressable.semanticLabel] is provided, descendant semantics are
  /// replaced by that label. This is the default for simple buttons and media
  /// rows, where announcing visible text a second time would be redundant.
  singleNode,

  /// Keeps semantic descendants as explicit nodes below the pressable.
  ///
  /// Use this for composite rows that contain independently actionable child
  /// controls. Descriptive content already covered by the parent label should
  /// be wrapped in [ExcludeSemantics] by the caller to avoid duplicate speech.
  explicitChildren,
}

/// The surrounding glass already tracks the pointer and stretches as one.
/// Individual actions keep their focus, hover, accessibility and haptics.
class EchoSharedPressFeedback extends InheritedWidget {
  const EchoSharedPressFeedback({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EchoSharedPressFeedback>() !=
      null;

  @override
  bool updateShouldNotify(EchoSharedPressFeedback oldWidget) => false;
}

/// Echo's shared interaction target.
///
/// Pointer, keyboard and assistive actions share one target. A long-press-only
/// control can also be activated from the keyboard.
class EchoPressable extends StatelessWidget {
  const EchoPressable({
    super.key,
    required this.child,
    this.onPressed,
    this.onLongPress,
    this.semanticLabel,
    this.minimumSize = const Size.square(48),
    this.feedbackAlignment,
    this.borderRadius,
    this.decoration,
    this.selected,
    this.toggled,
    this.semanticsMode = EchoPressableSemanticsMode.singleNode,
    this.enableHaptics = false,
    this.haptic = EchoHaptic.control,
    this.scaleOnPress = false,
    this.autofocus = false,
  }) : assert(
         semanticsMode != EchoPressableSemanticsMode.explicitChildren ||
             semanticLabel != null,
         'explicitChildren requires a semanticLabel for the parent node.',
       );

  final Widget child;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final Size minimumSize;

  /// Aligns a smaller visual surface inside the full hit target. When omitted,
  /// hover, focus and press feedback cover the whole target.
  final AlignmentGeometry? feedbackAlignment;
  final BorderRadius? borderRadius;

  /// Put an opaque control's fill here so feedback changes its background
  /// without painting over the artwork, label or glyph inside [child].
  final BoxDecoration? decoration;
  final bool? selected;
  final bool? toggled;
  final EchoPressableSemanticsMode semanticsMode;
  final bool enableHaptics;
  final EchoHaptic haptic;
  final bool scaleOnPress;
  final bool autofocus;

  static const Map<ShortcutActivator, Intent> _shortcuts =
      <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      };

  Widget _sizeTarget(Widget content) {
    Widget target = ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: minimumSize.width.isFinite ? minimumSize.width : 0,
        minHeight: minimumSize.height.isFinite ? minimumSize.height : 0,
      ),
      child: content,
    );
    if (!minimumSize.width.isFinite) {
      target = SizedBox(width: double.infinity, child: target);
    }
    if (!minimumSize.height.isFinite) {
      target = SizedBox(height: double.infinity, child: target);
    }
    return target;
  }

  @override
  Widget build(BuildContext context) {
    final interactive = onPressed != null || onLongPress != null;
    final shape = decoration?.shape ?? BoxShape.rectangle;
    final radius = shape == BoxShape.circle
        ? null
        : borderRadius ?? decoration?.borderRadius ?? context.echoRadii.control;
    final base =
        decoration?.copyWith(borderRadius: radius) ??
        BoxDecoration(borderRadius: radius);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (pressAlpha, hoverAlpha) = dark ? (.10, .06) : (.06, .04);
    final motion = context.echoMotion;
    final colors = context.echoColors;
    final interaction = context.echoInteraction;
    final hasExplicitChildren =
        semanticsMode == EchoPressableSemanticsMode.explicitChildren;
    final exposesControlRole = !hasExplicitChildren || interactive;
    final visuallyEnabled = interactive || hasExplicitChildren;
    final shared = EchoSharedPressFeedback.of(context);
    final animatePress = !shared && scaleOnPress && !context.echoReduceMotion;

    final alignment = feedbackAlignment;
    final surface = alignment == null ? _sizeTarget(child) : child;

    return Semantics(
      container: true,
      explicitChildNodes: hasExplicitChildren,
      excludeSemantics:
          semanticLabel != null &&
          semanticsMode == EchoPressableSemanticsMode.singleNode,
      button: exposesControlRole,
      enabled: interactive ? true : (exposesControlRole ? false : null),
      focusable: interactive,
      selected: selected,
      toggled: toggled,
      label: semanticLabel,
      onTap: onPressed == null ? null : () => _invoke(context, onPressed!),
      onLongPress: onLongPress == null
          ? null
          : () => _invoke(context, onLongPress!),
      child: Shortcuts(
        shortcuts: _shortcuts,
        child: Actions(
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (intent) {
                final action = onPressed ?? onLongPress;
                if (action != null) _invoke(context, action);
                return null;
              },
            ),
          },
          child: _EchoPressableTarget(
            canRequestFocus: interactive,
            animatePress: animatePress,
            autofocus: autofocus && interactive,
            onTap: onPressed == null
                ? null
                : () => _invoke(context, onPressed!),
            onLongPress: onLongPress == null
                ? null
                : () => _invoke(context, onLongPress!),
            builder: (showFocusHighlight, pressed, hovered) {
              var background = base;
              final showPress = pressed && !shared;
              if (showPress || hovered) {
                final tint = colors.ink.withValues(
                  alpha: showPress ? pressAlpha : hoverAlpha,
                );
                final fill = base.color;
                background = base.copyWith(
                  color: fill == null || fill.a == 0
                      ? tint
                      : Color.alphaBlend(tint, fill),
                );
              }

              // Keep both paint positions stable as the gesture changes.
              // Only keyboard focus needs to appear above the content.
              Widget feedback = DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: showFocusHighlight
                    ? BoxDecoration(
                        shape: shape,
                        borderRadius: radius,
                        border: Border.all(
                          color: colors.accent,
                          width: interaction.focusRingWidth,
                        ),
                      )
                    : const BoxDecoration(),
                child: DecoratedBox(decoration: background, child: surface),
              );
              if (animatePress) {
                feedback = AnimatedScale(
                  scale: pressed ? interaction.pressedScale : 1,
                  duration: pressed ? EchoMotion.pressIn : EchoMotion.pressOut,
                  curve: pressed ? motion.easeOut : EchoMotion.releaseCurve,
                  child: feedback,
                );
              }
              if (alignment != null) {
                feedback = _sizeTarget(
                  Align(
                    alignment: alignment,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: feedback,
                  ),
                );
              }
              return Opacity(
                opacity: visuallyEnabled ? 1 : 0.5,
                child: feedback,
              );
            },
          ),
        ),
      ),
    );
  }

  void _invoke(BuildContext context, VoidCallback action) {
    if (enableHaptics) EchoHaptics.play(context, haptic);
    action();
  }
}

class _EchoPressableTarget extends StatefulWidget {
  const _EchoPressableTarget({
    required this.canRequestFocus,
    required this.animatePress,
    required this.autofocus,
    required this.onTap,
    required this.onLongPress,
    required this.builder,
  });

  final bool canRequestFocus;
  final bool animatePress;
  final bool autofocus;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget Function(bool focused, bool pressed, bool hovered) builder;

  @override
  State<_EchoPressableTarget> createState() => _EchoPressableTargetState();
}

class _EchoPressableTargetState extends State<_EchoPressableTarget> {
  late final FocusNode _focusNode;
  late FocusHighlightMode _highlightMode;
  bool _hasPrimaryFocus = false;
  bool _pointerDown = false;
  bool _hovered = false;
  bool _listeningForHighlightMode = false;
  PointerDownEvent? _pressOrigin;
  Timer? _release;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: 'EchoPressable')
      ..addListener(_handleFocusNodeChange);
    _highlightMode = FocusManager.instance.highlightMode;
  }

  @override
  void dispose() {
    _release?.cancel();
    if (_listeningForHighlightMode) {
      FocusManager.instance.removeHighlightModeListener(
        _handleHighlightModeChange,
      );
    }
    _focusNode
      ..removeListener(_handleFocusNodeChange)
      ..dispose();
    super.dispose();
  }

  void _handleFocusNodeChange() {
    final hasPrimaryFocus = _focusNode.hasPrimaryFocus;
    if (_hasPrimaryFocus == hasPrimaryFocus) return;

    if (hasPrimaryFocus) {
      _highlightMode = FocusManager.instance.highlightMode;
      FocusManager.instance.addHighlightModeListener(
        _handleHighlightModeChange,
      );
      _listeningForHighlightMode = true;
    } else if (_listeningForHighlightMode) {
      FocusManager.instance.removeHighlightModeListener(
        _handleHighlightModeChange,
      );
      _listeningForHighlightMode = false;
    }

    setState(() => _hasPrimaryFocus = hasPrimaryFocus);
  }

  void _handleHighlightModeChange(FocusHighlightMode highlightMode) {
    if (_highlightMode == highlightMode) return;
    setState(() => _highlightMode = highlightMode);
  }

  void _showPress(bool down) {
    if (_pointerDown != down) setState(() => _pointerDown = down);
  }

  // Observe, never join, the gesture arena. Even a very short tap gets a
  // visible compression, without delaying the action or stealing scroll.
  void _touch(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch || _pressOrigin != null) return;
    _release?.cancel();
    _pressOrigin = event;
    _showPress(true);
  }

  void _releaseTouch(PointerEvent event) {
    final origin = _pressOrigin;
    if (origin != null && origin.pointer != event.pointer) return;
    // Pushing a sheet can cancel an accepted long press without sending
    // onLongPressEnd, including on rows that do not animate their scale.
    if (event is PointerCancelEvent) {
      _release?.cancel();
      _pressOrigin = null;
      _showPress(false);
      return;
    }
    if (origin == null) return;
    if (event is PointerMoveEvent &&
        (event.position - origin.position).distance < kTouchSlop) {
      return;
    }
    _pressOrigin = null;
    final remaining = EchoMotion.pressIn - (event.timeStamp - origin.timeStamp);
    if (event is PointerUpEvent && remaining > Duration.zero) {
      _release = Timer(remaining, () => _showPress(false));
    } else {
      _showPress(false);
    }
  }

  @override
  void didUpdateWidget(_EchoPressableTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.canRequestFocus ||
        oldWidget.animatePress != widget.animatePress) {
      _release?.cancel();
      _pressOrigin = null;
      _pointerDown = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.canRequestFocus;
    return Focus(
      focusNode: _focusNode,
      canRequestFocus: enabled,
      autofocus: widget.autofocus,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: widget.onTap,
          onTapDown: enabled
              ? (event) {
                  if (!widget.animatePress ||
                      event.kind != PointerDeviceKind.touch) {
                    _showPress(true);
                  }
                }
              : null,
          onTapUp: enabled
              ? (event) {
                  if (!widget.animatePress ||
                      event.kind != PointerDeviceKind.touch) {
                    _showPress(false);
                  }
                }
              : null,
          onTapCancel: enabled ? () => _showPress(false) : null,
          onLongPress: widget.onLongPress,
          onLongPressStart: widget.onLongPress == null
              ? null
              : (_) => _showPress(true),
          onLongPressEnd: widget.onLongPress == null
              ? null
              : (_) => _showPress(false),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: enabled && widget.animatePress ? _touch : null,
            onPointerMove: widget.animatePress ? _releaseTouch : null,
            onPointerUp: widget.animatePress ? _releaseTouch : null,
            onPointerCancel: enabled ? _releaseTouch : null,
            child: widget.builder(
              _hasPrimaryFocus &&
                  _highlightMode == FocusHighlightMode.traditional,
              enabled && _pointerDown,
              enabled && _hovered,
            ),
          ),
        ),
      ),
    );
  }
}
