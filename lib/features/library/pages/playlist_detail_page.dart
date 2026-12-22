import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/network_error_notifier.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/playlist.dart';
import '../../../data/models/song.dart';
import '../../../data/sources/subsonic_api_client.dart';
import '../../../providers/api_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/metadata_cache_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/playlist_provider.dart';
import '../../../providers/home_pins_provider.dart';
import '../../../widgets/echo_artwork.dart';
import '../../../widgets/echo_media_actions.dart';
import '../../../widgets/song_list_item.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../discover/pages/search_page.dart';
import '../../player/widgets/song_options_sheet.dart';
import '../utils/library_sorting.dart';
import '../widgets/media_detail_components.dart';
import '../widgets/media_detail_scaffold.dart';
import '../widgets/playlist_manage_dialogs.dart';
import '../widgets/playlist_options_sheet.dart';
import '../widgets/playlist_search.dart';

class PlaylistDetailPage extends ConsumerStatefulWidget {
  const PlaylistDetailPage({
    super.key,
    required this.playlistId,
    this.initialPlaylist,
    this.heroTag,
  });

  final String playlistId;
  final Playlist? initialPlaylist;
  final Object? heroTag;

  @override
  ConsumerState<PlaylistDetailPage> createState() => _PlaylistDetailPageState();
}

class _PlaylistDetailPageState extends ConsumerState<PlaylistDetailPage> {
  SongSortOption _sortOption = SongSortOption.defaultOrder;
  final Set<int> _selectedSongIndexes = <int>{};
  bool _selectionMode = false;
  final _scrollController = ItemScrollController();
  double _leadingEdge = 0;
  Set<int> _pendingRemoval = const {};
  bool get _isRemovingSongs => _pendingRemoval.isNotEmpty;
  int? _selectionRevision;
  bool _selectionResetScheduled = false;
  int _mutationGeneration = 0;

  @override
  void didUpdateWidget(covariant PlaylistDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlistId == widget.playlistId) return;
    _mutationGeneration++;
    _selectionMode = false;
    _selectedSongIndexes.clear();
    _pendingRemoval = const {};
    _selectionRevision = null;
    _selectionResetScheduled = false;
  }

  String? _coverArtId(Playlist? playlist) {
    // Follow the tapped row (including refreshes after edits). A direct link
    // has no row to match and should not have to load the playlist list.
    final initial = widget.initialPlaylist;
    if (initial == null || initial.id != widget.playlistId) {
      return playlist?.coverArt;
    }
    final summary = ref.watch(
      playlistsProvider.select(
        (state) => state.valueOrNull
            ?.where((item) => item.id == initial.id)
            .firstOrNull,
      ),
    );
    final cover = (summary ?? initial).coverArt?.trim() ?? '';
    return cover.isEmpty ? playlist?.coverArt : cover;
  }

  @override
  Widget build(BuildContext context) {
    final playlistAsync = ref.watch(playlistDetailProvider(widget.playlistId));
    final loadFailed = ref.watch(
      playlistDetailLoadFailedProvider(widget.playlistId),
    );
    final currentPlaylist = playlistAsync.valueOrNull;
    final playlist =
        currentPlaylist ??
        (playlistAsync.isLoading ? widget.initialPlaylist : null);
    final coverArtId = _coverArtId(playlist);
    _scheduleSelectionResetIfStale(currentPlaylist);
    final hasActiveLibrary = ref.watch(
      authStateProvider.select((state) {
        return (state.currentLibrary?.id ?? '').isNotEmpty;
      }),
    );
    final currentSongCount = currentPlaylist?.songs?.length ?? 0;
    final allSongsSelected =
        currentSongCount > 0 &&
        _selectedSongIndexes.length == currentSongCount &&
        _selectedSongIndexes.every(
          (originalIndex) => originalIndex < currentSongCount,
        );
    final selectionMode = _selectionMode && !_isRemovingSongs;
    final topBar = selectionMode
        ? EchoTopBar(
            title: '已选 ${_selectedSongIndexes.length} 首',
            leading: EchoIconButton(
              icon: AppIcons.close,
              label: '退出歌曲管理',
              onPressed: _isRemovingSongs ? null : _exitSelectionMode,
            ),
            actions: <Widget>[
              EchoIconButton(
                icon: allSongsSelected ? AppIcons.clearAll : AppIcons.selectAll,
                label: allSongsSelected ? '取消全选歌曲' : '全选歌曲',
                selected: allSongsSelected,
                onPressed:
                    currentPlaylist == null ||
                        currentSongCount == 0 ||
                        _isRemovingSongs
                    ? null
                    : () => _toggleSelectAll(currentPlaylist),
              ),
            ],
          )
        : null;
    final actions = <Widget>[
      if (currentPlaylist != null && currentSongCount > 0)
        EchoIconButton(
          icon: AppIcons.search,
          label: '歌单内搜索',
          onPressed: _isRemovingSongs ? null : () => _search(currentPlaylist),
        ),
      EchoIconButton(
        icon: AppIcons.selectAll,
        label: '管理歌单歌曲',
        onPressed:
            currentPlaylist == null || currentSongCount == 0 || _isRemovingSongs
            ? null
            : () => _enterSelectionMode(currentPlaylist),
      ),
      EchoIconButton(
        icon: AppIcons.sort,
        label: '歌曲排序：${_sortOption.label}',
        onPressed: currentPlaylist == null || _isRemovingSongs
            ? null
            : _selectSortOption,
      ),
      EchoIconButton(
        icon: AppIcons.more,
        label: '歌单操作',
        onPressed: currentPlaylist == null || _isRemovingSongs
            ? null
            : () => _showPlaylistActions(currentPlaylist, hasActiveLibrary),
      ),
    ];

    return PopScope<void>(
      canPop: !selectionMode,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _selectionMode && !_isRemovingSongs) {
          _exitSelectionMode();
        }
      },
      child: VisibleRemoteRetryScope(
        debugLabel: 'playlist_detail_page',
        isLoading: playlistAsync.isLoading,
        requestKey: widget.playlistId,
        shouldRetry: (ref) => loadFailed || playlistAsync.hasError,
        onRetry: (ref) =>
            ref.invalidate(playlistDetailProvider(widget.playlistId)),
        child: MediaDetailScaffold(
          category: '歌单',
          name: playlist?.name,
          selectionBar: topBar,
          actions: actions,
          loadingView: playlist == null && playlistAsync.isLoading
              ? const MediaDetailLoadingView()
              : null,
          bottomBar: selectionMode && currentPlaylist != null
              ? _PlaylistSelectionBar(
                  selectedCount: _selectedSongIndexes.length,
                  removing: _isRemovingSongs,
                  onRemove: _selectedSongIndexes.isEmpty
                      ? null
                      : () => _confirmBatchRemoval(currentPlaylist),
                )
              : null,
          bodyBuilder: (titleKey) {
            if (playlist == null) {
              return loadFailed || playlistAsync.hasError
                  ? EchoErrorState(
                      title: '歌单加载失败',
                      description: '无法读取歌单详情。请检查网络后重试。',
                      actionLabel: '重试',
                      onAction: _retry,
                    )
                  : const EchoEmptyState(
                      title: '歌单不存在',
                      description: '这个歌单可能已经被删除，或当前服务器不再提供它。',
                      icon: AppIcons.playlist,
                    );
            }

            final entries =
                _sortPlaylistEntries(
                      currentPlaylist?.songs ?? const <Song>[],
                      _sortOption,
                    )
                    .where(
                      (entry) => !_pendingRemoval.contains(entry.originalIndex),
                    )
                    .toList();
            final songs = entries
                .map((entry) => entry.song)
                .toList(growable: false);
            final source = '歌单 · ${playlist.name}';
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1400),
                child: EchoScrollBody(
                  builder: (context, view) {
                    _leadingEdge = view.alignment;
                    return ScrollablePositionedList.builder(
                      key: ValueKey(playlist.id),
                      itemScrollController: _scrollController,
                      padding: EdgeInsets.only(top: view.top),
                      // Index 0 is the identity header, and the last item clears the mini player.
                      itemCount: songs.length + 2,
                      itemBuilder: (context, item) {
                        if (item == 0) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _PlaylistIdentityHeader(
                                playlist: playlist,
                                coverArtId: coverArtId,
                                songCount: currentPlaylist == null
                                    ? playlist.songCount
                                    : songs.length,
                                titleKey: titleKey,
                                heroTag: widget.heroTag,
                                onDownload:
                                    hasActiveLibrary &&
                                        songs.isNotEmpty &&
                                        !selectionMode &&
                                        !_isRemovingSongs
                                    ? () => _downloadPlaylist(
                                        playlist.name,
                                        songs,
                                      )
                                    : null,
                                onPlay: songs.isEmpty
                                    ? null
                                    : () => ref
                                          .read(playerProvider.notifier)
                                          .playQueue(
                                            songs,
                                            sourceLabel: source,
                                          ),
                              ),
                              if (currentPlaylist == null)
                                Padding(
                                  padding: EdgeInsets.all(
                                    context.echoSpacing.md,
                                  ),
                                  child: const MediaDetailTracksSkeleton(),
                                )
                              else ...[
                                if (loadFailed)
                                  Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      context.echoSpacing.md,
                                      context.echoSpacing.md,
                                      context.echoSpacing.md,
                                      0,
                                    ),
                                    child: MediaLoadNotice(
                                      message: '网络连接异常，当前可能显示缓存的歌单内容。',
                                      onRetry: _retry,
                                    ),
                                  ),
                                EchoSectionHeader(
                                  title: '歌曲',
                                  description: selectionMode
                                      ? '轻触歌曲选择要从歌单移除的条目'
                                      : songs.isEmpty
                                      ? '歌单中暂时没有歌曲'
                                      : '${songs.length} 首 · ${_sortOption.label}',
                                  padding: EdgeInsets.fromLTRB(
                                    context.echoSpacing.md,
                                    context.echoSpacing.lg,
                                    context.echoSpacing.md,
                                    context.echoSpacing.xs,
                                  ),
                                ),
                                if (songs.isEmpty && !_isRemovingSongs)
                                  EchoEmptyState(
                                    title: '歌单还是空的',
                                    description: '通过歌曲操作菜单把喜欢的内容加入这个歌单。',
                                    icon: AppIcons.playlistAdd,
                                    padding: EdgeInsets.all(
                                      context.echoSpacing.lg,
                                    ),
                                    actionLabel: '搜索音乐库',
                                    onAction: () =>
                                        Navigator.of(context).push<void>(
                                          EchoPageRoute<void>(
                                            context: context,
                                            builder: (_) => const SearchPage(),
                                          ),
                                        ),
                                  ),
                              ],
                            ],
                          );
                        }
                        if (item > songs.length) {
                          return SizedBox(
                            key: const ValueKey<String>(
                              'playlist-detail-bottom-spacer',
                            ),
                            height:
                                context.echoSpacing.xxl +
                                (selectionMode
                                    ? 0
                                    : context.echoShellBottomObstruction),
                          );
                        }
                        final index = item - 1;
                        final entry = entries[index];
                        return SongListItem(
                          key: ValueKey<String>(
                            'playlist-song-${entry.originalIndex}',
                          ),
                          song: entry.song,
                          index: index,
                          variant: SongListItemVariant.standard,
                          selectionMode: selectionMode,
                          selected: _selectedSongIndexes.contains(
                            entry.originalIndex,
                          ),
                          onToggleSelected: () => _toggleSongSelection(
                            playlist,
                            entry.originalIndex,
                          ),
                          onTap: () => ref
                              .read(playerProvider.notifier)
                              .playQueue(
                                songs,
                                startIndex: index,
                                sourceLabel: source,
                              ),
                          onLongPress: () => _enterSelectionMode(
                            playlist,
                            originalIndex: entry.originalIndex,
                          ),
                          onMorePressed: () =>
                              _showSongActions(playlist, entry),
                        );
                      },
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _search(Playlist playlist) async {
    final songs = _sortPlaylistEntries(
      playlist.songs!,
      _sortOption,
    ).map((entry) => entry.song).toList();
    final libraryId = ref.read(activeLibraryProvider)?.id;
    final choice = await searchPlaylist(context, songs);
    if (!mounted ||
        choice == null ||
        libraryId != ref.read(activeLibraryProvider)?.id) {
      return;
    }
    final current = ref
        .read(playlistDetailProvider(widget.playlistId))
        .valueOrNull;
    if (current == null ||
        _playlistRevision(current) != _playlistRevision(playlist)) {
      ToastNotifier.show('歌单内容已更新，请重新搜索');
      return;
    }
    if (_scrollController.isAttached) {
      _scrollController.jumpTo(
        index: choice.index + 1,
        alignment: _leadingEdge + (1 - _leadingEdge) * .25,
      );
    }
    if (choice.play) {
      await ref
          .read(playerProvider.notifier)
          .playQueue(
            songs,
            startIndex: choice.index,
            sourceLabel: '歌单 · ${playlist.name}',
          );
    }
  }

  Future<void> _selectSortOption() async {
    final option = await showMediaSongSortSheet(
      context: context,
      current: _sortOption,
    );
    if (!mounted || option == null || option == _sortOption) return;
    setState(() => _sortOption = option);
  }

  void _retry() {
    ref.invalidate(playlistDetailProvider(widget.playlistId));
  }

  void _enterSelectionMode(Playlist playlist, {int? originalIndex}) {
    if (_isRemovingSongs ||
        (playlist.songs?.isEmpty ?? true) ||
        playlist.id != widget.playlistId) {
      return;
    }
    final revision = _playlistRevision(playlist);
    setState(() {
      if (_selectionRevision != revision) {
        _selectedSongIndexes.clear();
      }
      _selectionMode = true;
      _selectionRevision = revision;
      if (originalIndex != null) {
        _selectedSongIndexes.add(originalIndex);
      }
    });
  }

  void _exitSelectionMode() {
    if (_isRemovingSongs) return;
    setState(() {
      _selectionMode = false;
      _selectedSongIndexes.clear();
      _selectionRevision = null;
    });
  }

  void _toggleSongSelection(Playlist playlist, int originalIndex) {
    if (_isRemovingSongs) return;
    if (!_selectionMatches(playlist)) {
      _resetStaleSelection();
      return;
    }
    setState(() {
      if (!_selectedSongIndexes.add(originalIndex)) {
        _selectedSongIndexes.remove(originalIndex);
      }
    });
  }

  void _toggleSelectAll(Playlist playlist) {
    if (_isRemovingSongs) return;
    if (!_selectionMatches(playlist)) {
      _resetStaleSelection();
      return;
    }
    final songCount = playlist.songs?.length ?? 0;
    setState(() {
      final allSelected =
          songCount > 0 && _selectedSongIndexes.length == songCount;
      if (allSelected) {
        _selectedSongIndexes.clear();
      } else {
        _selectedSongIndexes
          ..clear()
          ..addAll(Iterable<int>.generate(songCount));
      }
    });
  }

  Future<void> _showSongActions(Playlist playlist, _PlaylistSongEntry entry) {
    return showSongOptionsSheet(
      context: context,
      song: entry.song,
      extraActions: <SongOptionsExtraAction>[
        SongOptionsExtraAction(
          icon: AppIcons.removeCircle,
          title: '从歌单移除',
          isDestructive: true,
          onPressed: () => _removeSongEntries(
            playlist: playlist,
            originalIndexes: <int>[entry.originalIndex],
            successMessage: '已从歌单移除《${entry.song.title}》',
          ),
        ),
      ],
    );
  }

  Future<void> _confirmBatchRemoval(Playlist playlist) async {
    if (_selectedSongIndexes.isEmpty || _isRemovingSongs) return;
    if (!_selectionMatches(playlist)) {
      _resetStaleSelection();
      return;
    }
    final count = _selectedSongIndexes.length;
    final confirmed = await showEchoBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '移除歌曲',
        subtitle: '只会修改当前歌单，不会删除音乐文件。',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '确定从「${playlist.name}」中移除选中的 $count 首歌曲吗？',
              style: sheetContext.echoTypography.body.copyWith(
                color: sheetContext.echoColors.muted,
              ),
            ),
            SizedBox(height: sheetContext.echoSpacing.lg),
            Row(
              children: <Widget>[
                Expanded(
                  child: EchoButton.secondary(
                    label: '取消',
                    onPressed: () => Navigator.of(sheetContext).pop(false),
                  ),
                ),
                SizedBox(width: sheetContext.echoSpacing.sm),
                Expanded(
                  child: EchoButton.destructive(
                    label: '移除',
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    if (_selectedSongIndexes.isEmpty || !_selectionMatchesLatest(playlist)) {
      _resetStaleSelection();
      return;
    }
    await _removeSongEntries(
      playlist: playlist,
      originalIndexes: Set<int>.of(_selectedSongIndexes),
      successMessage: '已移除 $count 首歌曲',
    );
  }

  Future<void> _removeSongEntries({
    required Playlist playlist,
    required Iterable<int> originalIndexes,
    required String successMessage,
  }) async {
    if (_isRemovingSongs || playlist.id != widget.playlistId) return;
    final latestPlaylist = ref
        .read(playlistDetailProvider(playlist.id))
        .valueOrNull;
    if (latestPlaylist == null ||
        _playlistRevision(latestPlaylist) != _playlistRevision(playlist)) {
      _resetStaleSelection();
      return;
    }
    final repository = ref.read(playlistRepositoryProvider);
    if (repository == null) {
      NetworkErrorNotifier.show('未选择音乐库');
      return;
    }
    final cache = ref.read(metadataCacheRepositoryProvider);
    final libraryId = ref.read(authStateProvider).currentLibrary?.id ?? '';

    final songCount = latestPlaylist.songs?.length ?? 0;
    final indexes =
        originalIndexes
            .where((index) => index >= 0 && index < songCount)
            .toSet()
            .toList()
          ..sort((left, right) => right.compareTo(left));
    if (indexes.isEmpty) return;

    final mutationToken = ++_mutationGeneration;
    final container = ProviderScope.containerOf(context, listen: false);
    final originalLibrary = container.read(activeLibraryProvider)?.id;
    setState(() => _pendingRemoval = indexes.toSet());
    // The API can only append, not reinsert at an index. Defer the write so
    // undo preserves ordering and duplicate occurrences without rewriting
    // unrelated tracks on the server. Leaving the page doesn't cancel a write.
    var undo = false;
    final message = showEchoMessage(
      context,
      successMessage,
      duration: const Duration(seconds: 4),
      actionLabel: '撤销',
      onAction: () => undo = true,
    );
    await message.closed;
    try {
      bool sameLibrary() =>
          originalLibrary == container.read(activeLibraryProvider)?.id;
      if (undo || !sameLibrary()) {
        if (!undo) ToastNotifier.show('音乐库已切换，已取消移除');
        if (_isCurrentMutation(mutationToken, playlist.id)) {
          setState(() => _pendingRemoval = const {});
          _exitSelectionMode();
        }
        return;
      }
      await container.read(ensureActiveAddressProvider)();
      // Indexes can become stale while the undo notification is visible,
      // including when another device edits a shared playlist.
      final current = sameLibrary()
          ? await repository.getPlaylist(playlist.id)
          : null;
      if (current == null ||
          !sameLibrary() ||
          _playlistRevision(current) != _playlistRevision(latestPlaylist)) {
        if (_isCurrentMutation(mutationToken, playlist.id)) {
          setState(() => _pendingRemoval = const {});
          _resetStaleSelection();
        } else {
          ToastNotifier.show('歌单内容已变化，已取消移除');
        }
        if (sameLibrary()) {
          container.invalidate(playlistDetailProvider(playlist.id));
        }
        return;
      }
      await repository.updatePlaylist(
        playlistId: playlist.id,
        songIndexesToRemove: indexes,
      );
      if (libraryId.isNotEmpty) {
        try {
          await cache.cachePlaylistSongRemoval(
            libraryId: libraryId,
            playlist: latestPlaylist,
            removedIndexes: indexes.toSet(),
          );
        } catch (error, stackTrace) {
          Logger.warnWithTag(
            'PLAYLIST',
            'failed to repair playlist caches after song removal',
            error,
          );
          Logger.debugWithTag(
            'PLAYLIST',
            'playlist cache repair stackTrace',
            null,
            stackTrace,
          );
          try {
            await cache.clearPlaylistCaches(libraryId, playlist.id);
          } catch (clearError) {
            Logger.warnWithTag(
              'PLAYLIST',
              'failed to clear stale playlist caches',
              clearError,
            );
          }
        }
      }
      container.invalidate(playlistsProvider);
      container.invalidate(playlistDetailProvider(playlist.id));
      if (!_isCurrentMutation(mutationToken, playlist.id)) return;
      setState(() {
        _pendingRemoval = const {};
        _selectionMode = false;
        _selectedSongIndexes.clear();
        _selectionRevision = null;
      });
    } catch (error) {
      if (_isCurrentMutation(mutationToken, playlist.id)) {
        setState(() => _pendingRemoval = const {});
      }
      if (error is SubsonicException && error.code == 50) {
        NetworkErrorNotifier.show('无权修改该歌单，或该歌单不支持移除歌曲');
      } else if (error is SubsonicException) {
        final message = error.message.trim();
        NetworkErrorNotifier.show(
          message.isEmpty ? '服务器拒绝移除歌曲' : '移除失败：$message',
        );
      } else {
        NetworkErrorNotifier.show('网络异常，移除失败');
      }
    }
  }

  bool _selectionMatches(Playlist playlist) {
    return _selectionMode &&
        playlist.id == widget.playlistId &&
        _selectionRevision == _playlistRevision(playlist);
  }

  bool _selectionMatchesLatest(Playlist snapshot) {
    if (!_selectionMatches(snapshot)) return false;
    final latest = ref.read(playlistDetailProvider(snapshot.id)).valueOrNull;
    return latest != null && _selectionRevision == _playlistRevision(latest);
  }

  void _scheduleSelectionResetIfStale(Playlist? playlist) {
    final selectionRevision = _selectionRevision;
    if (!_selectionMode ||
        selectionRevision == null ||
        playlist == null ||
        playlist.id != widget.playlistId ||
        _playlistRevision(playlist) == selectionRevision ||
        _selectionResetScheduled) {
      return;
    }

    final playlistId = widget.playlistId;
    _selectionResetScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _selectionResetScheduled = false;
      if (!mounted ||
          widget.playlistId != playlistId ||
          !_selectionMode ||
          _selectionRevision != selectionRevision) {
        return;
      }
      final latest = ref.read(playlistDetailProvider(playlistId)).valueOrNull;
      if (latest == null || _playlistRevision(latest) == selectionRevision) {
        return;
      }
      _resetStaleSelection();
    });
  }

  void _resetStaleSelection() {
    if (!mounted) return;
    final hadSelectionMode = _selectionMode;
    setState(() {
      _selectionMode = false;
      _selectedSongIndexes.clear();
      _selectionRevision = null;
    });
    if (hadSelectionMode) {
      ToastNotifier.show('歌单内容已更新，请重新选择');
    } else {
      ToastNotifier.show('歌单内容已更新，请重试');
    }
  }

  bool _isCurrentMutation(int token, String playlistId) {
    return mounted &&
        widget.playlistId == playlistId &&
        _mutationGeneration == token;
  }

  Future<void> _showPlaylistActions(
    Playlist playlist,
    bool hasActiveLibrary,
  ) async {
    final sortedSongs = sortSongs(
      playlist.songs ?? const <Song>[],
      _sortOption,
    );
    final action = await showPlaylistOptionsSheet(
      context: context,
      playlist: playlist,
      canDownload: hasActiveLibrary,
      hasSongs: sortedSongs.isNotEmpty,
    );
    if (!mounted || action == null) return;
    await _onMoreActionSelected(playlist, action, sortedSongs);
  }

  Future<void> _onMoreActionSelected(
    Playlist playlist,
    PlaylistOptionsAction action,
    List<Song> songs,
  ) async {
    switch (action) {
      case PlaylistOptionsAction.download:
        await _downloadPlaylist(playlist.name, songs);
      case PlaylistOptionsAction.addToQueue:
        _addPlaylistToQueue(songs);
      case PlaylistOptionsAction.edit:
        await _editPlaylist(playlist);
      case PlaylistOptionsAction.delete:
        await _deletePlaylist(playlist);
    }
  }

  Future<void> _downloadPlaylist(String name, List<Song> songs) async {
    if (songs.isEmpty) {
      NetworkErrorNotifier.show('歌单暂无可用歌曲');
      return;
    }
    final libraryId = ref.read(authStateProvider).currentLibrary?.id ?? '';
    if (libraryId.isEmpty) {
      NetworkErrorNotifier.show('未选择音乐库');
      return;
    }

    await ref
        .read(downloadServiceProvider)
        .enqueuePlaylist(
          songs,
          libraryId: libraryId,
          playlistId: widget.playlistId,
          name: name,
        );
    if (mounted) {
      ToastNotifier.show(
        '已添加 ${songs.length} 首歌曲到本机下载队列',
        kind: EchoMessageKind.success,
      );
    }
  }

  void _addPlaylistToQueue(List<Song> songs) {
    if (songs.isEmpty) {
      NetworkErrorNotifier.show('歌单暂无可用歌曲');
      return;
    }
    ref.read(playerProvider.notifier).addAllToQueue(songs);
    ToastNotifier.show(
      '已添加 ${songs.length} 首到播放队尾',
      kind: EchoMessageKind.success,
    );
  }

  Future<void> _editPlaylist(Playlist playlist) async {
    final repository = ref.read(playlistRepositoryProvider);
    if (repository == null) {
      NetworkErrorNotifier.show('未选择音乐库');
      return;
    }

    final formResult = await showPlaylistFormDialog(
      context: context,
      title: '修改歌单',
      confirmText: '保存',
      initialName: playlist.name,
      initialComment: playlist.comment ?? '',
      initialPublic: playlist.public,
    );
    if (formResult == null) return;
    final currentComment = (playlist.comment ?? '').trim();
    if (formResult.name == playlist.name &&
        formResult.comment == currentComment &&
        formResult.isPublic == playlist.public) {
      return;
    }

    try {
      await ref.read(ensureActiveAddressProvider)();
      final pins = ref.read(currentHomePinsProvider.notifier);
      await repository.updatePlaylist(
        playlistId: playlist.id,
        name: formResult.name,
        comment: formResult.comment,
        public: formResult.isPublic,
      );
      pins.updatePlaylist(playlist.id, name: formResult.name);
      ref.invalidate(playlistsProvider);
      ref.invalidate(playlistDetailProvider(playlist.id));
      if (mounted) {
        ToastNotifier.show(
          '已更新歌单「${formResult.name}」',
          kind: EchoMessageKind.success,
        );
      }
    } catch (_) {
      NetworkErrorNotifier.show('网络异常，修改失败');
    }
  }

  Future<void> _deletePlaylist(Playlist playlist) async {
    final repository = ref.read(playlistRepositoryProvider);
    if (repository == null) {
      NetworkErrorNotifier.show('未选择音乐库');
      return;
    }

    final confirmed = await showDeletePlaylistConfirmDialog(
      context: context,
      playlistName: playlist.name,
    );
    if (!confirmed || !mounted) return;

    try {
      await ref.read(ensureActiveAddressProvider)();
      final pins = ref.read(currentHomePinsProvider.notifier);
      await repository.deletePlaylist(playlist.id);
      pins.updatePlaylist(playlist.id);
      ref.invalidate(playlistsProvider);
      ref.invalidate(playlistDetailProvider(playlist.id));
      if (mounted) {
        Navigator.of(context).pop();
        ToastNotifier.show(
          '已删除歌单「${playlist.name}」',
          kind: EchoMessageKind.success,
        );
      }
    } catch (_) {
      NetworkErrorNotifier.show('网络异常，删除失败');
    }
  }
}

class _PlaylistSongEntry {
  const _PlaylistSongEntry({required this.song, required this.originalIndex});

  final Song song;
  final int originalIndex;
}

int _playlistRevision(Playlist playlist) {
  final songs = playlist.songs ?? const <Song>[];
  return Object.hash(
    playlist.id,
    playlist.changed?.microsecondsSinceEpoch,
    playlist.songCount,
    playlist.duration,
    Object.hashAll(
      songs.map(
        (song) => Object.hash(
          song.id,
          song.title,
          song.artistId,
          song.albumId,
          song.duration,
        ),
      ),
    ),
  );
}

List<_PlaylistSongEntry> _sortPlaylistEntries(
  List<Song> songs,
  SongSortOption option,
) {
  final entries = List<_PlaylistSongEntry>.generate(
    songs.length,
    (index) => _PlaylistSongEntry(song: songs[index], originalIndex: index),
    growable: false,
  );
  if (option == SongSortOption.defaultOrder || entries.length < 2) {
    return entries;
  }

  entries.sort((left, right) {
    final comparison = compareSongsForSort(left.song, right.song, option);
    return comparison == 0
        ? left.originalIndex.compareTo(right.originalIndex)
        : comparison;
  });
  return entries;
}

class _PlaylistSelectionBar extends StatelessWidget {
  const _PlaylistSelectionBar({
    required this.selectedCount,
    required this.removing,
    required this.onRemove,
  });

  final int selectedCount;
  final bool removing;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final count = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('从当前歌单移除', style: context.echoTypography.title),
        SizedBox(height: context.echoSpacing.xxs),
        Text(
          '已选择 $selectedCount 首，不会删除音乐文件',
          style: context.echoTypography.metadata.copyWith(
            color: context.echoColors.muted,
          ),
        ),
      ],
    );

    EchoButton removeButton({required bool expand}) => EchoButton.destructive(
      label: removing ? '移除中…' : '移除选中',
      semanticLabel: '移除选中歌曲',
      leadingIcon: AppIcons.removeCircle,
      expand: expand,
      onPressed: removing ? null : onRemove,
    );

    return EchoSurface(
      level: EchoSurfaceLevel.surface,
      borderRadius: BorderRadius.zero,
      borderColor: context.echoColors.divider,
      padding: EdgeInsets.fromLTRB(
        context.echoPageHorizontalPadding,
        context.echoSpacing.xs,
        context.echoPageHorizontalPadding,
        context.echoSpacing.xs,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stack =
              constraints.maxWidth < 380 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.3;
          if (stack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                count,
                SizedBox(height: context.echoSpacing.xs),
                removeButton(expand: true),
              ],
            );
          }
          return Row(
            children: <Widget>[
              Expanded(child: count),
              SizedBox(width: context.echoSpacing.md),
              removeButton(expand: false),
            ],
          );
        },
      ),
    );
  }
}

class _PlaylistIdentityHeader extends StatelessWidget {
  const _PlaylistIdentityHeader({
    required this.playlist,
    required this.coverArtId,
    required this.songCount,
    required this.heroTag,
    required this.titleKey,
    required this.onPlay,
    required this.onDownload,
  });

  final Playlist playlist;
  final String? coverArtId;
  final int songCount;
  final Object? heroTag;
  final Key titleKey;
  final VoidCallback? onPlay;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final comment = playlist.comment?.trim();
    final owner = playlist.owner?.trim();

    return MediaDetailHeaderSurface(
      coverArtId: coverArtId,
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: context.echoSpacing.lg,
          horizontal: context.echoPageHorizontalPadding,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 680;
            final cover = SizedBox.square(
              dimension: wide ? 176 : 120,
              child: MediaDetailArtwork(
                coverArtId: coverArtId,
                semanticLabel: '${playlist.name} 封面',
                heroTag: heroTag,
                requestSize: playlistArtworkRequestSize,
              ),
            );
            final information = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  key: titleKey,
                  header: true,
                  child: Text(
                    playlist.name,
                    style: context.echoTypography.display,
                  ),
                ),
                if (comment != null && comment.isNotEmpty) ...<Widget>[
                  SizedBox(height: context.echoSpacing.xs),
                  Text(comment, style: context.echoTypography.body),
                ],
                SizedBox(height: context.echoSpacing.sm),
                Wrap(
                  spacing: context.echoSpacing.xs,
                  runSpacing: context.echoSpacing.xxs,
                  children: <Widget>[
                    Text(
                      '$songCount 首',
                      style: context.echoTypography.metadata.copyWith(
                        color: context.echoColors.muted,
                      ),
                    ),
                    Text(
                      playlist.durationString,
                      style: context.echoTypography.metadata.copyWith(
                        color: context.echoColors.muted,
                      ),
                    ),
                    if (owner != null && owner.isNotEmpty)
                      Text(
                        '创建者 $owner',
                        style: context.echoTypography.metadata.copyWith(
                          color: context.echoColors.muted,
                        ),
                      ),
                    Text(
                      playlist.public ? '公开歌单' : '私人歌单',
                      style: context.echoTypography.metadata.copyWith(
                        color: context.echoColors.muted,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: context.echoSpacing.lg),
                EchoMediaActions(
                  playLabel: '播放全部',
                  onPlay: onPlay,
                  secondaryActions: [
                    if (onDownload != null)
                      EchoMediaAction(
                        icon: AppIcons.downloadOutline,
                        label: '保存歌单到本机',
                        onPressed: onDownload,
                      ),
                  ],
                ),
              ],
            );

            if (!wide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  cover,
                  SizedBox(width: context.echoSpacing.md),
                  Expanded(child: information),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                cover,
                SizedBox(width: context.echoSpacing.xl),
                Expanded(child: information),
              ],
            );
          },
        ),
      ),
    );
  }
}
