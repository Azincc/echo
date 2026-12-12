import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  return showEchoBottomSheet<void>(
    context: context,
    useRootNavigator: useRootNavigator,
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
        ),
      ),
    );
    final visuals = ref.watch(resolvedCurrentSongMediaVisualsProvider);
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
    );

    return PlayQueueSheetView(
      playerState: playerState,
      mediaVisuals: visuals,
      onSelect: ref.read(playerProvider.notifier).skipToQueueItem,
      onReorder: ref.read(playerProvider.notifier).moveQueueItem,
      onRemove: _remove,
      onRestore: ref.read(playerProvider.notifier).restorePreviousQueue,
      onStopAfterQueue: ref.read(playerProvider.notifier).setStopAfterQueue,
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
    final topRadius = BorderRadius.only(
      topLeft: context.echoRadii.scene.topLeft,
      topRight: context.echoRadii.scene.topRight,
    );
    final visuals =
        widget.mediaVisuals ??
        EchoMediaVisuals.fallback(
          seed: widget.albumColor ?? EchoColors.contentTintFallback,
        );

    return PlayerPaletteTransition(
      visuals: visuals,
      role: EchoMediaSurfaceRole.panel,
      child: DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) {
          if (!_positioned &&
              currentIndex >= 0 &&
              currentIndex < queue.length) {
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
            child: EchoSurface(
              level: EchoSurfaceLevel.modal,
              color: context.echoColors.surface,
              borderRadius: topRadius,
              clipBehavior: Clip.antiAlias,
              child: SafeArea(
                top: false,
                child: Column(
                  children: <Widget>[
                    SizedBox(height: context.echoSpacing.xs),
                    Center(
                      child: ExcludeSemantics(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: context.echoColors.divider,
                            borderRadius: context.echoRadii.pill,
                          ),
                          child: const SizedBox(width: 36, height: 4),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        context.echoSpacing.md,
                        context.echoSpacing.sm,
                        context.echoSpacing.xs,
                        context.echoSpacing.sm,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Semantics(
                                  header: true,
                                  child: Text(
                                    '播放队列',
                                    style: context.echoTypography.headline,
                                  ),
                                ),
                                SizedBox(height: context.echoSpacing.xxs),
                                Text(
                                  currentIndex < 0 || player.sourceLabel.isEmpty
                                      ? '${queue.length} 首曲目'
                                      : '${currentIndex + 1} / ${queue.length} 首 · ${player.sourceLabel}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.echoTypography.metadata,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: context.echoSpacing.sm),
                          if (currentIndex >= 0 && currentIndex < queue.length)
                            EchoIconButton(
                              icon: AppIcons.locateCurrent,
                              label: '定位当前歌曲',
                              onPressed: () =>
                                  unawaited(_locateCurrent(scrollController)),
                            ),
                          EchoIconButton(
                            icon: AppIcons.close,
                            label: '关闭播放队列',
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                        ],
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
                                  style: context.echoTypography.label.copyWith(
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
                                widget.onReorder!(from, to);
                              },
                              padding: EdgeInsets.symmetric(
                                vertical: context.echoSpacing.xs,
                              ),
                              itemCount: queue.length,
                              itemBuilder: (context, index) {
                                final song = queue[index];
                                final slot = _slots[index];
                                final row = EchoSongRow(
                                  index: index,
                                  song: song,
                                  variant: EchoSongRowVariant.standard,
                                  isCurrent: index == currentIndex,
                                  isPlaying:
                                      index == currentIndex &&
                                      widget.playerState.isPlaying,
                                  contentPadding:
                                      EdgeInsetsDirectional.fromSTEB(
                                        context.echoSpacing.md,
                                        context.echoSpacing.xs,
                                        context.echoSpacing.xs,
                                        context.echoSpacing.xs,
                                      ),
                                  onPressed: () =>
                                      unawaited(widget.onSelect(index)),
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
                                return Dismissible(
                                  key: slot.key,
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
                                    _editedSlots = [..._slots]
                                      ..removeAt(liveIndex);
                                    widget.onRemove!(liveIndex);
                                  },
                                  child: Row(
                                    children: [
                                      Expanded(child: row),
                                      if (widget.onReorder != null)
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
                                                color: context.echoColors.muted,
                                                semanticLabel: '拖动调整顺序',
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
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
                          : Row(
                              children: [
                                Flexible(
                                  flex: 3,
                                  child: EchoButton.ghost(
                                    label: '清空后续队列',
                                    semanticLabel: '清空后续播放队列，保留当前及已播放曲目',
                                    leadingIcon: AppIcons.clearAll,
                                    onPressed: currentIndex >= queue.length - 1
                                        ? null
                                        : () => unawaited(widget.onClear()),
                                  ),
                                ),
                                if (widget.onStopAfterQueue != null &&
                                    !player.isPreviewSession)
                                  Flexible(
                                    flex: 2,
                                    child: EchoPressable(
                                      semanticLabel: '播完队列停止',
                                      toggled: player.stopAfterQueue,
                                      onPressed: queue.isEmpty
                                          ? null
                                          : () => widget.onStopAfterQueue!(
                                              !player.stopAfterQueue,
                                            ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            player.stopAfterQueue
                                                ? AppIcons.radioSelected
                                                : AppIcons.radio,
                                            size: 18,
                                            color: player.stopAfterQueue
                                                ? context.echoColors.accent
                                                : context.echoColors.muted,
                                          ),
                                          SizedBox(
                                            width: context.echoSpacing.xxs,
                                          ),
                                          Flexible(
                                            child: Text(
                                              '播完停止',
                                              style:
                                                  context.echoTypography.label,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (widget.onSave != null &&
                                    !player.isPreviewSession)
                                  EchoIconButton(
                                    icon: AppIcons.playlistAdd,
                                    label: '保存队列到歌单',
                                    onPressed:
                                        !queue.any((song) => !song.isPreview)
                                        ? null
                                        : () => unawaited(widget.onSave!()),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
