import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../providers/palette_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/song_list_item.dart';
import '../../library/widgets/add_to_playlist_sheet.dart';
import 'song_options_sheet.dart';
import 'player_palette_transition.dart';

Future<void> showPlayQueueSheet({
  required BuildContext context,
  bool useRootNavigator = true,
}) {
  // Start at the navigator so this modal owns its panel colours and does
  // not capture the stage's media tokens when the system theme changes.
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return showEchoBottomSheet<void>(
    context: navigator.context,
    diagnosticName: 'play_queue',
    isScrollControlled: true,
    builder: (_) => const PlayQueueSheet(),
  );
}

/// Playback queue bound to the production player provider.
class PlayQueueSheet extends ConsumerStatefulWidget {
  const PlayQueueSheet({super.key});

  @override
  ConsumerState<PlayQueueSheet> createState() => _PlayQueueSheetState();
}

class _PlayQueueSheetState extends ConsumerState<PlayQueueSheet> {
  Timer? _undoTimer;
  VoidCallback? _undo;

  @override
  void dispose() {
    _undoTimer?.cancel();
    super.dispose();
  }

  void _remove(int index) {
    if (!mounted) return;
    final undo = ref
        .read(playerProvider.notifier)
        .removeQueueItemWithUndo(index);
    _undoTimer?.cancel();
    setState(() => _undo = undo);
    _undoTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _undo = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final queueSnapshot = ref.watch(
      playerProvider.select(
        (state) => (
          currentSong: state.currentSong,
          queue: state.queue,
          currentIndex: state.currentIndex,
          isPlaying: state.isPlaying,
          sourceLabel: state.sourceLabel,
          restoreLabel: state.restoreLabel,
          isPreviewSession: state.isPreviewSession,
          stopAfterQueue: state.stopAfterQueue,
          shuffleEnabled: state.shuffleEnabled,
          loopMode: state.loopMode,
        ),
      ),
    );
    final visuals = ref.watch(
      themedPlayerVisualsProvider(Theme.of(context).brightness),
    );
    final playerState = PlayerState(
      currentSong: queueSnapshot.currentSong,
      queue: queueSnapshot.queue,
      currentIndex: queueSnapshot.currentIndex,
      isPlaying: queueSnapshot.isPlaying,
      sourceLabel: queueSnapshot.sourceLabel,
      restoreLabel: queueSnapshot.restoreLabel,
      isPreviewSession: queueSnapshot.isPreviewSession,
      stopAfterQueue: queueSnapshot.stopAfterQueue,
      shuffleEnabled: queueSnapshot.shuffleEnabled,
      loopMode: queueSnapshot.loopMode,
    );

    return PlayQueueSheetView(
      playerState: playerState,
      mediaVisuals: visuals,
      onSelect: ref.read(playerProvider.notifier).skipToQueueItem,
      onReorder: ref.read(playerProvider.notifier).moveQueueItem,
      onRemove: _remove,
      onRestore: ref.read(playerProvider.notifier).restorePreviousQueue,
      onStopAfterQueue: ref.read(playerProvider.notifier).setStopAfterQueue,
      onModeChanged: (mode) =>
          unawaited(ref.read(playerProvider.notifier).setPlaybackMode(mode)),
      onSave: () =>
          showAddToPlaylistSheet(context: context, songs: queueSnapshot.queue),
      onUndo: _undo == null
          ? null
          : () {
              _undoTimer?.cancel();
              _undo?.call();
              setState(() => _undo = null);
            },
      onClear: () async {
        await ref.read(playerProvider.notifier).clearQueue();
        if (context.mounted) Navigator.of(context).pop();
      },
      onOpenSongActions: (rowContext, index, song) {
        return showSongOptionsSheet(
          context: rowContext,
          song: song,
          mediaVisuals: visuals,
          extraActions: <SongOptionsExtraAction>[
            SongOptionsExtraAction(
              icon: AppIcons.removeCircle,
              title: '从队列移除',
              isDestructive: true,
              onPressed: () {
                if (!mounted) return;
                final queue = ref.read(playerProvider).queue;
                if (index < queue.length && queue[index].id == song.id) {
                  _remove(index);
                }
              },
            ),
          ],
        );
      },
    );
  }
}

typedef QueueSongAction =
    Future<void> Function(BuildContext context, int index, Song song);

/// Provider-free queue surface for deterministic gesture and a11y tests.
@visibleForTesting
class PlayQueueSheetView extends StatefulWidget {
  const PlayQueueSheetView({
    super.key,
    required this.playerState,
    required this.onSelect,
    required this.onClear,
    required this.onOpenSongActions,
    this.onReorder,
    this.onRemove,
    this.onRestore,
    this.onStopAfterQueue,
    this.onModeChanged,
    this.onSave,
    this.onUndo,
    this.mediaVisuals,
    this.albumColor,
  });

  final PlayerState playerState;
  final EchoMediaVisuals? mediaVisuals;

  /// Compatibility seed for provider-free tests and older call sites.
  final Color? albumColor;
  final Future<void> Function(int index) onSelect;
  final Future<void> Function() onClear;
  final QueueSongAction onOpenSongActions;
  final void Function(int from, int to)? onReorder;
  final ValueChanged<int>? onRemove;
  final Future<void> Function()? onRestore;
  final ValueChanged<bool>? onStopAfterQueue;
  final ValueChanged<PlaybackMode>? onModeChanged;
  final Future<void> Function()? onSave;
  final VoidCallback? onUndo;

  @override
  State<PlayQueueSheetView> createState() => _PlayQueueSheetViewState();
}

class _QueueSlot {
  _QueueSlot(this.songId);
  final String songId;
  final key = GlobalKey();
}

class _PlayQueueSheetViewState extends State<PlayQueueSheetView> {
  late var _slots = widget.playerState.queue
      .map((s) => _QueueSlot(s.id))
      .toList();
  List<_QueueSlot>? _editedSlots;
  bool _positioned = false;
  final _sheet = DraggableScrollableController();
  static const _rest = .72;
  static const _open = .95;
  static const _minimum = .5;
  double? _dragStart;
  bool _expanded = false;

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  void _goTo(double extent) {
    if (!_sheet.isAttached) return;
    final motion = context.echoMotion;
    if (context.echoReduceMotion) {
      _sheet.jumpTo(extent);
    } else {
      unawaited(
        _sheet.animateTo(extent, duration: motion.state, curve: motion.easeOut),
      );
    }
  }

  void _cancelHeaderDrag() {
    final start = _dragStart;
    _dragStart = null;
    if (start != null) _goTo(start);
  }

  void _snapHeader(double velocity) {
    final start = _dragStart;
    _dragStart = null;
    if (start == null || !_sheet.isAttached) return;
    final size = _sheet.size;
    if ((velocity > 650 && start <= _rest) || size < (_rest + _minimum) / 2) {
      Navigator.of(context).maybePop();
      return;
    }
    final expand = velocity.abs() > 650
        ? velocity < 0
        : size > (_open + _rest) / 2;
    _goTo(expand ? _open : _rest);
  }

  bool _onExtent(DraggableScrollableNotification event) {
    if (event.depth != 0) return false;
    if (event.extent >= _open - .001 && !_expanded) {
      _expanded = true;
      EchoHaptics.play(context, EchoHaptic.detent);
    } else if (_expanded && event.extent <= _rest + .001) {
      _expanded = false;
      EchoHaptics.play(context, EchoHaptic.selection);
    }
    return false;
  }

  @override
  void didUpdateWidget(PlayQueueSheetView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(widget.playerState.queue, oldWidget.playerState.queue)) {
      return;
    }
    if (widget.playerState.sourceLabel != oldWidget.playerState.sourceLabel ||
        widget.playerState.shuffleEnabled !=
            oldWidget.playerState.shuffleEnabled ||
        widget.playerState.isPreviewSession !=
            oldWidget.playerState.isPreviewSession) {
      _positioned = false;
    }
    // Keep a distinct row identity for each occurrence, including repeated songs.
    final byId = <String, Queue<_QueueSlot>>{};
    for (final slot in _editedSlots ?? _slots) {
      (byId[slot.songId] ??= Queue<_QueueSlot>()).add(slot);
    }
    _editedSlots = null;
    _slots = widget.playerState.queue.map((song) {
      final matching = byId[song.id];
      return matching == null || matching.isEmpty
          ? _QueueSlot(song.id)
          : matching.removeFirst();
    }).toList();
  }

  Future<void> _locateCurrent(
    ScrollController controller, {
    bool animate = true,
  }) async {
    final index = widget.playerState.currentIndex;
    if (index < 0 || index >= _slots.length) return;
    final target = _slots[index];
    final motion = context.echoMotion;
    final duration = animate
        ? motion.resolve(context, motion.state)
        : Duration.zero;
    double low = 0;
    double? high;
    while (mounted &&
        controller.hasClients &&
        index < _slots.length &&
        identical(_slots[index], target)) {
      final position = controller.position;
      final row = target.key.currentContext?.findRenderObject();
      if (row != null && row.attached) {
        await position.ensureVisible(
          row,
          alignment: 0.25,
          duration: duration,
          curve: motion.easeOut,
        );
        return;
      }
      // Rows wrap freely at large text sizes. Narrow the offset range until
      // the lazily built target can be aligned using its actual geometry.
      final first = _slots.indexWhere(
        (slot) => slot.key.currentContext != null,
      );
      if (first < 0) return;
      final maxOffset = position.maxScrollExtent;
      if (index < first) {
        high = position.pixels;
      } else {
        low = position.pixels;
      }
      low = low.clamp(0.0, maxOffset);
      final end = (high ?? maxOffset).clamp(low, maxOffset);
      final estimate =
          (index / _slots.length) * (maxOffset + position.viewportDimension) -
          position.viewportDimension * 0.25;
      final offset = estimate > low && estimate < end
          ? estimate
          : (low + end) / 2;
      if ((position.pixels - offset).abs() < 0.5) return;
      controller.jumpTo(offset);
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = widget.playerState;
    final queue = player.queue;
    final label = player.restoreLabel;
    final currentIndex = widget.playerState.currentSong == null
        ? -1
        : widget.playerState.currentIndex;
    final hasCurrent = currentIndex >= 0 && currentIndex < queue.length;
    final visuals =
        widget.mediaVisuals ??
        EchoMediaVisuals.fallback(
          brightness: Theme.of(context).brightness,
          seed: widget.albumColor ?? EchoColors.contentTintFallback,
        );

    return PlayerPaletteTransition(
      visuals: visuals,
      role: EchoMediaSurfaceRole.panel,
      child: NotificationListener<DraggableScrollableNotification>(
        onNotification: _onExtent,
        child: DraggableScrollableSheet(
          controller: _sheet,
          initialChildSize: _rest,
          minChildSize: _minimum,
          maxChildSize: _open,
          snap: !context.echoReduceMotion,
          snapSizes: const [_rest],
          snapAnimationDuration: context.echoMotion.state,
          expand: false,
          builder: (context, scrollController) {
            if (!_positioned && hasCurrent) {
              _positioned = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  unawaited(_locateCurrent(scrollController, animate: false));
                }
              });
            }
            return Semantics(
              container: true,
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: '播放队列',
              child: EchoSheetSurface(
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: <Widget>[
                      GestureDetector(
                        key: const ValueKey('queue-height-handle'),
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragStart: queue.isEmpty
                            ? null
                            : (_) {
                                if (_sheet.isAttached) _dragStart = _sheet.size;
                              },
                        onVerticalDragUpdate: queue.isEmpty
                            ? null
                            : (details) {
                                if (_dragStart == null || !_sheet.isAttached) {
                                  return;
                                }
                                // The outer modal handles dismissal once the drag ends.
                                final next =
                                    _sheet.size -
                                    _sheet.pixelsToSize(details.delta.dy);
                                _sheet.jumpTo(
                                  next.clamp(_minimum + .001, _open),
                                );
                              },
                        onVerticalDragCancel: _cancelHeaderDrag,
                        onVerticalDragEnd: queue.isEmpty
                            ? null
                            : (details) =>
                                  _snapHeader(details.primaryVelocity ?? 0),
                        onTap: queue.isEmpty
                            ? null
                            : () {
                                if (_sheet.isAttached) {
                                  _goTo(_sheet.size > .84 ? _rest : _open);
                                }
                              },
                        excludeFromSemantics: true,
                        child: Listener(
                          // Include the gaps between the header controls in
                          // the same cancel target as the drag recognizer.
                          behavior: HitTestBehavior.opaque,
                          onPointerCancel: (_) => _cancelHeaderDrag(),
                          child: _QueueHeader(
                            state: player,
                            hasCurrent: hasCurrent,
                            onLocate: () =>
                                unawaited(_locateCurrent(scrollController)),
                            onExpand: () => _goTo(_open),
                            onCollapse: () => _goTo(_rest),
                            onModeChanged: widget.onModeChanged,
                          ),
                        ),
                      ),
                      if (widget.onRestore != null && label != null)
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: context.echoSpacing.md,
                          ),
                          child: EchoPressable(
                            semanticLabel: '恢复原队列，$label',
                            onPressed: () => unawaited(widget.onRestore!()),
                            child: Row(
                              children: [
                                Icon(
                                  AppIcons.history,
                                  size: 18,
                                  color: context.echoColors.accent,
                                ),
                                SizedBox(width: context.echoSpacing.xs),
                                Expanded(
                                  child: Text(
                                    '返回 · $label',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.echoTypography.label
                                        .copyWith(
                                          color: context.echoColors.accent,
                                        ),
                                  ),
                                ),
                                Icon(
                                  AppIcons.chevronRight,
                                  size: 18,
                                  color: context.echoColors.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      const EchoDivider(),
                      Expanded(
                        child: queue.isEmpty
                            ? const EchoEmptyState(
                                title: '队列为空',
                                description: '开始播放一首歌曲后，接下来的曲目会出现在这里。',
                                icon: AppIcons.queue,
                              )
                            : ReorderableListView.builder(
                                scrollController: scrollController,
                                buildDefaultDragHandles: false,
                                header: currentIndex == 0
                                    ? null
                                    : _QueueSectionHeading(
                                        hasCurrent ? '已播放' : '接下来播放',
                                      ),
                                proxyDecorator: (child, _, animation) =>
                                    _ReorderProxyScope(
                                      animation: animation,
                                      child: child,
                                    ),
                                onReorderStart: (_) => EchoHaptics.play(
                                  context,
                                  EchoHaptic.pickup,
                                ),
                                onReorder: (from, insertionIndex) {
                                  final to = insertionIndex > from
                                      ? insertionIndex - 1
                                      : insertionIndex;
                                  if (from == to || widget.onReorder == null) {
                                    return;
                                  }
                                  final slots = [..._slots];
                                  slots.insert(to, slots.removeAt(from));
                                  _editedSlots = slots;
                                  EchoHaptics.play(context, EchoHaptic.detent);
                                  widget.onReorder!(from, to);
                                },
                                padding: EdgeInsets.symmetric(
                                  vertical: context.echoSpacing.xs,
                                ),
                                itemCount: queue.length,
                                itemBuilder: (context, index) {
                                  final song = queue[index];
                                  final slot = _slots[index];
                                  final isCurrent = index == currentIndex;
                                  final row = EchoSongRow(
                                    index: index,
                                    song: song,
                                    variant: EchoSongRowVariant.standard,
                                    isCurrent: isCurrent,
                                    prominentCurrent: true,
                                    isPlaying:
                                        isCurrent &&
                                        widget.playerState.isPlaying,
                                    contentPadding:
                                        EdgeInsetsDirectional.fromSTEB(
                                          context.echoSpacing.md,
                                          context.echoSpacing.xs,
                                          context.echoSpacing.xs,
                                          context.echoSpacing.xs,
                                        ),
                                    onPressed: () {
                                      if (!isCurrent) {
                                        EchoHaptics.play(
                                          context,
                                          EchoHaptic.detent,
                                        );
                                      }
                                      unawaited(widget.onSelect(index));
                                    },
                                    onLongPress: () => unawaited(
                                      widget.onOpenSongActions(
                                        context,
                                        index,
                                        song,
                                      ),
                                    ),
                                    onMorePressed: () => unawaited(
                                      widget.onOpenSongActions(
                                        context,
                                        index,
                                        song,
                                      ),
                                    ),
                                    moreSemanticLabel: '${song.title}，更多操作',
                                  );
                                  final card = Dismissible(
                                    key: ObjectKey(slot),
                                    direction: widget.onRemove == null
                                        ? DismissDirection.none
                                        : DismissDirection.endToStart,
                                    background: ColoredBox(
                                      color: context.echoColors.error,
                                      child: Padding(
                                        padding: EdgeInsetsDirectional.only(
                                          end: context.echoSpacing.md,
                                        ),
                                        child: Align(
                                          alignment:
                                              AlignmentDirectional.centerEnd,
                                          child: Icon(
                                            AppIcons.delete,
                                            color: context.echoColors.onError,
                                          ),
                                        ),
                                      ),
                                    ),
                                    onDismissed: (_) {
                                      final liveIndex = _slots.indexOf(slot);
                                      if (liveIndex < 0) return;
                                      EchoHaptics.play(
                                        context,
                                        EchoHaptic.detent,
                                      );
                                      _editedSlots = [..._slots]
                                        ..removeAt(liveIndex);
                                      widget.onRemove!(liveIndex);
                                    },
                                    child: Row(
                                      children: [
                                        Expanded(child: row),
                                        if (widget.onReorder != null &&
                                            queue.length > 1)
                                          ReorderableDragStartListener(
                                            index: index,
                                            child: MouseRegion(
                                              cursor: SystemMouseCursors.grab,
                                              child: SizedBox.square(
                                                dimension: context
                                                    .echoInteraction
                                                    .minimumTouchTarget,
                                                child: Icon(
                                                  AppIcons.dragHandle,
                                                  size: 18,
                                                  color:
                                                      context.echoColors.muted,
                                                  semanticLabel: '拖动调整顺序',
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                  return _QueueReorderEntry(
                                    key: slot.key,
                                    topHeading: isCurrent ? '正在播放' : null,
                                    bottomHeading:
                                        isCurrent && index + 1 < queue.length
                                        ? '接下来播放'
                                        : null,
                                    currentHeading: isCurrent,
                                    panelColor: visuals.panelSurface,
                                    child: card,
                                  );
                                },
                              ),
                      ),
                      const EchoDivider(),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          context.echoSpacing.md,
                          context.echoSpacing.xs,
                          context.echoSpacing.md,
                          context.echoSpacing.sm,
                        ),
                        child: widget.onUndo != null
                            ? Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '已从队列移除',
                                      style: context.echoTypography.body,
                                    ),
                                  ),
                                  EchoButton.ghost(
                                    label: '撤销',
                                    onPressed: widget.onUndo,
                                  ),
                                ],
                              )
                            : _QueueActions(
                                player: player,
                                canClear: currentIndex < queue.length - 1,
                                onClear: widget.onClear,
                                onSave: widget.onSave,
                                onStopAfterQueue: widget.onStopAfterQueue,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ReorderProxyScope extends InheritedWidget {
  const _ReorderProxyScope({required this.animation, required super.child});

  final Animation<double> animation;

  static Animation<double>? maybeAnimationOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_ReorderProxyScope>()
      ?.animation;

  @override
  bool updateShouldNotify(_ReorderProxyScope oldWidget) =>
      oldWidget.animation != animation;
}

class _QueueReorderEntry extends StatelessWidget {
  const _QueueReorderEntry({
    super.key,
    this.topHeading,
    this.bottomHeading,
    required this.currentHeading,
    required this.panelColor,
    required this.child,
  });

  final String? topHeading;
  final String? bottomHeading;
  final bool currentHeading;
  final Color panelColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final proxyAnimation = _ReorderProxyScope.maybeAnimationOf(context);
    if (proxyAnimation == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (topHeading != null)
            _QueueSectionHeading(topHeading!, current: currentHeading),
          child,
          // Keep the drop gap below the heading when reordering upcoming rows.
          if (bottomHeading != null) _QueueSectionHeading(bottomHeading!),
        ],
      );
    }

    // Float only the song row in the overlay so section headings never move
    // with the dragged card while preserving vertical grip alignment.
    final card = AnimatedBuilder(
      animation: proxyAnimation,
      child: child,
      builder: (context, row) {
        final lift = context.echoReduceMotion ? 0.0 : proxyAnimation.value;
        return Transform.scale(
          scale: 1 - .03 * lift,
          child: Material(
            color: panelColor,
            borderRadius: context.echoRadii.control,
            elevation: 10 * lift,
            clipBehavior: Clip.antiAlias,
            child: row,
          ),
        );
      },
    );
    if (topHeading == null) return card;
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _QueueSectionHeading.measureHeight(
              context,
              topHeading!,
              maxWidth: constraints.maxWidth,
              current: currentHeading,
            ),
          ),
          card,
        ],
      ),
    );
  }
}

class _QueueSectionHeading extends StatelessWidget {
  const _QueueSectionHeading(this.title, {this.current = false});

  final String title;
  final bool current;

  static const EdgeInsets _padding = EdgeInsets.fromLTRB(16, 8, 16, 4);

  static TextStyle _styleFor(BuildContext context, {required bool current}) =>
      context.echoTypography.label.copyWith(
        color: current ? context.echoColors.ink : context.echoColors.muted,
        fontWeight: FontWeight.w700,
      );

  static double measureHeight(
    BuildContext context,
    String title, {
    required double maxWidth,
    required bool current,
  }) {
    final defaultStyle = DefaultTextStyle.of(context);
    final style = defaultStyle.style.merge(
      _styleFor(context, current: current),
    );
    final painter = TextPainter(
      text: TextSpan(text: title, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      textHeightBehavior:
          defaultStyle.textHeightBehavior ??
          DefaultTextHeightBehavior.maybeOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: (maxWidth - _padding.horizontal).clamp(0.0, 1e6));
    return painter.height + _padding.vertical;
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: _padding,
        child: Text(title, style: _styleFor(context, current: current)),
      ),
    );
  }
}

class _QueueHeader extends StatelessWidget {
  const _QueueHeader({
    required this.state,
    required this.hasCurrent,
    required this.onLocate,
    required this.onExpand,
    required this.onCollapse,
    required this.onModeChanged,
  });

  final PlayerState state;
  final bool hasCurrent;
  final VoidCallback onLocate;
  final VoidCallback onExpand;
  final VoidCallback onCollapse;
  final ValueChanged<PlaybackMode>? onModeChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final target = context.echoInteraction.minimumTouchTarget;
    final multiple = state.queue.length > 1;
    final canLocate = hasCurrent && multiple;
    final shuffled = multiple && state.shuffleEnabled;
    final repeatOne = state.loopMode == LoopMode.one;
    final canChangeMode =
        onModeChanged != null &&
        state.queue.isNotEmpty &&
        !state.isPreviewSession;
    final title = Semantics(
      header: true,
      onIncrease: state.queue.isEmpty ? null : onExpand,
      onDecrease: state.queue.isEmpty ? null : onCollapse,
      child: Text('播放队列', style: context.echoTypography.headline),
    );
    final subtitle = Text(
      [
        if (hasCurrent)
          '${state.currentIndex + 1} / ${state.queue.length} 首'
        else
          '${state.queue.length} 首曲目',
        if (state.sourceLabel.isNotEmpty) state.sourceLabel,
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.echoTypography.metadata,
    );
    final locate = EchoIconButton(
      embedded: true,
      icon: AppIcons.locateCurrent,
      label: '定位当前歌曲',
      enableHaptics: true,
      onPressed: onLocate,
    );
    final close = EchoIconButton(
      glass: true,
      icon: AppIcons.close,
      label: '关闭播放队列',
      onPressed: () => Navigator.of(context).maybePop(),
    );
    Widget modeButton({
      required String label,
      required IconData icon,
      required bool selected,
      required PlaybackMode next,
    }) => EchoIconButton(
      label: label,
      icon: icon,
      selected: selected,
      backgroundColor: selected
          ? EchoGlass.selectionFill(context)
          : Colors.transparent,
      foregroundColor: selected ? colors.ink : colors.muted,
      onPressed: () {
        EchoHaptics.play(context, EchoHaptic.selection);
        onModeChanged!(next);
      },
    );
    final modes = EchoGlassSurface(
      interactive: true,
      color: colors.surface,
      radius: target / 2 + spacing.xxs,
      child: Padding(
        padding: EdgeInsets.all(spacing.xxs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: spacing.xxs,
          children: [
            if (multiple)
              modeButton(
                label: '随机播放',
                icon: AppIcons.shuffle,
                selected: shuffled,
                next: shuffled ? PlaybackMode.repeatAll : PlaybackMode.shuffle,
              ),
            modeButton(
              label: repeatOne
                  ? '单曲循环，切换到列表循环'
                  : shuffled
                  ? '切换到列表循环'
                  : '列表循环，切换到单曲循环',
              icon: repeatOne ? AppIcons.repeatOne : AppIcons.repeat,
              selected: !shuffled && !state.stopAfterQueue,
              next: repeatOne || shuffled
                  ? PlaybackMode.repeatAll
                  : PlaybackMode.repeatOne,
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 10, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const EchoSheetHandle(),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              // Keep the title and close button together. Move the remaining
              // controls to the subtitle row before the title starts wrapping.
              final titleWidth =
                  MediaQuery.textScalerOf(
                    context,
                  ).scale(context.echoTypography.headline.fontSize ?? 22) *
                  4;
              final modeWidth =
                  target +
                  2 * spacing.xxs +
                  (multiple ? target + spacing.xxs : 0);
              final requiredWidth =
                  titleWidth +
                  target +
                  spacing.xs +
                  (canChangeMode ? modeWidth + spacing.xs : 0) +
                  (canLocate ? target + spacing.xs : 0);
              if (constraints.maxWidth < requiredWidth) {
                return Column(
                  spacing: spacing.xs,
                  children: [
                    Row(
                      spacing: spacing.xs,
                      children: [
                        Expanded(child: title),
                        close,
                      ],
                    ),
                    Row(
                      spacing: spacing.xs,
                      children: [
                        Expanded(child: subtitle),
                        if (canChangeMode) modes,
                        if (canLocate) locate,
                      ],
                    ),
                  ],
                );
              }
              return Row(
                spacing: spacing.xs,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [title, const SizedBox(height: 2), subtitle],
                    ),
                  ),
                  if (canChangeMode) modes,
                  if (canLocate) locate,
                  close,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _QueueActions extends StatelessWidget {
  const _QueueActions({
    required this.player,
    required this.canClear,
    required this.onClear,
    required this.onSave,
    required this.onStopAfterQueue,
  });

  final PlayerState player;
  final bool canClear;
  final Future<void> Function() onClear;
  final Future<void> Function()? onSave;
  final ValueChanged<bool>? onStopAfterQueue;

  Future<void> _confirmClear(BuildContext context) async {
    final confirmed = await showEchoBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => EchoBottomSheet(
        title: '清空后续队列？',
        subtitle: player.currentSong == null
            ? '将移除队列里的所有歌曲。'
            : '保留当前歌曲和已播放的曲目，播放不会中断。',
        constrainToAvailableHeight: true,
        child: SingleChildScrollView(
          child: Column(
            children: [
              EchoButton.destructive(
                label: '清空后续队列',
                expand: true,
                onPressed: () => Navigator.of(sheet).pop(true),
              ),
              EchoButton.ghost(
                label: '取消',
                expand: true,
                onPressed: () => Navigator.of(sheet).pop(false),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed == true && context.mounted) await onClear();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final canSave = onSave != null && !player.isPreviewSession;
    final canStop = onStopAfterQueue != null && !player.isPreviewSession;
    final save = EchoButton.secondary(
      label: '保存到歌单',
      semanticLabel: '保存队列到歌单',
      leadingIcon: AppIcons.playlistAdd,
      onPressed: player.queue.any((song) => !song.isPreview)
          ? () => unawaited(onSave!())
          : null,
    );
    final stop = EchoPressable(
      semanticLabel: '播完队列停止',
      toggled: player.stopAfterQueue,
      feedbackAlignment: Alignment.center,
      borderRadius: context.echoRadii.pill,
      onPressed: player.queue.isEmpty
          ? null
          : () {
              EchoHaptics.play(context, EchoHaptic.selection);
              onStopAfterQueue!(!player.stopAfterQueue);
            },
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: context.echoInteraction.buttonHeight,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: context.echoSpacing.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                player.stopAfterQueue ? AppIcons.radioSelected : AppIcons.radio,
                size: 19,
                color: player.stopAfterQueue ? colors.accent : colors.muted,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text('播完停止', style: context.echoTypography.label),
              ),
            ],
          ),
        ),
      ),
    );
    final clear = EchoIconButton(
      embedded: true,
      icon: AppIcons.clearAll,
      label: player.currentSong == null ? '清空后续播放队列' : '清空后续播放队列，保留当前及已播放曲目',
      foregroundColor: canClear ? colors.error : colors.onDisabled,
      onPressed: canClear ? () => unawaited(_confirmClear(context)) : null,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = context.echoSpacing.xs;
        final labelSize = MediaQuery.textScalerOf(
          context,
        ).scale(context.echoTypography.label.fontSize ?? 13);
        // Reserve the two captions, icon/padding space and clear target.
        final stacked =
            canSave &&
            canStop &&
            constraints.maxWidth <
                9 * labelSize +
                    96 +
                    context.echoInteraction.minimumTouchTarget +
                    2 * gap;
        if (stacked) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            spacing: gap,
            children: [
              save,
              Row(
                spacing: gap,
                children: [
                  Expanded(child: stop),
                  clear,
                ],
              ),
            ],
          );
        }
        return Row(
          spacing: gap,
          children: [
            if (canSave) canStop ? save : Flexible(child: save),
            if (canStop) Expanded(child: stop) else const Spacer(),
            clear,
          ],
        );
      },
    );
  }
}
