import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/embed_service_config.dart';
import '../../../data/models/song.dart';
import '../../../data/sources/remote/embed_service_client.dart';
import '../../../providers/explore_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/offline_download_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../offline/pages/offline_download_status_page.dart';
import '../../offline/widgets/import_match_sheet.dart';
import '../../player/widgets/song_options_sheet.dart';
import 'explore_charts_sliver.dart';
import 'explore_metadata_actions.dart';
import 'explore_playlist_search.dart';
import 'explore_widgets.dart';

class ExploreSearchPanel extends ConsumerStatefulWidget {
  const ExploreSearchPanel({
    super.key,
    required this.query,
    required this.source,
    required this.searchType,
    required this.onSearchRequested,
    this.libraryMatch,
    this.drafting = false,
  });
  final String query;
  final String source;
  final ExploreSearchType searchType;
  final ExploreMetadataSearch onSearchRequested;
  final Widget? libraryMatch;
  final bool drafting;

  @override
  ConsumerState<ExploreSearchPanel> createState() => _ExploreSearchPanelState();
}

class _ExploreSearchPanelState extends ConsumerState<ExploreSearchPanel> {
  static const _logTag = 'EXPLORE';
  static const _sources = {
    'netease': '网易云音乐',
    'kuwo': '酷我音乐',
    'joox': 'JOOX',
    'bilibili': '哔哩哔哩',
  };
  final _scrollController = ScrollController();
  bool _searchScheduled = false;
  String? _resolvingSongId;
  bool _isBatchDownloading = false;
  int _playlistRefresh = 0;
  final Set<String> _submittingDownloadKeys = <String>{};

  // Selection mode
  final Set<String> _selectedSongIds = {};
  bool get _isSelectionMode => _selectedSongIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _scheduleSearch();
  }

  @override
  void didUpdateWidget(ExploreSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query ||
        widget.searchType != oldWidget.searchType ||
        widget.source != oldWidget.source) {
      _selectedSongIds.clear();
      _scheduleSearch();
    }
  }

  void _scheduleSearch() {
    if (_searchScheduled) return;
    _searchScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchScheduled = false;
      if (mounted) _search();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (widget.query.isNotEmpty &&
        _scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 200) {
      ref.read(exploreRemoteSearchProvider.notifier).loadNextPage();
    }
  }

  void _search() {
    final notifier = ref.read(exploreRemoteSearchProvider.notifier);
    if (widget.query.isEmpty ||
        widget.searchType == ExploreSearchType.playlist) {
      notifier.reset();
    } else {
      unawaited(
        notifier.search(
          keyword: widget.query,
          source: widget.source,
          type: widget.searchType,
        ),
      );
    }
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
  }

  String _searchTypeLabel(ExploreSearchType type) => switch (type) {
    ExploreSearchType.song => '歌曲',
    ExploreSearchType.artist => '歌手',
    ExploreSearchType.album => '专辑',
    ExploreSearchType.playlist => '歌单',
  };

  Future<void> _playPreview(Song song) async {
    final source = song.previewSource?.trim() ?? '';
    final trackId = song.previewTrackId?.trim() ?? '';
    if (source.isEmpty || trackId.isEmpty) {
      _showMessage('试听歌曲数据不完整，无法播放', kind: EchoMessageKind.error);
      return;
    }
    Logger.infoWithTag(
      _logTag,
      'playPreview start source=$source track=$trackId title="${song.title}"',
    );

    setState(() {
      _resolvingSongId = song.id;
    });

    try {
      await ref.read(playerProvider.notifier).playPreviewSong(song);
      Logger.infoWithTag(
        _logTag,
        'playPreview queued to player source=$source track=$trackId title="${song.title}"',
      );
    } catch (e) {
      Logger.errorWithTag(
        _logTag,
        'playPreview failed source=$source track=$trackId title="${song.title}"',
        e,
      );
      _showMessage('试听播放失败: $e', kind: EchoMessageKind.error);
    } finally {
      if (mounted && _resolvingSongId == song.id) {
        setState(() {
          _resolvingSongId = null;
        });
      }
    }
  }

  void _showPreviewActions(Song song) {
    unawaited(
      showSongOptionsSheet(
        context: context,
        song: song,
        onExploreMetadataSearch: widget.onSearchRequested,
      ),
    );
  }

  void _showMetadataActions(String name, ExploreSearchType type) {
    unawaited(
      showExploreMetadataActions(
        context,
        name: name,
        type: type,
        onSearch: widget.onSearchRequested,
      ),
    );
  }

  Future<void> _enqueuePreview(Song song, {bool force = false}) async {
    final downloadKey = _previewDownloadKey(song);
    if (_submittingDownloadKeys.contains(downloadKey)) return;

    final activeLibrary = ref.read(activeLibraryProvider);
    if (activeLibrary == null) {
      _showMessage('当前没有活跃音乐库', kind: EchoMessageKind.warning);
      return;
    }

    final config = EmbedServiceConfig.fromLibraryExtensions(
      activeLibrary.extensions,
    );
    setState(() => _submittingDownloadKeys.add(downloadKey));
    try {
      if (!force && !await confirmLibraryImport(context, song)) return;
      if (!mounted ||
          ref.read(activeLibraryProvider)?.id != activeLibrary.id ||
          ref.read(activeEmbedServiceConfigProvider) != config) {
        return;
      }
      Logger.infoWithTag(
        _logTag,
        'enqueue single start source=${song.previewSource} track=${song.previewTrackId} title="${song.title}" force=$force',
      );
      await ref
          .read(offlineDownloadServiceProvider)
          .enqueuePreviewSong(
            song: song,
            libraryId: activeLibrary.id,
            config: config,
            force: force,
          );
      Logger.infoWithTag(
        _logTag,
        'enqueue single success source=${song.previewSource} track=${song.previewTrackId}',
      );
      if (mounted && ref.read(activeLibraryProvider)?.id == activeLibrary.id) {
        showImportSubmitted(context);
      }
    } on ExistingEmbedJobException catch (e) {
      if (e.canRedownload && !force) {
        _showForceRedownloadDialog(song, e, activeLibrary.id);
      } else {
        _showMessage(e.toString());
      }
    } catch (e) {
      Logger.errorWithTag(
        _logTag,
        'enqueue single failed source=${song.previewSource} track=${song.previewTrackId} title="${song.title}"',
        e,
      );
      _showMessage('导入失败: $e', kind: EchoMessageKind.error);
    } finally {
      if (mounted) {
        setState(() => _submittingDownloadKeys.remove(downloadKey));
      }
    }
  }

  void _showForceRedownloadDialog(
    Song song,
    ExistingEmbedJobException job,
    String libraryId,
  ) {
    if (!mounted) return;
    showEchoBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '歌曲已存在',
        subtitle: '「${song.title}」：$job。',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '重新导入会替换队列中的现有任务。',
              style: context.echoTypography.body.copyWith(
                color: context.echoColors.muted,
              ),
            ),
            SizedBox(height: context.echoSpacing.lg),
            EchoButton.primary(
              label: '重新导入',
              expand: true,
              onPressed: () => Navigator.of(sheetContext).pop(true),
            ),
            SizedBox(height: context.echoSpacing.xs),
            EchoButton.ghost(
              label: '取消',
              expand: true,
              onPressed: () => Navigator.of(sheetContext).pop(false),
            ),
          ],
        ),
      ),
    ).then((confirmed) {
      if (confirmed == true &&
          mounted &&
          ref.read(activeLibraryProvider)?.id == libraryId) {
        _enqueuePreview(song, force: true);
      }
    });
  }

  Future<void> _enqueueSongs(
    List<Song> selected, {
    bool wholePage = false,
  }) async {
    if (selected.isEmpty) {
      _showMessage('没有选中的歌曲', kind: EchoMessageKind.warning);
      return;
    }

    final activeLibrary = ref.read(activeLibraryProvider);
    if (activeLibrary == null) {
      _showMessage('当前没有活跃音乐库', kind: EchoMessageKind.warning);
      return;
    }

    final confirm = await _confirmDownload(
      title: wholePage ? '导入本页所有歌曲' : '导入选中歌曲',
      description: '将这 ${selected.length} 首歌曲导入到我的曲库。',
      confirmLabel: '确认导入',
    );

    if (confirm != true ||
        !mounted ||
        ref.read(activeLibraryProvider)?.id != activeLibrary.id) {
      return;
    }

    final config = EmbedServiceConfig.fromLibraryExtensions(
      activeLibrary.extensions,
    );
    final service = ref.read(offlineDownloadServiceProvider);
    Logger.infoWithTag(
      _logTag,
      'batch enqueue start count=${selected.length} '
      'first="${selected.first.title}" last="${selected.last.title}"',
    );

    setState(() {
      _isBatchDownloading = true;
    });

    var success = 0;
    var duplicated = 0;
    var failed = 0;
    final failedDetails = <String>[];

    try {
      for (final song in selected) {
        try {
          await service.enqueuePreviewSong(
            song: song,
            libraryId: activeLibrary.id,
            config: config,
            refreshAfterSubmit: false,
          );
          success++;
        } on ExistingEmbedJobException {
          duplicated++;
        } catch (e) {
          failed++;
          if (failedDetails.length < 3) {
            failedDetails.add('${song.title}: $e');
          }
        }
      }
    } finally {
      if (success > 0) {
        await service.refreshNow(config: config, expectActivity: true);
      }
      if (mounted) {
        setState(() {
          _isBatchDownloading = false;
          _selectedSongIds.clear();
        });
      }
    }

    Logger.infoWithTag(
      _logTag,
      'batch enqueue end success=$success duplicated=$duplicated failed=$failed',
    );
    final detail = failedDetails.isEmpty ? '' : '\n${failedDetails.join('\n')}';
    final messageKind = failed == 0
        ? EchoMessageKind.success
        : success == 0
        ? EchoMessageKind.error
        : EchoMessageKind.warning;
    _showMessage(
      '批量导入：已提交 $success，已存在 $duplicated，失败 $failed$detail',
      kind: messageKind,
    );
  }

  void _showMessage(
    String message, {
    EchoMessageKind kind = EchoMessageKind.info,
  }) {
    if (!mounted) return;
    ToastNotifier.show(message, kind: kind);
  }

  Future<bool> _confirmDownload({
    required String title,
    required String description,
    required String confirmLabel,
  }) async {
    if (!mounted) return false;
    final result = await showEchoBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: title,
        subtitle: description,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            EchoButton.primary(
              label: confirmLabel,
              expand: true,
              leadingIcon: AppIcons.downloadOutline,
              onPressed: () => Navigator.of(sheetContext).pop(true),
            ),
            SizedBox(height: context.echoSpacing.xs),
            EchoButton.ghost(
              label: '取消',
              expand: true,
              onPressed: () => Navigator.of(sheetContext).pop(false),
            ),
          ],
        ),
      ),
    );
    return result == true;
  }

  @override
  Widget build(BuildContext context) {
    final remote = ref.watch(exploreRemoteSearchProvider);
    final libraryId = ref.watch(activeEmbedServiceConfigProvider).libraryId;
    final jobs = ref.watch(offlineDownloadJobsProvider).valueOrNull ?? const [];
    final queuedKeys = {
      for (final job in jobs)
        if (job.isActive && job.libraryId == libraryId)
          '${job.source}:${job.trackId}',
    };
    final source = widget.source;
    final type = widget.searchType;
    if (type == ExploreSearchType.playlist) {
      final config = ref.watch(activeEmbedServiceConfigProvider);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.echoPageHorizontalPadding,
            ),
            child: _sourceControls(source, type),
          ),
          Expanded(
            child: ExplorePlaylistSearch(
              key: ValueKey((
                widget.query,
                config.baseUrl,
                config.apiKey,
                config.libraryId,
                _playlistRefresh,
              )),
              query: widget.query,
              config: config,
            ),
          ),
        ],
      );
    }
    final restoreLabel = ref.watch(
      playerProvider.select((s) => s.isPreviewSession ? s.restoreLabel : null),
    );
    final localSongs = widget.query.isEmpty
        ? const <Song>[]
        : ref.watch(searchProvider(widget.query)).asData?.value.songs ??
              const <Song>[];
    final current =
        remote.query == widget.query &&
        remote.source == source &&
        remote.searchType == type;
    final loading =
        widget.query.isNotEmpty &&
        (!current || (remote.songs.isEmpty && remote.isLoading));
    final showResults = widget.query.isNotEmpty && current && !loading;
    final canLoadMoreMatches =
        showResults &&
        (type == ExploreSearchType.artist || type == ExploreSearchType.album) &&
        remote.hasMore &&
        !remote.isLoading &&
        remote.error == null;
    return VisibleRemoteRetryScope(
      debugLabel: 'external_search',
      isLoading: current && remote.isLoading,
      requestKey: (widget.query, source, type),
      shouldRetry: (_) => current && remote.error != null && !remote.isLoading,
      onRetry: (ref) =>
          ref.read(exploreRemoteSearchProvider.notifier).loadNextPage(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: EchoScrollBody(
                  builder: (context, view) => CustomScrollView(
                    controller: _scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      PinnedHeaderSliver(child: SizedBox(height: view.top)),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          context.echoPageHorizontalPadding,
                          0,
                          context.echoPageHorizontalPadding,
                          context.echoSpacing.xxl +
                              (_isSelectionMode || restoreLabel != null
                                  ? 0
                                  : context.echoShellBottomObstruction),
                        ),
                        sliver: SliverMainAxisGroup(
                          slivers: [
                            SliverToBoxAdapter(
                              child: EchoContentReveal(
                                loading: widget.libraryMatch == null,
                                skeleton: const SizedBox.shrink(),
                                child:
                                    widget.libraryMatch ??
                                    const SizedBox.shrink(),
                              ),
                            ),
                            SliverToBoxAdapter(
                              child: _sourceControls(source, type),
                            ),
                            if (widget.query.isEmpty && !widget.drafting)
                              ExploreChartsSliver(
                                onSongSelected: (title, artist) =>
                                    widget.onSearchRequested(
                                      '$title $artist',
                                      ExploreSearchType.song,
                                    ),
                                onArtistLongPress: (name) =>
                                    _showMetadataActions(
                                      name,
                                      ExploreSearchType.artist,
                                    ),
                              ),
                            SliverToBoxAdapter(
                              child: EchoContentReveal(
                                loading: loading || widget.drafting,
                                skeleton: const ExploreResultsLoading(),
                                child: widget.query.isEmpty
                                    ? const SizedBox.shrink()
                                    : remote.songs.isNotEmpty && current
                                    ? EchoSectionHeader(
                                        title: switch (type) {
                                          ExploreSearchType.artist => '歌手的歌曲',
                                          ExploreSearchType.album => '专辑曲目',
                                          ExploreSearchType.playlist => '歌单曲目',
                                          ExploreSearchType.song => '外部结果',
                                        },
                                        description:
                                            '${remote.songs.length} 首 · ${_sources[source] ?? source}',
                                        actionLabel: '导入本页',
                                        onAction: _isBatchDownloading
                                            ? null
                                            : () => _enqueueSongs(
                                                remote.songs,
                                                wholePage: true,
                                              ),
                                      )
                                    : current &&
                                          remote.error == null &&
                                          !loading
                                    ? EchoEmptyState(
                                        title: canLoadMoreMatches
                                            ? '本页暂无匹配歌曲'
                                            : '远程源暂无匹配歌曲',
                                        description: canLoadMoreMatches
                                            ? '可以继续查看当前来源的下一页。'
                                            : '尝试更换关键词、搜索类型或远程来源。',
                                        icon: AppIcons.cloudOff,
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ),
                            SliverAnimatedOpacity(
                              alwaysIncludeSemantics: true,
                              duration: context.echoMotion.resolve(
                                context,
                                context.echoMotion.scene,
                              ),
                              curve: context.echoMotion.sceneCurve,
                              opacity: showResults && remote.songs.isNotEmpty
                                  ? 1
                                  : 0,
                              sliver: SliverList.builder(
                                itemCount: showResults
                                    ? remote.songs.length
                                    : 0,
                                itemBuilder: (context, index) => _remoteSongRow(
                                  remote.songs[index],
                                  queuedKeys,
                                  localSongs,
                                ),
                              ),
                            ),
                            if (showResults &&
                                (remote.isLoading || remote.error != null))
                              SliverToBoxAdapter(
                                child: ExplorePaginationState(
                                  error: remote.error,
                                  loading: remote.isLoading,
                                  onRetry: () => ref
                                      .read(
                                        exploreRemoteSearchProvider.notifier,
                                      )
                                      .loadNextPage(),
                                ),
                              ),
                            if (canLoadMoreMatches)
                              SliverToBoxAdapter(
                                child: Center(
                                  child: EchoButton.ghost(
                                    label: '加载更多',
                                    onPressed: () => ref
                                        .read(
                                          exploreRemoteSearchProvider.notifier,
                                        )
                                        .loadNextPage(),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (restoreLabel != null && !_isSelectionMode)
            Padding(
              padding: EdgeInsets.fromLTRB(
                context.echoPageHorizontalPadding,
                0,
                context.echoPageHorizontalPadding,
                context.echoShellBottomObstruction,
              ),
              child: EchoActionRow(
                icon: AppIcons.restorePlayback,
                title: '返回之前的播放',
                subtitle: restoreLabel,
                onPressed: () =>
                    ref.read(playerProvider.notifier).restorePreviousQueue(),
              ),
            ),
          if (_isSelectionMode)
            Padding(
              padding: EdgeInsets.only(
                bottom: context.echoShellBottomObstruction,
              ),
              child: SafeArea(
                top: false,
                bottom: context.echoShellBottomObstruction == 0,
                child: ExploreSelectionBar(
                  selectedCount: _selectedSongIds.length,
                  downloading: _isBatchDownloading,
                  onCancel: () => setState(_selectedSongIds.clear),
                  onDownload: () => _enqueueSongs(
                    remote.songs
                        .where((song) => _selectedSongIds.contains(song.id))
                        .toList(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _chooseSource() async {
    final source = await showEchoBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '音乐来源',
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.64,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in _sources.entries)
                  EchoActionRow(
                    icon: AppIcons.headphones,
                    title: item.value,
                    selected: item.key == widget.source,
                    onPressed: () => Navigator.of(sheetContext).pop(item.key),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || source == null || source == widget.source) return;
    ref.read(exploreRemoteSourceProvider.notifier).state = source;
    if (widget.searchType == ExploreSearchType.playlist &&
        source != 'netease') {
      ref.read(exploreSearchTypeProvider.notifier).state =
          ExploreSearchType.song;
    }
  }

  Widget _sourceControls(String source, ExploreSearchType type) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Flexible(
            child: EchoButton.ghost(
              label: _sources[source] ?? source,
              semanticLabel: '选择音乐来源，${_sources[source] ?? source}',
              trailingIcon: AppIcons.chevronDown,
              onPressed: _chooseSource,
            ),
          ),
          if (widget.query.isNotEmpty) ...[
            const Spacer(),
            EchoIconButton(
              icon: AppIcons.refresh,
              label: '刷新探索结果',
              onPressed: () {
                setState(() {
                  _selectedSongIds.clear();
                  if (type == ExploreSearchType.playlist) _playlistRefresh++;
                });
                _search();
              },
            ),
          ],
        ],
      ),
      Wrap(
        spacing: context.echoSpacing.xs,
        runSpacing: context.echoSpacing.xxs,
        children: [
          for (final option in ExploreSearchType.values)
            if (option != ExploreSearchType.playlist || source == 'netease')
              ExploreFilterOption(
                label: _searchTypeLabel(option),
                selected: option == type,
                value: option,
                onSelected: (value) =>
                    ref.read(exploreSearchTypeProvider.notifier).state = value,
              ),
        ],
      ),
    ],
  );

  Widget _remoteSongRow(
    Song song,
    Set<String> queuedKeys,
    List<Song> localSongs,
  ) {
    final local = ImportMatches(song, localSongs).exact;
    final downloadKey = _previewDownloadKey(song);
    final isResolving = _resolvingSongId == song.id;
    final isSelected = _selectedSongIds.contains(song.id);
    return ExploreRemoteSongRow(
      song: song,
      selected: isSelected,
      selectionMode: _isSelectionMode,
      resolving: isResolving,
      downloadState: _submittingDownloadKeys.contains(downloadKey)
          ? ExploreRemoteDownloadState.submitting
          : queuedKeys.contains(downloadKey)
          ? ExploreRemoteDownloadState.queued
          : ExploreRemoteDownloadState.idle,
      onPressed: _isSelectionMode
          ? () => _toggleSelection(song.id)
          : () => _playPreview(song),
      onLongPress: () {
        setState(() => _selectedSongIds.add(song.id));
      },
      onToggleSelected: () => _toggleSelection(song.id),
      onMorePressed: () => _showPreviewActions(song),
      onMetadataLongPress: _showMetadataActions,
      onPlayLocal: local == null
          ? null
          : () => ref.read(playerProvider.notifier).playQueue([
              local,
            ], sourceLabel: '我的曲库'),
      onDownload: () => _enqueuePreview(song),
    );
  }

  void _toggleSelection(String songId) {
    setState(() {
      if (_selectedSongIds.contains(songId)) {
        _selectedSongIds.remove(songId);
      } else {
        _selectedSongIds.add(songId);
      }
    });
  }
}

String _previewDownloadKey(Song song) {
  final source = song.previewSource?.trim() ?? '';
  final trackId = song.previewTrackId?.trim() ?? '';
  return source.isNotEmpty && trackId.isNotEmpty ? '$source:$trackId' : song.id;
}
