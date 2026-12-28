import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/network_error_notifier.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/playlist.dart';
import '../../../data/models/song.dart';
import '../../../data/repositories/music_repository.dart' show StarredResult;
import '../../../providers/api_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/playlist_provider.dart';
import '../../../providers/home_pins_provider.dart';
import '../../../widgets/cover_grid.dart';
import '../../../widgets/echo_artwork.dart';
import '../../settings/pages/app_settings_page.dart';
import '../widgets/library_assets_section.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import 'album_list_page.dart';
import 'artist_list_page.dart';
import 'playlist_detail_page.dart';
import 'song_list_page.dart';
import 'starred_page.dart';
import '../utils/library_sorting.dart';
import '../widgets/playlist_manage_dialogs.dart';
import '../widgets/playlist_options_sheet.dart';

class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return EchoScaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: EchoPageList(
            header: const SafeArea(
              bottom: false,
              child: EchoPageHeader(title: '我的', trailing: AppSettingsButton()),
            ),
            onRefresh: () async {
              await Future.wait([
                ref.refresh(playlistsProvider.future),
                ref.refresh(starredProvider.future),
                refreshLibraryListeningStats(ref),
              ]);
            },
            padding: EdgeInsets.fromLTRB(
              context.echoSpacing.md,
              context.echoSpacing.sm,
              context.echoSpacing.md,
              context.echoSpacing.xxl + context.echoShellBottomObstruction,
            ),
            children: [
              const LibraryListeningStatsBar(),
              SizedBox(height: context.echoSpacing.lg),
              const LibraryFavoritesSection(),
              SizedBox(height: context.echoSpacing.lg),
              const LibraryDownloadsSection(),
              SizedBox(height: context.echoSpacing.lg),
              const LibraryPlaylistsSection(),
              SizedBox(height: context.echoSpacing.xl),
              const LibraryBrowseSection(),
            ],
          ),
        ),
      ),
    );
  }
}

class LibraryFavoritesSection extends ConsumerWidget {
  const LibraryFavoritesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final starredAsync = ref.watch(starredProvider);
    return VisibleRemoteRetryScope(
      debugLabel: 'library_favorites',
      isLoading: starredAsync.isLoading,
      shouldRetry: (ref) =>
          ref.read(starredLoadFailedProvider) || starredAsync.hasError,
      onRetry: (ref) => ref.invalidate(starredProvider),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const EchoSectionHeader(title: '收藏'),
          SizedBox(height: context.echoSpacing.sm),
          starredAsync.whenEchoContent(
            skipLoadingOnRefresh: starredAsync.asData?.value.isEmpty == false,
            data: (starred) => _FavoriteShortcuts(starred),
            loading: () => const _LibraryRowsSkeleton(count: 3),
            error: (_, _) => EchoErrorState(
              title: '收藏加载失败',
              description: '无法读取收藏内容，请检查网络后重试。',
              actionLabel: '重试',
              onAction: () => ref.invalidate(starredProvider),
              padding: const EdgeInsets.all(24),
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoriteShortcuts extends StatelessWidget {
  const _FavoriteShortcuts(this.starred);

  final StarredResult starred;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final entries = [
      (
        title: '收藏歌曲',
        detail: '${starred.songs.length} 首',
        icon: AppIcons.heartOutline,
        tab: StarredTab.songs,
      ),
      (
        title: '收藏专辑',
        detail: '${starred.albums.length} 张',
        icon: AppIcons.albumOutline,
        tab: StarredTab.albums,
      ),
      (
        title: '收藏歌手',
        detail: '${starred.artists.length} 位',
        icon: AppIcons.profile,
        tab: StarredTab.artists,
      ),
    ];
    void open(StarredTab tab) {
      EchoHaptics.play(context, EchoHaptic.selection);
      _push(context, StarredPage(initialTab: tab));
    }

    return EchoCanvasGroup(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 280 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.3) {
            return Column(
              children: EchoCanvasGroup.wrapChildren(<Widget>[
                for (final entry in entries)
                  _LibraryDestinationRow(
                    icon: entry.icon,
                    title: entry.title,
                    detail: entry.detail,
                    onPressed: () => open(entry.tab),
                  ),
              ]),
            );
          }

          final corner = context.echoRadii.scene.topLeft;
          final direction = Directionality.of(context);
          return Row(
            children: [
              for (var i = 0; i < entries.length; i++)
                Expanded(
                  child: EchoCanvasGroupSlot(
                    borderRadius: BorderRadiusDirectional.horizontal(
                      start: i == 0 ? corner : Radius.zero,
                      end: i == entries.length - 1 ? corner : Radius.zero,
                    ).resolve(direction),
                    child: Builder(
                      builder: (slotContext) => EchoPressable(
                        semanticLabel:
                            '${entries[i].title}，${entries[i].detail}',
                        onPressed: () => open(entries[i].tab),
                        borderRadius: EchoCanvasGroupSlot.borderRadiusOf(
                          slotContext,
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: spacing.md),
                          child: Column(
                            children: [
                              Icon(
                                entries[i].icon,
                                size: 28,
                                color: slotContext.echoColors.ink,
                              ),
                              SizedBox(height: spacing.xs),
                              Text(
                                entries[i].title,
                                style: slotContext.echoTypography.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(height: spacing.xxs),
                              Text(
                                entries[i].detail,
                                style: slotContext.echoTypography.metadata,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class LibraryBrowseSection extends StatelessWidget {
  const LibraryBrowseSection({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EchoSectionHeader(title: '浏览完整曲库'),
        SizedBox(height: context.echoSpacing.sm),
        EchoCanvasGroup.column(
          children: [
            _LibraryDestinationRow(
              icon: AppIcons.music,
              title: '全部歌曲',
              detail: '按标题、歌手或专辑排序',
              onPressed: () => _push(context, const SongListPage()),
            ),
            _LibraryDestinationRow(
              icon: AppIcons.albumOutline,
              title: '按专辑浏览',
              detail: '查看封面与发行信息',
              onPressed: () => _push(context, const AlbumListPage()),
            ),
            _LibraryDestinationRow(
              icon: AppIcons.profile,
              title: '按歌手浏览',
              detail: '从歌手进入专辑与热门曲目',
              onPressed: () => _push(context, const ArtistListPage()),
            ),
          ],
        ),
      ],
    );
  }
}

void _push(BuildContext context, Widget page) {
  Navigator.of(
    context,
  ).push<void>(EchoPageRoute<void>(context: context, builder: (_) => page));
}

class LibraryPlaylistsSection extends ConsumerStatefulWidget {
  const LibraryPlaylistsSection({
    super.key,
    this.grid = false,
    this.limit = 0,
    this.preview = false,
  });

  final bool grid;
  final int limit;
  final bool preview;

  @override
  ConsumerState<LibraryPlaylistsSection> createState() =>
      _LibraryPlaylistsSectionState();
}

class _LibraryPlaylistsSectionState
    extends ConsumerState<LibraryPlaylistsSection> {
  PlaylistSortOption _playlistSortOption = PlaylistSortOption.defaultOrder;
  bool _expanded = false;

  Future<void> _createPlaylist(BuildContext context, WidgetRef ref) async {
    final repository = ref.read(playlistRepositoryProvider);
    if (repository == null) {
      NetworkErrorNotifier.show('未选择音乐库');
      return;
    }

    final formResult = await showPlaylistFormDialog(
      context: context,
      title: '新建歌单',
      confirmText: '创建',
    );
    if (formResult == null) return;

    try {
      await ref.read(ensureActiveAddressProvider)();
      final created = await repository.createPlaylist(name: formResult.name);
      if (created == null) {
        NetworkErrorNotifier.show('创建歌单失败');
        return;
      }

      if (formResult.comment.isNotEmpty || formResult.isPublic) {
        await repository.updatePlaylist(
          playlistId: created.id,
          comment: formResult.comment,
          public: formResult.isPublic,
        );
        ref.invalidate(playlistDetailProvider(created.id));
      }

      ref.invalidate(playlistsProvider);
      if (context.mounted) {
        ToastNotifier.show(
          '已创建歌单「${formResult.name}」',
          kind: EchoMessageKind.success,
        );
      }
    } catch (_) {
      NetworkErrorNotifier.show('网络异常，创建失败');
    }
  }

  Future<void> _editPlaylist(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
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
      if (context.mounted) {
        ToastNotifier.show(
          '已更新歌单「${formResult.name}」',
          kind: EchoMessageKind.success,
        );
      }
    } catch (_) {
      NetworkErrorNotifier.show('网络异常，修改失败');
    }
  }

  Future<void> _deletePlaylist(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
    final repository = ref.read(playlistRepositoryProvider);
    if (repository == null) {
      NetworkErrorNotifier.show('未选择音乐库');
      return;
    }

    final confirmed = await showDeletePlaylistConfirmDialog(
      context: context,
      playlistName: playlist.name,
    );
    if (!confirmed) return;

    try {
      await ref.read(ensureActiveAddressProvider)();
      final pins = ref.read(currentHomePinsProvider.notifier);
      await repository.deletePlaylist(playlist.id);
      pins.updatePlaylist(playlist.id);
      ref.invalidate(playlistsProvider);
      ref.invalidate(playlistDetailProvider(playlist.id));
      if (context.mounted) {
        ToastNotifier.show(
          '已删除歌单「${playlist.name}」',
          kind: EchoMessageKind.success,
        );
      }
    } catch (_) {
      NetworkErrorNotifier.show('网络异常，删除失败');
    }
  }

  Future<void> _onPlaylistMenuSelected(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
    PlaylistOptionsAction action,
  ) async {
    switch (action) {
      case PlaylistOptionsAction.download:
        await _downloadPlaylist(context, ref, playlist);
        return;
      case PlaylistOptionsAction.addToQueue:
        await _addPlaylistToQueue(context, ref, playlist);
        return;
      case PlaylistOptionsAction.edit:
        await _editPlaylist(context, ref, playlist);
        return;
      case PlaylistOptionsAction.delete:
        await _deletePlaylist(context, ref, playlist);
        return;
    }
  }

  Future<List<Song>?> _loadPlaylistSongs(
    WidgetRef ref,
    Playlist playlist,
  ) async {
    if (playlist.songCount <= 0) {
      NetworkErrorNotifier.show('歌单暂无可用歌曲');
      return null;
    }

    final repository = ref.read(playlistRepositoryProvider);
    if (repository == null) {
      NetworkErrorNotifier.show('未选择音乐库');
      return null;
    }

    try {
      await ref.read(ensureActiveAddressProvider)();
      final detail = await repository.getPlaylist(playlist.id);
      final songs = detail?.songs ?? const <Song>[];
      if (songs.isEmpty) {
        NetworkErrorNotifier.show('歌单暂无可用歌曲');
        return null;
      }
      return songs;
    } catch (_) {
      NetworkErrorNotifier.show('网络异常，歌单加载失败');
      return null;
    }
  }

  Future<void> _downloadPlaylist(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
    final libraryId = ref.read(authStateProvider).currentLibrary?.id ?? '';
    if (libraryId.isEmpty) {
      NetworkErrorNotifier.show('未选择音乐库');
      return;
    }

    final songs = await _loadPlaylistSongs(ref, playlist);
    if (songs == null || songs.isEmpty) return;

    await ref
        .read(downloadServiceProvider)
        .enqueuePlaylist(
          songs,
          libraryId: libraryId,
          playlistId: playlist.id,
          name: playlist.name,
        );
    if (context.mounted) {
      ToastNotifier.show(
        '已添加 ${songs.length} 首歌曲到本机下载队列',
        kind: EchoMessageKind.success,
      );
    }
  }

  Future<void> _addPlaylistToQueue(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
    final songs = await _loadPlaylistSongs(ref, playlist);
    if (songs == null || songs.isEmpty) return;

    ref.read(playerProvider.notifier).addAllToQueue(songs);
    if (context.mounted) {
      ToastNotifier.show(
        '已添加 ${songs.length} 首到播放队尾',
        kind: EchoMessageKind.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final playlistsAsync = ref.watch(playlistsProvider);
    final playlistsLoadFailed = ref.watch(playlistsLoadFailedProvider);
    final hasActiveLibrary = ref.watch(
      authStateProvider.select((s) => (s.currentLibrary?.id ?? '').isNotEmpty),
    );
    return VisibleRemoteRetryScope(
      debugLabel: 'library_playlists',
      isLoading: playlistsAsync.isLoading,
      shouldRetry: (ref) => playlistsLoadFailed || playlistsAsync.hasError,
      onRetry: (ref) => ref.invalidate(playlistsProvider),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.preview) ...[
            EchoSectionHeader(
              title: '我的歌单',
              inlineMinWidth: 300,
              trailing: playlistsAsync.valueOrNull?.isEmpty == true
                  ? null
                  : EchoGlassCluster(
                      child: Wrap(
                        spacing: context.echoSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          EchoGlassOrb(
                            icon: AppIcons.sort,
                            label: '歌单排序，${_playlistSortOption.label}',
                            onPressed: () => _showPlaylistSortSheet(context),
                          ),
                          EchoGlassSurface(
                            interactive: true,
                            color: context.echoColors.surface,
                            radius: context.echoInteraction.buttonHeight / 2,
                            clip: true,
                            child: EchoButton.ghost(
                              pill: true,
                              leadingIcon: AppIcons.add,
                              label: '新建歌单',
                              onPressed: () => _createPlaylist(context, ref),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            SizedBox(height: context.echoSpacing.xs),
          ],
          EchoCanvasGroup(
            child: playlistsAsync.whenEchoContent(
              skipLoadingOnRefresh:
                  playlistsAsync.asData?.value.isNotEmpty == true,
              data: (playlists) {
                if (playlists.isEmpty) {
                  return EchoEmptyState(
                    title: playlistsLoadFailed ? '歌单暂时不可用' : '还没有歌单',
                    description: playlistsLoadFailed
                        ? '网络连接恢复后重试。'
                        : '创建歌单，把想连续听的音乐整理在一起。',
                    icon: playlistsLoadFailed
                        ? AppIcons.cloudOff
                        : AppIcons.playlist,
                    actionLabel: playlistsLoadFailed ? '重试' : '新建歌单',
                    onAction: playlistsLoadFailed
                        ? () => ref.invalidate(playlistsProvider)
                        : () => _createPlaylist(context, ref),
                    padding: const EdgeInsets.all(24),
                  );
                }

                final sortedPlaylists = sortPlaylists(
                  playlists,
                  _playlistSortOption,
                );
                final limited =
                    widget.limit > 0 && sortedPlaylists.length > widget.limit;
                final hasFooter = limited && !widget.preview;
                final count = limited && !_expanded
                    ? widget.limit
                    : sortedPlaylists.length;
                final rows = <Widget>[
                  for (final playlist in sortedPlaylists.take(count))
                    _PlaylistRow(
                      playlist: playlist,
                      grid: widget.grid,
                      onMore: () async {
                        final action = await showPlaylistOptionsSheet(
                          context: context,
                          playlist: playlist,
                          canDownload: hasActiveLibrary,
                          hasSongs: playlist.songCount > 0,
                        );
                        if (action == null || !context.mounted) return;
                        await _onPlaylistMenuSelected(
                          context,
                          ref,
                          playlist,
                          action,
                        );
                      },
                    ),
                ];
                if (widget.grid) {
                  return Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.echoSpacing.sm,
                      vertical: context.echoSpacing.xs,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CoverGrid(children: rows),
                        if (hasFooter)
                          EchoButton.ghost(
                            label: _expanded ? '收起歌单' : '更多歌单',
                            leadingIcon: _expanded
                                ? AppIcons.chevronUp
                                : AppIcons.chevronDown,
                            onPressed: () =>
                                setState(() => _expanded = !_expanded),
                          ),
                      ],
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < rows.length; i++)
                      EchoCanvasGroupSlot(
                        isFirst: i == 0,
                        isLast: i == rows.length - 1 && !hasFooter,
                        child: rows[i],
                      ),
                    if (hasFooter)
                      EchoCanvasGroupFooterAction(
                        icon: _expanded
                            ? AppIcons.chevronUp
                            : AppIcons.chevronDown,
                        label: _expanded ? '收起歌单' : '更多歌单',
                        onPressed: () => setState(() => _expanded = !_expanded),
                      ),
                  ],
                );
              },
              loading: () => Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.echoSpacing.sm,
                  vertical: context.echoSpacing.xs,
                ),
                child: const _LibraryRowsSkeleton(count: 3),
              ),
              error: (_, _) => EchoErrorState(
                title: '歌单加载失败',
                description: '无法读取歌单，请检查网络后重试。',
                actionLabel: '重试',
                onAction: () => ref.invalidate(playlistsProvider),
                padding: const EdgeInsets.all(24),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showPlaylistSortSheet(BuildContext context) async {
    final selected = await showEchoBottomSheet<PlaylistSortOption>(
      context: context,
      useRootNavigator: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '歌单排序',
        subtitle: '当前：${_playlistSortOption.label}',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final option in selectablePlaylistSortOptions)
              EchoActionRow(
                icon: option == _playlistSortOption
                    ? AppIcons.radioSelected
                    : AppIcons.radio,
                title: option.label,
                selected: option == _playlistSortOption,
                onPressed: () => Navigator.of(sheetContext).pop(option),
              ),
          ],
        ),
      ),
    );
    if (selected == null || selected == _playlistSortOption || !mounted) {
      return;
    }
    setState(() => _playlistSortOption = selected);
  }
}

class _LibraryDestinationRow extends StatelessWidget {
  const _LibraryDestinationRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return EchoPressable(
      semanticLabel: '$title，$detail',
      onPressed: onPressed,
      minimumSize: const Size(double.infinity, 72),
      borderRadius: EchoCanvasGroupSlot.borderRadiusOf(context),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.echoSpacing.xs,
          vertical: context.echoSpacing.xs,
        ),
        child: Row(
          children: <Widget>[
            SizedBox.square(
              dimension: context.echoInteraction.minimumTouchTarget,
              child: Center(
                child: Icon(icon, size: 24, color: context.echoColors.accent),
              ),
            ),
            SizedBox(width: context.echoSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: context.echoTypography.title),
                  SizedBox(height: context.echoSpacing.xxs),
                  Text(
                    detail,
                    style: context.echoTypography.body.copyWith(
                      color: context.echoColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: context.echoSpacing.xs),
            Icon(
              AppIcons.chevronRight,
              size: 20,
              color: context.echoColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({
    required this.playlist,
    required this.onMore,
    required this.grid,
  });

  final Playlist playlist;
  final VoidCallback onMore;
  final bool grid;

  @override
  Widget build(BuildContext context) {
    final heroTag = 'playlist-cover-${playlist.id}';
    final artwork = EchoArtwork(
      coverArtId: playlist.coverArt,
      semanticLabel: '${playlist.name} 封面',
      size: grid ? null : context.echoInteraction.minimumTouchTarget,
      requestSize: playlistArtworkRequestSize,
      heroTag: heroTag,
      borderRadius: grid ? context.echoRadii.control : context.echoRadii.detail,
    );
    final more = EchoIconButton(
      icon: AppIcons.more,
      label: '${playlist.name} 的歌单操作',
      onPressed: onMore,
    );
    final label = '${playlist.name}，${playlist.songCount} 首';
    void open() => _push(
      context,
      PlaylistDetailPage(
        playlistId: playlist.id,
        initialPlaylist: playlist,
        heroTag: heroTag,
      ),
    );
    if (grid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EchoPressable(
            semanticLabel: label,
            onPressed: open,
            onLongPress: onMore,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(aspectRatio: 1, child: artwork),
                SizedBox(height: context.echoSpacing.xs),
                Text(
                  playlist.name,
                  style: context.echoTypography.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${playlist.songCount} 首',
                  style: context.echoTypography.metadata,
                ),
              ),
              more,
            ],
          ),
        ],
      );
    }
    final spacing = context.echoSpacing;
    final metrics = context.echoInteraction;
    final slot = EchoCanvasGroupSlot.maybeOf(context);
    final topInset = spacing.xs + (slot?.isFirst == true ? spacing.xxs : 0);
    final bottomInset = spacing.xs + (slot?.isLast == true ? spacing.xxs : 0);
    final rowRadius =
        EchoCanvasGroupSlot.borderRadiusOf(context) ??
        context.echoRadii.control;

    return Stack(
      fit: StackFit.passthrough,
      children: <Widget>[
        EchoPressable(
          semanticLabel: label,
          onPressed: open,
          onLongPress: onMore,
          minimumSize: const Size(double.infinity, 72),
          borderRadius: rowRadius,
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              spacing.sm + spacing.xs,
              topInset,
              spacing.sm + spacing.xs + metrics.minimumTouchTarget,
              bottomInset,
            ),
            child: Row(
              children: <Widget>[
                artwork,
                SizedBox(width: spacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(playlist.name, style: context.echoTypography.title),
                      SizedBox(height: spacing.xxs),
                      Text(
                        '${playlist.songCount} 首 · ${playlist.durationString}',
                        style: context.echoTypography.metadata.copyWith(
                          color: context.echoColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              end: spacing.sm,
              top: topInset - spacing.xs,
              bottom: bottomInset - spacing.xs,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: more,
            ),
          ),
        ),
      ],
    );
  }
}

class _LibraryRowsSkeleton extends StatelessWidget {
  const _LibraryRowsSkeleton({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List<Widget>.generate(
        count,
        (index) => Padding(
          padding: EdgeInsets.symmetric(vertical: context.echoSpacing.xs),
          child: Row(
            children: <Widget>[
              const EchoSkeleton.circle(size: 48),
              SizedBox(width: context.echoSpacing.sm),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    EchoSkeleton.line(width: 180),
                    SizedBox(height: 8),
                    EchoSkeleton.line(width: 96, height: 10),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
