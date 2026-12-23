import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/album.dart';
import '../../../providers/music_provider.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../utils/library_initial_groups.dart';
import '../widgets/album_options_sheet.dart';
import '../widgets/library_alphabet_index.dart';
import '../widgets/library_collection_components.dart';
import 'album_detail_page.dart';

/// Alphabetical album collection with a responsive, content-led grid.
class AlbumListPage extends ConsumerStatefulWidget {
  const AlbumListPage({super.key});

  @override
  ConsumerState<AlbumListPage> createState() => _AlbumListPageState();
}

typedef _AlbumRow = ({String tag, List<Album> albums, bool startsGroup});

class _AlbumListPageState extends ConsumerState<AlbumListPage> {
  final _scrollController = ItemScrollController();
  double _leadingEdge = 0;
  final _positions = ItemPositionsListener.create();
  final _currentTag = ValueNotifier('');
  // ScrollablePositionedList lays out two extra screens even with a zero
  // cache extent. Build those album covers after the first visible grid.
  static const _cacheScreens = 3;
  final _preparedScreens = ValueNotifier(1);
  List<Album>? _sourceAlbums;
  Map<String, List<Album>> _groups = {};
  List<String> _tags = const [];
  List<_AlbumRow> _rows = const [];
  Map<String, int> _firstRowByTag = {};
  int _cachedColumns = 0;

  @override
  void initState() {
    super.initState();
    _positions.itemPositions.addListener(_updateCurrentTag);
  }

  @override
  void dispose() {
    _positions.itemPositions.removeListener(_updateCurrentTag);
    _currentTag.dispose();
    _preparedScreens.dispose();
    super.dispose();
  }

  void _prepareNextScreen(Duration _) {
    if (!mounted || _preparedScreens.value >= _cacheScreens) return;
    _preparedScreens.value++;
    if (_preparedScreens.value < _cacheScreens) {
      WidgetsBinding.instance.addPostFrameCallback(_prepareNextScreen);
    }
  }

  void _prepareRows(List<Album> albums, int columns) {
    final albumsChanged = !identical(_sourceAlbums, albums);
    if (!albumsChanged && columns == _cachedColumns) return;
    if (albumsChanged) {
      _sourceAlbums = albums;
      _groups = groupLibraryItemsByInitial(albums, (album) => album.name);
      _tags = _groups.keys.toList(growable: false);
    }
    _cachedColumns = columns;
    final rows = <_AlbumRow>[];
    final firstRowByTag = <String, int>{};
    for (final group in _groups.entries) {
      firstRowByTag[group.key] = rows.length;
      for (var start = 0; start < group.value.length; start += columns) {
        final end = math.min(start + columns, group.value.length);
        rows.add((
          tag: group.key,
          albums: group.value.sublist(start, end),
          startsGroup: start == 0,
        ));
      }
    }
    if (_rows.isEmpty && rows.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(_prepareNextScreen);
    }
    _rows = rows;
    _firstRowByTag = firstRowByTag;
  }

  void _updateCurrentTag() {
    var first = _rows.length;
    for (final item in _positions.itemPositions.value) {
      if (item.itemTrailingEdge > _leadingEdge && item.itemLeadingEdge < 1) {
        first = math.min(first, item.index);
      }
    }
    if (first < _rows.length) _currentTag.value = _rows[first].tag;
  }

  void _jumpToTag(String tag) {
    final index = _firstRowByTag[tag];
    if (index != null && _scrollController.isAttached) {
      _preparedScreens.value = _cacheScreens;
      _scrollController.jumpTo(
        index: index,
        alignment: index == 0 ? 0 : _leadingEdge,
      );
    }
  }

  Future<void> _chooseTag() async {
    final tag = await showLibraryLetterPicker(
      context,
      _tags,
      currentTag: _firstRowByTag.containsKey(_currentTag.value)
          ? _currentTag.value
          : _tags.first,
    );
    if (mounted && tag != null) _jumpToTag(tag);
  }

  @override
  Widget build(BuildContext context) {
    // Start the fetch immediately. A network result must not replace the
    // skeleton and lay out the grid in the middle of the page transition.
    final entering = EchoPageRoute.isEntering(context);
    final albumsAsync = ref.watch<AsyncValue<List<Album>>>(
      entering
          ? allAlbumsProvider.select((_) => const AsyncLoading<List<Album>>())
          : allAlbumsProvider,
    );
    final loadFailed = ref.watch(allAlbumsLoadFailedProvider);
    return VisibleRemoteRetryScope(
      debugLabel: 'album_list_page',
      isLoading: albumsAsync.isLoading,
      shouldRetry: (ref) => loadFailed || albumsAsync.hasError,
      onRetry: (ref) => ref.invalidate(allAlbumsProvider),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final gap = context.echoSpacing.sm;
          final contentWidth = math.min(
            constraints.maxWidth,
            libraryCollectionMaxWidth,
          );
          final gridWidth =
              contentWidth - 2 * context.echoPageHorizontalPadding;
          final minTileWidth = textScale >= 1.6 ? 250.0 : 156.0;
          final columns = math.max(
            1,
            ((gridWidth + gap) / (minTileWidth + gap)).floor(),
          );
          var showPicker = false;
          final body = albumsAsync.whenEchoContent(
            skipLoadingOnRefresh: albumsAsync.asData?.value.isNotEmpty == true,
            data: (albums) {
              _prepareRows(albums, columns);
              if (albums.isEmpty) {
                if (loadFailed) return _buildLoadError();
                return const EchoEmptyState(
                  title: '暂无专辑',
                  description: '同步音乐库后，专辑会按名称分组显示在这里。',
                  icon: AppIcons.albumOutline,
                );
              }
              final externalIndex = libraryHasIndexGutter(constraints.maxWidth);
              showPicker = _tags.length > 1 && !externalIndex;
              final collection = Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: libraryCollectionMaxWidth,
                  ),
                  child: EchoScrollBody(
                    builder: (context, view) {
                      _leadingEdge = view.alignment;
                      // Each tile is at least as tall as its square cover,
                      // even without an artist. Keep every visible row live.
                      final rowExtent = math.max(
                        1.0,
                        (gridWidth + gap) / columns +
                            context.echoSpacing.xs * 2,
                      );
                      final firstScreen = math.max(
                        1,
                        ((constraints.maxHeight - view.top) / rowExtent).ceil(),
                      );
                      return ScrollablePositionedList.builder(
                        key: const ValueKey<String>('album-list-scroll'),
                        itemScrollController: _scrollController,
                        itemPositionsListener: _positions,
                        itemCount: _rows.length,
                        padding: EdgeInsets.only(
                          top: view.top,
                          bottom:
                              context.echoSpacing.xxl +
                              context.echoShellBottomObstruction,
                        ),
                        itemBuilder: (context, index) {
                          final row = _buildRow(
                            context,
                            _rows[index],
                            columns,
                            textScale >= 1.6,
                          );
                          if (index < firstScreen ||
                              _preparedScreens.value == _cacheScreens) {
                            return row;
                          }
                          return ValueListenableBuilder<int>(
                            valueListenable: _preparedScreens,
                            child: row,
                            builder: (_, screens, child) =>
                                screens == _cacheScreens ||
                                    index < firstScreen * screens
                                ? child!
                                : SizedBox(height: rowExtent),
                          );
                        },
                      );
                    },
                  ),
                ),
              );
              if (_tags.length < 2 || !externalIndex) return collection;
              return LibraryAlphabetIndex(
                tags: _tags,
                currentTag: _currentTag,
                onJump: _jumpToTag,
                mode: LibraryAlphabetIndexMode.external,
                child: collection,
              );
            },
            loading: () => Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: libraryCollectionMaxWidth,
                ),
                child: EchoAlbumGridSkeleton(columns: columns),
              ),
            ),
            error: (_, _) => _buildLoadError(),
          );
          final albumCount = albumsAsync.valueOrNull?.length;
          return EchoScaffold(
            topBar: EchoTopBar.back(
              context: context,
              title: '所有专辑',
              subtitle: albumCount == null ? null : '$albumCount 张专辑',
              actions: [
                if (showPicker)
                  EchoButton.ghost(
                    pill: true,
                    label: 'A–Z',
                    semanticLabel: '按首字母跳转',
                    onPressed: _chooseTag,
                  ),
              ],
            ),
            body: body,
          );
        },
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    _AlbumRow row,
    int columns,
    bool allowFullText,
  ) {
    final inset = context.echoPageHorizontalPadding;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (row.startsGroup) EchoLibrarySectionLabel(label: row.tag),
        Padding(
          padding: EdgeInsets.fromLTRB(
            inset,
            context.echoSpacing.xs,
            inset,
            context.echoSpacing.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var slot = 0; slot < columns; slot++) ...[
                if (slot > 0) SizedBox(width: context.echoSpacing.sm),
                Expanded(
                  child: slot < row.albums.length
                      ? EchoAlbumTile(
                          album: row.albums[slot],
                          heroTag: _coverTag(row.albums[slot]),
                          allowFullText: allowFullText,
                          onPressed: () =>
                              _openAlbum(context, row.albums[slot]),
                          onLongPress: () => showAlbumOptionsSheet(
                            context: context,
                            ref: ref,
                            album: row.albums[slot],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLoadError() => EchoErrorState(
    title: '专辑加载失败',
    description: '请检查网络或服务器状态后重试。',
    actionLabel: '重试',
    onAction: () => ref.invalidate(allAlbumsProvider),
  );

  String _coverTag(Album album) => 'library-album-${album.id}';

  void _openAlbum(BuildContext context, Album album) {
    Navigator.of(context).push<void>(
      EchoPageRoute<void>(
        context: context,
        builder: (_) => AlbumDetailPage(
          albumId: album.id,
          initialAlbum: album,
          heroTag: _coverTag(album),
        ),
      ),
    );
  }
}
