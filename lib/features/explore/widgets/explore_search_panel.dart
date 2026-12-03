import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/embed_service_config.dart';
import '../../../data/models/song.dart';
import '../../../providers/explore_provider.dart';
import '../../../providers/gd_music_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/offline_download_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../player/widgets/song_options_sheet.dart';
import 'explore_widgets.dart';

class ExploreSearchPanel extends ConsumerStatefulWidget {
  const ExploreSearchPanel({
    super.key,
    required this.query,
    this.libraryMatch,
    this.drafting = false,
  });
  final String query;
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
  String? _resolvingSongId;
  bool _isBatchDownloading = false;
  final Set<String> _submittingDownloadKeys = <String>{};
  final Set<String> _queuedDownloadKeys = <String>{};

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
    if (widget.query != oldWidget.query) {
      _selectedSongIds.clear();
      _scheduleSearch();
    }
  }

  void _scheduleSearch() {
    final query = widget.query;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.query != query) return;
      _search();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      ref.read(exploreRemoteSearchProvider.notifier).loadNextPage();
    }
  }

  void _search() {
    final notifier = ref.read(exploreRemoteSearchProvider.notifier);
    if (widget.query.isEmpty) {
      notifier.reset();
      return;
    }
    unawaited(
      notifier.search(
        keyword: widget.query,
        source: ref.read(exploreRemoteSourceProvider),
        type: ref.read(exploreSearchTypeProvider),
      ),
    );
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
  }

  String _searchTypeLabel(ExploreSearchType type) => switch (type) {
    ExploreSearchType.song => '关键词',
    ExploreSearchType.artist => '歌手',
    ExploreSearchType.album => '专辑',
    ExploreSearchType.playlist => '歌单 ID',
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
      final gdClient = ref.read(gdMusicApiClientProvider);
      final resolved = await gdClient.resolveSongUrl(
        source: source,
        trackId: trackId,
      );

      String? coverUrl = song.previewCoverUrl;
      final picId = song.previewPicId;
      if ((coverUrl == null || coverUrl.isEmpty) &&
          picId != null &&
          picId.isNotEmpty) {
        coverUrl = await gdClient.resolveCoverUrl(source: source, picId: picId);
      }

      final playSong = song.copyWith(
        isPreview: true,
        previewStreamUrl: resolved.url,
        previewCoverUrl: coverUrl,
        previewQualityLabel: resolved.qualityLabel,
        previewRequestHeaders: resolved.requiredHeaders,
        bitRate: resolved.bitRateKbps,
        suffix: resolved.suffix ?? song.suffix,
      );

      if (!mounted || _resolvingSongId != song.id) return;
      await ref.read(playerProvider.notifier).playPreviewSong(playSong);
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
    unawaited(showSongOptionsSheet(context: context, song: song));
  }

  Future<void> _enqueuePreview(Song song, {bool force = false}) async {
    final downloadKey = _previewDownloadKey(song);
    if (_submittingDownloadKeys.contains(downloadKey) ||
        (!force && _queuedDownloadKeys.contains(downloadKey))) {
      return;
    }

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
      if (mounted) {
        setState(() => _queuedDownloadKeys.add(downloadKey));
      }
      _showMessage(
        force ? '已重新添加到离线下载队列' : '已添加到离线下载队列',
        kind: EchoMessageKind.success,
      );
    } catch (e) {
      Logger.errorWithTag(
        _logTag,
        'enqueue single failed source=${song.previewSource} track=${song.previewTrackId} title="${song.title}"',
        e,
      );
      if (e.toString().contains('已在离线队列中') && !force) {
        if (mounted) {
          setState(() => _queuedDownloadKeys.add(downloadKey));
        }
        _showForceRedownloadDialog(song);
      } else {
        _showMessage('下载失败: $e', kind: EchoMessageKind.error);
      }
    } finally {
      if (mounted) {
        setState(() => _submittingDownloadKeys.remove(downloadKey));
      }
    }
  }

  void _showForceRedownloadDialog(Song song) {
    if (!mounted) return;
    showEchoBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '歌曲已存在',
        subtitle: '「${song.title}」已在离线下载队列中。',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '重新下载会替换队列中的现有任务。',
              style: context.echoTypography.body.copyWith(
                color: context.echoColors.muted,
              ),
            ),
            SizedBox(height: context.echoSpacing.lg),
            EchoButton.primary(
              label: '重新下载',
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
      if (confirmed == true && mounted) {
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
      title: wholePage ? '下载本页所有歌曲' : '下载选中歌曲',
      description: '将这 ${selected.length} 首歌曲加入离线下载队列。',
      confirmLabel: '确认下载',
    );

    if (confirm != true || !mounted) return;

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
          );
          success++;
        } catch (e) {
          final errText = e.toString();
          if (errText.contains('已在离线队列中')) {
            duplicated++;
          } else {
            failed++;
            if (failedDetails.length < 3) {
              failedDetails.add('${song.title}: $errText');
            }
          }
        }
      }
    } finally {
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
      '批量下载完成：成功 $success，已存在 $duplicated，失败 $failed$detail',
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
    final source = ref.watch(exploreRemoteSourceProvider);
    final type = ref.watch(exploreSearchTypeProvider);
    final current =
        remote.query == widget.query &&
        remote.source == source &&
        remote.searchType == type;
    final loading =
        widget.query.isNotEmpty &&
        (!current || (remote.songs.isEmpty && remote.isLoading));
    final showResults = widget.query.isNotEmpty && current && !loading;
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
                child: CustomScrollView(
                  controller: _scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        context.echoPageHorizontalPadding,
                        0,
                        context.echoPageHorizontalPadding,
                        context.echoSpacing.xxl +
                            (_isSelectionMode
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
                          SliverToBoxAdapter(
                            child: EchoContentReveal(
                              loading: loading,
                              skeleton: const ExploreResultsLoading(),
                              child: widget.query.isEmpty
                                  ? EchoEmptyState(
                                      title: widget.drafting
                                          ? '准备搜索'
                                          : '探索外部音乐',
                                      description:
                                          type == ExploreSearchType.playlist
                                          ? '输入网易云歌单 ID，查看歌单中的歌曲。'
                                          : '输入关键词，从${_sources[source] ?? source}查找可试听的歌曲。',
                                      icon: AppIcons.discover,
                                    )
                                  : remote.songs.isNotEmpty && current
                                  ? EchoSectionHeader(
                                      title: '外部结果',
                                      description:
                                          '${remote.songs.length} 首 · ${_sources[source] ?? source}',
                                      actionLabel: '下载本页',
                                      onAction: _isBatchDownloading
                                          ? null
                                          : () => _enqueueSongs(
                                              remote.songs,
                                              wholePage: true,
                                            ),
                                    )
                                  : current && remote.error == null && !loading
                                  ? const EchoEmptyState(
                                      title: '远程源暂无匹配歌曲',
                                      description: '尝试更换关键词、搜索类型或远程来源。',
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
                              itemCount: showResults ? remote.songs.length : 0,
                              itemBuilder: (context, index) =>
                                  _remoteSongRow(remote.songs[index]),
                            ),
                          ),
                          if (showResults &&
                              (remote.isLoading || remote.error != null))
                            SliverToBoxAdapter(
                              child: ExplorePaginationState(
                                error: remote.error,
                                loading: remote.isLoading,
                                onRetry: () => ref
                                    .read(exploreRemoteSearchProvider.notifier)
                                    .loadNextPage(),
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

  Future<void> _showOptions(String source, ExploreSearchType type) async {
    await showEchoBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '外部探索',
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.64,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const EchoSectionHeader(title: '音乐来源'),
                for (final item in _sources.entries)
                  EchoActionRow(
                    icon: AppIcons.headphones,
                    title: item.value,
                    selected: item.key == source,
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      ref.read(exploreRemoteSourceProvider.notifier).state =
                          item.key;
                      if (type == ExploreSearchType.playlist &&
                          item.key != 'netease') {
                        ref.read(exploreSearchTypeProvider.notifier).state =
                            ExploreSearchType.song;
                      }
                      setState(_selectedSongIds.clear);
                      _search();
                    },
                  ),
                SizedBox(height: context.echoSpacing.md),
                const EchoSectionHeader(title: '搜索类型'),
                SizedBox(height: context.echoSpacing.xs),
                Wrap(
                  spacing: context.echoSpacing.xs,
                  runSpacing: context.echoSpacing.xs,
                  children: [
                    for (final option in ExploreSearchType.values)
                      if (option != ExploreSearchType.playlist ||
                          source == 'netease')
                        ExploreFilterOption(
                          label: _searchTypeLabel(option),
                          value: option,
                          selected: option == type,
                          onSelected: (value) {
                            Navigator.of(sheetContext).pop();
                            ref.read(exploreSearchTypeProvider.notifier).state =
                                value;
                            setState(_selectedSongIds.clear);
                            _search();
                          },
                        ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sourceControls(String source, ExploreSearchType type) => Row(
    children: [
      Expanded(
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: EchoButton.ghost(
            label: '${_sources[source] ?? source} · ${_searchTypeLabel(type)}',
            semanticLabel:
                '选择外部来源和搜索类型，${_sources[source] ?? source}，${_searchTypeLabel(type)}',
            trailingIcon: AppIcons.chevronDown,
            onPressed: () => _showOptions(source, type),
          ),
        ),
      ),
      if (widget.query.isNotEmpty)
        EchoIconButton(
          icon: AppIcons.refresh,
          label: '刷新探索结果',
          onPressed: () {
            setState(_selectedSongIds.clear);
            _search();
          },
        ),
    ],
  );

  Widget _remoteSongRow(Song song) {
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
          : _queuedDownloadKeys.contains(downloadKey)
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
