import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../echo_context.dart';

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
    this.selected,
    this.toggled,
    this.semanticsMode = EchoPressableSemanticsMode.singleNode,
    this.enableHaptics = false,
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
  final bool? selected;
  final bool? toggled;
  final EchoPressableSemanticsMode semanticsMode;
  final bool enableHaptics;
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
    final radius = borderRadius ?? context.echoRadii.control;
    final motion = context.echoMotion;
    final colors = context.echoColors;
    final interaction = context.echoInteraction;
    final hasExplicitChildren =
        semanticsMode == EchoPressableSemanticsMode.explicitChildren;
    final exposesControlRole = !hasExplicitChildren || interactive;
    final visuallyEnabled = interactive || hasExplicitChildren;
    final scaleDuration = scaleOnPress
        ? motion.resolve(context, motion.feedback)
        : Duration.zero;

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
      onTap: onPressed,
      onLongPress: onLongPress,
      child: Shortcuts(
        shortcuts: _shortcuts,
        child: Actions(
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (intent) {
                final action = onPressed ?? onLongPress;
                if (action != null) _invoke(action);
                return null;
              },
            ),
          },
          child: _EchoPressableTarget(
            canRequestFocus: interactive,
            autofocus: autofocus && interactive,
            onTap: onPressed == null ? null : () => _invoke(onPressed!),
            onLongPress: onLongPress == null
                ? null
                : () => _invoke(onLongPress!),
            builder: (showFocusHighlight, pressed, hovered) {
              final focusColor = showFocusHighlight
                  ? colors.accent
                  : Colors.transparent;

              Widget feedback = DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  color: colors.accent.withValues(
                    alpha: pressed
                        ? 0.14
                        : hovered
                        ? 0.08
                        : 0,
                  ),
                  borderRadius: radius,
                  border: Border.all(
                    color: focusColor,
                    width: interaction.focusRingWidth,
                  ),
                ),
                child: surface,
              );
              if (scaleDuration != Duration.zero) {
                feedback = AnimatedScale(
                  scale: pressed ? interaction.pressedScale : 1,
                  duration: scaleDuration,
                  curve: motion.easeOut,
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

  void _invoke(VoidCallback action) {
    if (enableHaptics) HapticFeedback.selectionClick();
    action();
  }
}

class _EchoPressableTarget extends StatefulWidget {
  const _EchoPressableTarget({
    required this.canRequestFocus,
    required this.autofocus,
    required this.onTap,
    required this.onLongPress,
    required this.builder,
  });

  final bool canRequestFocus;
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

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: 'EchoPressable')
      ..addListener(_handleFocusNodeChange);
    _highlightMode = FocusManager.instance.highlightMode;
  }

  @override
  void dispose() {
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

  @override
  void didUpdateWidget(_EchoPressableTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.canRequestFocus) _pointerDown = false;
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
          onTapDown: enabled ? (_) => _showPress(true) : null,
          onTapUp: enabled ? (_) => _showPress(false) : null,
          onTapCancel: enabled ? () => _showPress(false) : null,
          onLongPress: widget.onLongPress,
          onLongPressStart: widget.onLongPress == null
              ? null
              : (_) => _showPress(true),
          onLongPressEnd: widget.onLongPress == null
              ? null
              : (_) => _showPress(false),
          child: widget.builder(
            _hasPrimaryFocus &&
                _highlightMode == FocusHighlightMode.traditional,
            enabled && _pointerDown,
            enabled && _hovered,
          ),
        ),
      ),
    );
  }
}
