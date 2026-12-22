import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/echo_design.dart';

const double libraryCollectionMaxWidth = 1400;
const double _target = 48;
const double _gutter = _target + 16;

bool libraryHasIndexGutter(double availableWidth) =>
    availableWidth.isFinite &&
    availableWidth >= libraryCollectionMaxWidth + 2 * _gutter;

Future<String?> showLibraryLetterPicker(
  BuildContext context,
  List<String> tags, {
  String? currentTag,
}) {
  return showEchoBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    maxWidth: 480,
    barrierColor: context.echoColors.scrim.withValues(alpha: 0.40),
    builder: (context) {
      final spacing = context.echoSpacing;
      return EchoBottomSheet(
        title: '选择首字母',
        compactHeader: true,
        constrainToAvailableHeight: true,
        padding: EdgeInsets.fromLTRB(spacing.md, 0, spacing.md, spacing.md),
        child: SingleChildScrollView(
          child: _LetterPickerGrid(tags: tags, currentTag: currentTag),
        ),
      );
    },
  );
}

class _LetterPickerGrid extends StatelessWidget {
  const _LetterPickerGrid({required this.tags, this.currentTag});

  final List<String> tags;
  final String? currentTag;

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) return const SizedBox.shrink();
    final style = context.echoTypography.title;
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    final markerSize = math.max(36.0, lineHeight + spacing.sm);
    final cellHeight = math.max(
      context.echoInteraction.minimumTouchTarget,
      markerSize + spacing.xs,
    );
    final rule = BorderSide(color: colors.divider, width: 0);

    Widget letterCell(String tag) {
      final selected = tag == currentTag;
      return EchoPressable(
        semanticLabel: '跳到 $tag',
        selected: selected,
        onPressed: () => Navigator.of(context).pop(tag),
        child: SizedBox(
          height: cellHeight,
          child: Center(
            child: Container(
              width: markerSize,
              height: markerSize,
              alignment: Alignment.center,
              decoration: selected
                  ? BoxDecoration(color: colors.accent, shape: BoxShape.circle)
                  : null,
              child: Text(
                tag,
                style: style.copyWith(
                  color: selected ? colors.onAccent : colors.ink,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final capacity = (constraints.maxWidth / cellHeight).floor().clamp(
          1,
          7,
        );
        final rowCount = (tags.length / capacity).ceil();
        final columns = (tags.length / rowCount).ceil();
        return Table(
          border: TableBorder(top: rule, horizontalInside: rule),
          children: [
            for (var start = 0; start < tags.length; start += columns)
              TableRow(
                children: [
                  for (var index = start; index < start + columns; index++)
                    index < tags.length
                        ? letterCell(tags[index])
                        : const SizedBox.shrink(),
                ],
              ),
          ],
        );
      },
    );
  }
}

enum LibraryAlphabetIndexMode { floating, external }

/// Keeps the list mounted while only the edge control follows scrolling.
class LibraryAlphabetIndex extends StatefulWidget {
  const LibraryAlphabetIndex({
    super.key,
    required this.tags,
    required this.currentTag,
    required this.onJump,
    required this.mode,
    required this.child,
  });

  final List<String> tags;
  final ValueListenable<String> currentTag;
  final ValueChanged<String> onJump;
  final LibraryAlphabetIndexMode mode;
  final Widget child;

  @override
  State<LibraryAlphabetIndex> createState() => _LibraryAlphabetIndexState();
}

class _LibraryAlphabetIndexState extends State<LibraryAlphabetIndex> {
  Timer? _linger;
  bool _visible = false;
  bool _focused = false;
  String? _dragTag;

  bool get _external => widget.mode == LibraryAlphabetIndexMode.external;

  void _show() {
    _linger?.cancel();
    if (!_visible) setState(() => _visible = true);
  }

  void _scheduleHide() {
    _linger?.cancel();
    _linger = Timer(const Duration(milliseconds: 1200), () {
      if (mounted && _visible) setState(() => _visible = false);
    });
  }

  bool _onScroll(ScrollNotification n) {
    if (!_external && n.metrics.axis == Axis.vertical && _dragTag == null) {
      if (n is ScrollStartNotification || n is ScrollUpdateNotification) {
        _show();
      } else if (n is ScrollEndNotification) {
        _scheduleHide();
      }
    }
    return false;
  }

  Future<void> _pick() async {
    final tag = await showLibraryLetterPicker(
      context,
      widget.tags,
      currentTag: widget.currentTag.value,
    );
    if (mounted && tag != null && widget.tags.contains(tag)) widget.onJump(tag);
  }

  String _tagAt(double y, double trackHeight) {
    final index = (y / trackHeight * widget.tags.length).floor();
    return widget.tags[index.clamp(0, widget.tags.length - 1)];
  }

  void _startDrag(String current) {
    _linger?.cancel();
    setState(() => _dragTag = current);
  }

  void _move(String tag) {
    if (tag == _dragTag) return;
    EchoHaptics.play(context, EchoHaptic.selection);
    setState(() => _dragTag = tag);
    widget.onJump(tag);
  }

  void _endDrag() {
    if (_dragTag == null) return;
    setState(() => _dragTag = null);
    if (!_external) _scheduleHide();
  }

  @override
  void dispose() {
    _linger?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tags.length < 2) return widget.child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final freeHeight =
            constraints.maxHeight - context.echoShellBottomObstruction;
        if (freeHeight <= 0) return widget.child;
        // Leave half a target at each end so the collapsed thumb is never clipped.
        final trackHeight = math.min(
          widget.tags.length * 20.0,
          math.max(1.0, freeHeight - _target),
        );
        final boxHeight = math.min(freeHeight, trackHeight + _target);
        final gutterEnd =
            (constraints.maxWidth - libraryCollectionMaxWidth) / 2 -
            _target -
            8;
        return NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              PositionedDirectional(
                end: _external ? math.max(0, gutterEnd) : 0,
                top: (freeHeight - boxHeight) / 2,
                height: boxHeight,
                width: _target,
                child: ValueListenableBuilder<String>(
                  valueListenable: widget.currentTag,
                  builder: (_, current, _) =>
                      _buildControl(context, current, trackHeight, boxHeight),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildControl(
    BuildContext context,
    String visibleTag,
    double trackHeight,
    double boxHeight,
  ) {
    final tags = widget.tags;
    final current = tags.contains(_dragTag)
        ? _dragTag!
        : tags.contains(visibleTag)
        ? visibleTag
        : tags.first;
    final expanded = _external || _dragTag != null;
    final shown = expanded || _visible || _focused;
    final top = (boxHeight - trackHeight) / 2;
    final step = trackHeight / tags.length;
    final thumbSize = math.min(_target, boxHeight);
    final thumbTop =
        (top + (tags.indexOf(current) + 0.5) * step - thumbSize / 2).clamp(
          0.0,
          boxHeight - thumbSize,
        );
    String at(Offset position) => _tagAt(position.dy - top, trackHeight);
    return Semantics(
      container: true,
      button: true,
      label: '按字母跳转',
      value: current,
      onTap: _pick,
      child: Focus(
        onFocusChange: (value) => setState(() => _focused = value),
        onKeyEvent: (_, event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            _pick();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: ExcludeSemantics(
          child: IgnorePointer(
            ignoring: !shown,
            child: AnimatedOpacity(
              duration: context.echoMotion.resolve(
                context,
                context.echoMotion.feedback,
              ),
              opacity: shown ? 1 : 0,
              child: GestureDetector(
                behavior: HitTestBehavior.deferToChild,
                onTapUp: (d) {
                  if (_external) {
                    widget.onJump(at(d.localPosition));
                  } else {
                    _pick();
                  }
                },
                onLongPressStart: (d) {
                  _startDrag(current);
                  if (_external) _move(at(d.localPosition));
                },
                onLongPressMoveUpdate: (d) => _move(at(d.localPosition)),
                onLongPressEnd: (_) => _endDrag(),
                onLongPressCancel: _endDrag,
                onVerticalDragStart: (d) {
                  _startDrag(current);
                  _move(at(d.localPosition));
                },
                onVerticalDragUpdate: (d) => _move(at(d.localPosition)),
                onVerticalDragEnd: (_) => _endDrag(),
                onVerticalDragCancel: _endDrag,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (expanded)
                      Positioned(
                        top: top,
                        left: 0,
                        right: 0,
                        height: trackHeight,
                        child: _LetterRail(
                          tags: tags,
                          current: current,
                          height: trackHeight,
                          focused: _focused,
                        ),
                      )
                    else
                      Positioned(
                        top: thumbTop,
                        left: 0,
                        right: 0,
                        height: thumbSize,
                        child: ColoredBox(
                          color: Colors.transparent,
                          child: Center(
                            child: Container(
                              key: const ValueKey('library-index-thumb'),
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: context.echoColors.surface,
                                border: Border.all(
                                  color: _focused
                                      ? context.echoColors.accent
                                      : context.echoColors.divider,
                                ),
                                borderRadius: context.echoRadii.pill,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  current,
                                  style: context.echoTypography.label,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_dragTag != null)
                      PositionedDirectional(
                        top: thumbTop,
                        end: _target + context.echoSpacing.xs,
                        width: thumbSize,
                        height: thumbSize,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: context.echoColors.accent,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  current,
                                  style: context.echoTypography.headline
                                      .copyWith(
                                        color: context.echoColors.onAccent,
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LetterRail extends StatelessWidget {
  const _LetterRail({
    required this.tags,
    required this.current,
    required this.height,
    required this.focused,
  });
  final List<String> tags;
  final String current;
  final double height;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final step = height / tags.length;
    final stride = math.max(1, (16 / step).ceil());
    final active = tags.indexOf(current);
    final labelHeight = math.min(height, step * stride);
    return ColoredBox(
      color: Colors.transparent,
      child: Center(
        child: Container(
          key: const ValueKey('library-index-rail'),
          width: 32,
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border.all(color: focused ? colors.accent : colors.divider),
            borderRadius: context.echoRadii.pill,
          ),
          child: Stack(
            children: [
              for (var i = 0; i < tags.length; i++)
                if (i == active ||
                    ((i % stride == 0 || i == tags.length - 1) &&
                        (i - active).abs() >= stride))
                  Positioned(
                    left: 1,
                    right: 1,
                    height: labelHeight,
                    top: ((i + 0.5) * step - labelHeight / 2).clamp(
                      0.0,
                      height - labelHeight,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: i == active ? colors.accent : Colors.transparent,
                        borderRadius: context.echoRadii.pill,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          tags[i],
                          style: context.echoTypography.label.copyWith(
                            color: i == active ? colors.onAccent : colors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
