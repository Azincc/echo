import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/design/echo_design.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../player/widgets/song_options_sheet.dart';
import '../utils/library_sorting.dart';
import '../utils/song_list_order.dart';
import '../widgets/library_alphabet_index.dart';
import '../widgets/library_collection_components.dart';
import '../widgets/song_list_viewport_row.dart';

final _songOrderProvider = FutureProvider.autoDispose
    .family<SongListOrder, ({String? libraryId, SongSortOption sort})>((
      ref,
      key,
    ) async {
      final songs = await ref.watch(allSongsProvider.future);
      return prepareSongListOrder(songs, key.sort);
    });

class SongListPage extends ConsumerStatefulWidget {
  const SongListPage({super.key});

  @override
  ConsumerState<SongListPage> createState() => _SongListPageState();
}

class _SongListPageState extends ConsumerState<SongListPage> {
  SongSortOption _sortOption = SongSortOption.alphabeticalAsc;

  Future<void> _showSortSheet() async {
    final selected = await showEchoBottomSheet<SongSortOption>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '歌曲排序',
        subtitle: '当前：${_sortOption.label}',
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.62,
          ),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: selectableSongSortOptionsWithoutDefault.length,
            itemBuilder: (context, index) {
              final option = selectableSongSortOptionsWithoutDefault[index];
              return EchoActionRow(
                icon: option == _sortOption ? AppIcons.check : AppIcons.sort,
                title: option.label,
                selected: option == _sortOption,
                onPressed: () => Navigator.of(sheetContext).pop(option),
              );
            },
          ),
        ),
      ),
    );
    if (!mounted || selected == null || selected == _sortOption) return;
    setState(() {
      _sortOption = selected;
    });
  }

  @override
  Widget build(BuildContext context) {
    final libraryId = ref.watch(activeLibraryProvider.select((lib) => lib?.id));
    final songsAsync = ref.watch(
      _songOrderProvider((libraryId: libraryId, sort: _sortOption)),
    );
    final loadFailed = ref.watch(allSongsLoadFailedProvider);
    final songCount = songsAsync.valueOrNull?.songs.length;
    return VisibleRemoteRetryScope(
      debugLabel: 'song_list_page',
      isLoading: songsAsync.isLoading,
      shouldRetry: (ref) => loadFailed || songsAsync.hasError,
      onRetry: (ref) => ref.invalidate(allSongsProvider),
      child: EchoScaffold(
        topBar: EchoTopBar.back(
          context: context,
          title: '所有歌曲',
          subtitle: songCount == null
              ? _sortOption.label
              : '$songCount 首 · ${_sortOption.label}',
          actions: <Widget>[
            EchoIconButton(
              icon: AppIcons.sort,
              label: '歌曲排序：${_sortOption.label}',
              onPressed: () => unawaited(_showSortSheet()),
            ),
          ],
        ),
        body: songsAsync.whenEchoContent(
          skipLoadingOnRefresh: (songCount ?? 0) > 0,
          // Refreshing the underlying catalog also reloads its sorted view.
          skipLoadingOnReload: (songCount ?? 0) > 0,
          data: (order) {
            if (order.songs.isEmpty) {
              if (loadFailed) return _buildLoadError();
              return const EchoEmptyState(
                title: '暂无歌曲',
                description: '同步音乐库后，歌曲会显示在这里。',
                icon: AppIcons.music,
              );
            }
            return _SongCollection(key: ValueKey(_sortOption), order: order);
          },
          loading: () => const EchoMediaListSkeleton(count: 10),
          error: (_, _) => _buildLoadError(),
        ),
      ),
    );
  }

  Widget _buildLoadError() => EchoErrorState(
    title: '歌曲加载失败',
    description: '请检查网络或服务器状态后重试。',
    actionLabel: '重试',
    onAction: () => ref.invalidate(allSongsProvider),
  );
}

class _SongCollection extends ConsumerStatefulWidget {
  const _SongCollection({super.key, required this.order});

  final SongListOrder order;

  @override
  ConsumerState<_SongCollection> createState() => _SongCollectionState();
}

class _SongCollectionState extends ConsumerState<_SongCollection> {
  final _scrollController = ItemScrollController();
  double _leadingEdge = 0;
  final _positions = ItemPositionsListener.create();
  final _coverRange = ValueNotifier((start: 0, end: -1));
  late final _currentTag = ValueNotifier(
    widget.order.indexTags.firstOrNull ?? '',
  );

  @override
  void initState() {
    super.initState();
    _positions.itemPositions.addListener(_updateViewport);
  }

  @override
  void didUpdateWidget(covariant _SongCollection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.order != widget.order) {
      if (!widget.order.firstIndexByTag.containsKey(_currentTag.value)) {
        _currentTag.value = widget.order.indexTags.firstOrNull ?? '';
      }
      _updateViewport();
    }
  }

  @override
  void dispose() {
    _positions.itemPositions.removeListener(_updateViewport);
    _coverRange.dispose();
    _currentTag.dispose();
    super.dispose();
  }

  void _updateViewport() {
    final length = widget.order.songs.length;
    var first = length;
    var last = -1;
    for (final item in _positions.itemPositions.value) {
      if (item.index >= length ||
          item.itemTrailingEdge <= _leadingEdge ||
          item.itemLeadingEdge >= 1) {
        continue;
      }
      first = math.min(first, item.index);
      last = math.max(last, item.index);
    }
    if (last < first) return;
    final margin = (last - first + 2) ~/ 2;
    _coverRange.value = (
      start: math.max(0, first - margin),
      end: math.min(length - 1, last + margin),
    );
    final order = widget.order;
    for (final tag in order.indexTags.reversed) {
      if (order.firstIndexByTag[tag]! <= first) {
        _currentTag.value = tag;
        break;
      }
    }
  }

  void _jumpToLetter(String tag) {
    final index = widget.order.firstIndexByTag[tag];
    if (index != null && _scrollController.isAttached) {
      _scrollController.jumpTo(
        index: index,
        alignment: index == 0 ? 0 : _leadingEdge,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final indexed = order.indexTags.isNotEmpty;
    final padding = EdgeInsets.symmetric(
      horizontal: context.echoPageHorizontalPadding,
      vertical: context.echoSpacing.xs,
    );
    // Keep the lazy list outside the rail's animation builder so a fade
    // never rebuilds visible songs or regenerates their artwork addresses.
    final list = EchoScrollBody(
      builder: (context, view) {
        _leadingEdge = view.alignment;
        return ScrollablePositionedList.builder(
          key: ValueKey(
            indexed
                ? 'song-list-alphabetical-scroll'
                : 'song-list-sorted-scroll',
          ),
          itemCount: order.songs.length,
          itemScrollController: _scrollController,
          itemPositionsListener: _positions,
          padding: EdgeInsets.only(
            top: view.top,
            bottom:
                context.echoSpacing.xxl + context.echoShellBottomObstruction,
          ),
          itemBuilder: (context, index) {
            final song = order.songs[index];
            return SongListViewportRow(
              key: ObjectKey(song),
              song: song,
              index: index,
              coverRange: _coverRange,
              contentPadding: padding,
              onTap: () => ref
                  .read(playerProvider.notifier)
                  .playQueue(
                    order.songs,
                    startIndex: index,
                    sourceLabel: '全部歌曲',
                  ),
              onLongPress: () =>
                  showSongOptionsSheet(context: context, song: song),
            );
          },
        );
      },
    );
    final content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: libraryCollectionMaxWidth),
        child: list,
      ),
    );
    if (order.indexTags.length < 2) return content;
    return LayoutBuilder(
      builder: (context, constraints) => LibraryAlphabetIndex(
        tags: order.indexTags,
        currentTag: _currentTag,
        onJump: _jumpToLetter,
        mode: libraryHasIndexGutter(constraints.maxWidth)
            ? LibraryAlphabetIndexMode.external
            : LibraryAlphabetIndexMode.floating,
        child: content,
      ),
    );
  }
}
