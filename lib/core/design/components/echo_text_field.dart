import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_icons.dart';
import '../echo_context.dart';
import 'echo_button.dart';
import 'echo_glass.dart';
import 'echo_surface.dart';

class EchoTextField extends StatefulWidget {
  const EchoTextField({
    super.key,
    required this.controller,
    required this.label,
    this.focusNode,
    this.hintText,
    this.helperText,
    this.leadingIcon,
    this.isSearch = false,
    this.trailing,
    this.enabled = true,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.keyboardType,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.maxLines = 1,
    this.minLines,
    this.autofocus = false,
    this.deferEditor = false,
    this.autofillHints,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.onSaved,
    this.validator,
    this.autovalidateMode = AutovalidateMode.disabled,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String label;
  final String? hintText;
  final String? helperText;
  final IconData? leadingIcon;
  final bool isSearch;
  final Widget? trailing;
  final bool enabled;
  final bool obscureText;
  final bool autocorrect;
  final bool enableSuggestions;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final int? maxLines;
  final int? minLines;
  final bool autofocus;

  /// Keep the text and field geometry visible during a page entrance while
  /// postponing the native editing, selection and IME machinery.
  final bool deferEditor;
  final Iterable<String>? autofillHints;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final FormFieldSetter<String>? onSaved;
  final FormFieldValidator<String>? validator;
  final AutovalidateMode autovalidateMode;

  @override
  State<EchoTextField> createState() => _EchoTextFieldState();
}

class _EchoTextFieldState extends State<EchoTextField> {
  final GlobalKey<FormFieldState<String>> _fieldKey =
      GlobalKey<FormFieldState<String>>();
  FocusNode? _ownedFocusNode;
  late String _resetValue;
  bool _editorActivated = false;
  bool _pendingAutoFocus = false;

  FocusNode get _focusNode => widget.focusNode ?? _ownedFocusNode!;

  void _activateEditor({bool requestFocus = false}) {
    if (!widget.enabled) return;
    if (_editorActivated && !requestFocus) return;
    setState(() {
      _editorActivated = true;
      if (requestFocus) _pendingAutoFocus = true;
    });
    if (requestFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pendingAutoFocus = false;
        if (widget.enabled && !_focusNode.hasFocus) {
          _focusNode.requestFocus();
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _resetValue = widget.controller.text;
    if (widget.focusNode == null) _ownedFocusNode = FocusNode();
    widget.controller.addListener(_syncFormValue);
  }

  @override
  void didUpdateWidget(covariant EchoTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.deferEditor && widget.deferEditor) {
      _editorActivated = false;
    } else if (oldWidget.deferEditor && !widget.deferEditor) {
      _pendingAutoFocus = false;
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncFormValue);
      _resetValue = widget.controller.text;
      widget.controller.addListener(_syncFormValue);
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncFormValue());
    }
    if (oldWidget.focusNode != widget.focusNode) {
      if (oldWidget.focusNode == null) {
        _ownedFocusNode?.dispose();
        _ownedFocusNode = null;
      }
      if (widget.focusNode == null) _ownedFocusNode = FocusNode();
    }
    if (oldWidget.enabled && !widget.enabled) _focusNode.unfocus();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncFormValue);
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _syncFormValue() {
    final field = _fieldKey.currentState;
    if (field != null && field.value != widget.controller.text) {
      field.didChange(widget.controller.text);
    }
  }

  void _resetController() {
    final resetValue = TextEditingValue(text: _resetValue);
    if (widget.controller.value != resetValue) {
      widget.controller.value = resetValue;
    }
    widget.onChanged?.call(_resetValue);
  }

  @override
  Widget build(BuildContext context) {
    return FormField<String>(
      key: _fieldKey,
      initialValue: widget.controller.text,
      enabled: widget.enabled,
      validator: widget.validator,
      onSaved: widget.onSaved,
      onReset: _resetController,
      autovalidateMode: widget.autovalidateMode,
      builder: (field) => _buildField(context, field),
    );
  }

  Widget _buildField(BuildContext context, FormFieldState<String> field) {
    final colors = context.echoColors;
    final typography = context.echoTypography;
    final spacing = context.echoSpacing;
    final search = widget.isSearch;
    final highContrast = MediaQuery.highContrastOf(context);
    final hint = widget.hintText ?? (search ? widget.label : null);
    final radius = search
        ? BorderRadius.circular(context.echoInteraction.inputHeight / 2)
        : context.echoRadii.control;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (!search) ...[
          ExcludeSemantics(
            child: Text(
              widget.label,
              style: typography.label.copyWith(
                color: widget.enabled ? colors.ink : colors.onDisabled,
              ),
            ),
          ),
          SizedBox(height: spacing.xs),
        ],
        ListenableBuilder(
          listenable: _focusNode,
          builder: (context, child) {
            final focused = _focusNode.hasFocus;
            final hasError = field.errorText != null;
            final preview =
                widget.deferEditor &&
                !_editorActivated &&
                !widget.obscureText &&
                !widget.autofocus &&
                widget.maxLines == 1 &&
                !focused;
            final textStyle = typography.body.copyWith(
              color: widget.enabled ? colors.ink : colors.onDisabled,
            );
            final borderColor = hasError
                ? colors.error
                : highContrast
                ? colors.controlBoundary
                : focused
                ? (search ? colors.ink.withValues(alpha: .26) : colors.accent)
                : Colors.transparent;
            final background = widget.enabled
                ? colors.raised
                : Color.alphaBlend(
                    colors.canvas.withValues(alpha: 0.2),
                    colors.raised,
                  );

            final editor = MouseRegion(
              cursor: widget.enabled
                  ? SystemMouseCursors.text
                  : SystemMouseCursors.basic,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.enabled
                    ? () => preview
                          ? _activateEditor(requestFocus: true)
                          : _focusNode.requestFocus()
                    : null,
                excludeFromSemantics: true,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: context.echoInteraction.inputHeight,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: search ? Colors.transparent : background,
                      borderRadius: radius,
                    ),
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border: Border.all(
                          color: borderColor,
                          width:
                              hasError || highContrast || (focused && !search)
                              ? 2
                              : 1,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(1),
                        child: Focus(
                          focusNode: preview ? _focusNode : null,
                          canRequestFocus: widget.enabled,
                          descendantsAreFocusable: !preview && widget.enabled,
                          onFocusChange: preview
                              ? (hasFocus) {
                                  if (hasFocus) {
                                    _activateEditor(requestFocus: true);
                                  }
                                }
                              : null,
                          child: Row(
                            crossAxisAlignment: widget.maxLines == 1
                                ? CrossAxisAlignment.center
                                : CrossAxisAlignment.start,
                            children: <Widget>[
                              if (widget.leadingIcon != null) ...<Widget>[
                                Padding(
                                  padding: EdgeInsetsDirectional.only(
                                    start: search ? spacing.md : spacing.sm,
                                    top: widget.maxLines == 1 ? 0 : spacing.sm,
                                  ),
                                  child: ExcludeSemantics(
                                    child: Icon(
                                      widget.leadingIcon,
                                      size: 20,
                                      color: focused
                                          ? colors.ink
                                          : colors.muted,
                                    ),
                                  ),
                                ),
                                SizedBox(width: spacing.xs),
                              ] else
                                SizedBox(width: spacing.md),
                              Expanded(
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    vertical: spacing.sm,
                                  ),
                                  child: Semantics(
                                    textField: true,
                                    enabled: widget.enabled,
                                    readOnly: !widget.enabled,
                                    obscured: widget.obscureText,
                                    label: widget.label,
                                    child: DefaultSelectionStyle(
                                      cursorColor: colors.accent,
                                      selectionColor: colors.accent.withValues(
                                        alpha: 0.24,
                                      ),
                                      child:
                                          ValueListenableBuilder<
                                            TextEditingValue
                                          >(
                                            valueListenable: widget.controller,
                                            // 仅借用 Flutter 的原生文本选择、菜单和手势；
                                            // Echo 的可见轮廓仍由外层组件完整控制。
                                            child: preview
                                                ? null
                                                : TextField(
                                                    controller:
                                                        widget.controller,
                                                    focusNode: _focusNode,
                                                    decoration: null,
                                                    contextMenuBuilder:
                                                        buildEchoEditingMenu,
                                                    style: textStyle,
                                                    cursorColor: colors.accent,
                                                    keyboardType:
                                                        widget.keyboardType,
                                                    textInputAction:
                                                        widget.textInputAction,
                                                    textCapitalization: widget
                                                        .textCapitalization,
                                                    maxLines: widget.maxLines,
                                                    minLines: widget.minLines,
                                                    autofocus:
                                                        widget.autofocus ||
                                                        _pendingAutoFocus,
                                                    enabled: widget.enabled,
                                                    readOnly: !widget.enabled,
                                                    showCursor: widget.enabled
                                                        ? null
                                                        : false,
                                                    obscureText:
                                                        widget.obscureText,
                                                    autocorrect:
                                                        widget.autocorrect,
                                                    enableSuggestions: widget
                                                        .enableSuggestions,
                                                    enableInteractiveSelection:
                                                        widget.enabled,
                                                    autofillHints:
                                                        widget.autofillHints,
                                                    inputFormatters:
                                                        widget.inputFormatters,
                                                    onChanged: widget.onChanged,
                                                    onSubmitted:
                                                        widget.onSubmitted,
                                                    keyboardAppearance:
                                                        MediaQuery.platformBrightnessOf(
                                                          context,
                                                        ),
                                                  ),
                                            builder: (context, value, editor) {
                                              return Stack(
                                                alignment: AlignmentDirectional
                                                    .centerStart,
                                                children: <Widget>[
                                                  if (value.text.isEmpty &&
                                                      hint != null)
                                                    IgnorePointer(
                                                      child: Text(
                                                        hint,
                                                        maxLines:
                                                            widget.maxLines,
                                                        overflow:
                                                            widget.maxLines == 1
                                                            ? TextOverflow
                                                                  .ellipsis
                                                            : null,
                                                        style: typography.body
                                                            .copyWith(
                                                              color:
                                                                  colors.muted,
                                                            ),
                                                      ),
                                                    ),
                                                  editor ??
                                                      Text(
                                                        value.text,
                                                        style: textStyle,
                                                        maxLines: 1,
                                                        softWrap: false,
                                                        overflow:
                                                            TextOverflow.clip,
                                                      ),
                                                ],
                                              );
                                            },
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                              if (widget.trailing != null) ...<Widget>[
                                SizedBox(width: spacing.xs),
                                widget.trailing!,
                              ] else
                                SizedBox(width: spacing.md),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            if (!search) return editor;
            return EchoGlassSurface(
              color: widget.enabled ? colors.surface : background,
              radius: radius.topLeft.x,
              child: editor,
            );
          },
        ),
        if (field.errorText != null) ...<Widget>[
          SizedBox(height: spacing.xs),
          Semantics(
            liveRegion: true,
            label: '错误：${field.errorText}',
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(AppIcons.error, size: 16, color: colors.error),
                SizedBox(width: spacing.xxs),
                Expanded(
                  child: Text(
                    field.errorText!,
                    style: typography.metadata.copyWith(color: colors.error),
                  ),
                ),
              ],
            ),
          ),
        ] else if (widget.helperText != null) ...<Widget>[
          SizedBox(height: spacing.xs),
          Text(
            widget.helperText!,
            style: typography.metadata.copyWith(color: colors.muted),
          ),
        ],
      ],
    );
  }
}

/// Preserve the platform's menu actions and its native menu where available.
Widget buildEchoEditingMenu(BuildContext context, EditableTextState editor) {
  if (SystemContextMenu.isSupportedByField(editor)) {
    return SystemContextMenu.editableText(editableTextState: editor);
  }
  final items = editor.contextMenuButtonItems;
  if (items.isEmpty) return const SizedBox.shrink();
  final anchors = editor.contextMenuAnchors;
  final safe = MediaQuery.paddingOf(context);
  final gap = context.echoSpacing.xs;
  final insets = EdgeInsets.fromLTRB(
    safe.left + gap,
    safe.top + gap,
    safe.right + gap,
    MediaQuery.viewInsetsOf(context).bottom + safe.bottom + gap,
  );
  final origin = Offset(insets.left, insets.top);
  return Padding(
    padding: insets,
    child: CustomSingleChildLayout(
      delegate: TextSelectionToolbarLayoutDelegate(
        anchorAbove: anchors.primaryAnchor - origin - Offset(0, gap),
        anchorBelow:
            (anchors.secondaryAnchor ?? anchors.primaryAnchor) -
            origin +
            Offset(0, gap),
      ),
      child: EchoSurface(
        level: EchoSurfaceLevel.floating,
        child: Wrap(
          children: [
            for (final item in items)
              EchoButton.ghost(
                label: AdaptiveTextSelectionToolbar.getButtonLabel(
                  context,
                  item,
                ),
                onPressed: item.onPressed,
              ),
          ],
        ),
      ),
    ),
  );
}
