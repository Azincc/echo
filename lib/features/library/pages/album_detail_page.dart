import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/album.dart';
import '../../../data/models/song.dart';
import '../../../data/repositories/music_repository.dart' show AlbumDetail;
import '../../../providers/auth_provider.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/song_history_provider.dart';
import '../../../widgets/echo_media_actions.dart';
import '../../../widgets/song_list_item.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../player/widgets/song_options_sheet.dart';
import '../utils/library_sorting.dart';
import '../widgets/album_options_sheet.dart';
import '../widgets/media_detail_components.dart';
import '../widgets/media_detail_scaffold.dart';

// The track supplies a display identity while loading. Statistics and
// album actions always come from the album itself.
typedef _AlbumHeading = ({
  String name,
  String? artist,
  String? coverArt,
  Album? album,
});

class AlbumDetailPage extends ConsumerStatefulWidget {
  const AlbumDetailPage({
    super.key,
    required this.albumId,
    this.initialAlbum,
    this.initialSong,
    this.heroTag,
  });

  final String albumId;
  final Album? initialAlbum;
  final Song? initialSong;
  final Object? heroTag;

  @override
  ConsumerState<AlbumDetailPage> createState() => _AlbumDetailPageState();
}

class _AlbumDetailPageState extends ConsumerState<AlbumDetailPage> {
  SongSortOption _sortOption = SongSortOption.defaultOrder;

  _AlbumHeading? _heading(Album? album, bool loading) {
    final source = album ?? (loading ? widget.initialAlbum : null);
    if (source != null) {
      return (
        name: source.name,
        artist: source.artist,
        coverArt: source.coverArt,
        album: source,
      );
    }
    final song = widget.initialSong;
    if (!loading || song == null || song.albumId != widget.albumId) return null;
    final name = song.album?.trim();
    if (name == null || name.isEmpty) return null;
    return (
      name: name,
      artist: song.artist,
      coverArt: song.coverArt,
      album: null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = albumDetailProvider(widget.albumId);
    // Keep the same header and Hero target until the flight has landed.
    // The provider still requests the tracks on the very first frame.
    final detailAsync = ref.watch<AsyncValue<AlbumDetail?>>(
      EchoPageRoute.isEntering(context)
          ? provider.select((_) => const AsyncLoading<AlbumDetail?>())
          : provider,
    );
    final loadFailed = ref.watch(albumDetailLoadFailedProvider(widget.albumId));
    final detail = detailAsync.valueOrNull;
    final currentAlbum = detail?.album;
    final heading = _heading(currentAlbum, detailAsync.isLoading);

    return VisibleRemoteRetryScope(
      debugLabel: 'album_detail_page',
      isLoading: detailAsync.isLoading,
      requestKey: widget.albumId,
      shouldRetry: (ref) => loadFailed || detailAsync.hasError,
      onRetry: (ref) => ref.invalidate(albumDetailProvider(widget.albumId)),
      child: MediaDetailScaffold(
        category: '专辑',
        name: heading?.name,
        loadingView: heading == null && detailAsync.isLoading
            ? const MediaDetailLoadingView()
            : null,
        actions: <Widget>[
          EchoIconButton(
            icon: AppIcons.sort,
            label: '歌曲排序：${_sortOption.label}',
            onPressed: currentAlbum == null ? null : _selectSortOption,
          ),
          EchoIconButton(
            icon: AppIcons.more,
            label: '专辑操作',
            onPressed: currentAlbum == null
                ? null
                : () => showAlbumOptionsSheet(
                    context: context,
                    ref: ref,
                    album: currentAlbum,
                  ),
          ),
        ],
        bodyBuilder: (titleKey) {
          if (heading == null) {
            return loadFailed || detailAsync.hasError
                ? EchoErrorState(
                    title: '专辑加载失败',
                    description: '无法读取专辑详情。请检查网络后重试。',
                    actionLabel: '重试',
                    onAction: _retry,
                  )
                : const EchoEmptyState(
                    title: '专辑不存在',
                    description: '服务器没有返回这张专辑，内容可能已经被移动或删除。',
                    icon: AppIcons.albumOutline,
                  );
          }

          final songs = sortSongs(detail?.songs ?? const <Song>[], _sortOption);
          final albumQueue =
              _sortOption == SongSortOption.defaultOrder ||
              listEquals(songs, detail?.songs);
          void playFrom(int index) => ref
              .read(playerProvider.notifier)
              .playQueue(
                songs,
                startIndex: index,
                albumQueue: albumQueue,
                sourceLabel: '专辑 · ${heading.name}',
              );
          final compact =
              MediaQuery.sizeOf(context).width < context.echoBreakpoints.medium;
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: EchoScrollBody(
                builder: (context, view) => CustomScrollView(
                  slivers: <Widget>[
                    SliverToBoxAdapter(child: SizedBox(height: view.top)),
                    SliverToBoxAdapter(
                      child: _AlbumIdentityHeader(
                        heading: heading,
                        songCount: detail == null
                            ? heading.album?.songCount
                            : songs.length,
                        titleKey: titleKey,
                        heroTag: widget.heroTag,
                        onPlay: songs.isEmpty ? null : () => playFrom(0),
                        onToggleStarred: detail == null
                            ? null
                            : () => _toggleStarred(detail.album),
                        onDownload: detail == null || songs.isEmpty
                            ? null
                            : () => _downloadAlbum(detail.album, songs),
                      ),
                    ),
                    if (detail == null)
                      const MediaDetailLoadingSliver()
                    else ...[
                      if (loadFailed)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              context.echoSpacing.md,
                              context.echoSpacing.md,
                              context.echoSpacing.md,
                              0,
                            ),
                            child: MediaLoadNotice(
                              message: '网络连接异常，当前可能显示缓存的专辑内容。',
                              onRetry: _retry,
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(
                        child: Consumer(
                          builder: (context, ref, _) => EchoSectionHeader(
                            title: '曲目',
                            trailing: albumQueue && songs.length > 1
                                ? _lastHeardTrack(
                                    ref,
                                    albumId: detail.album.id,
                                    songs: songs,
                                    onPlay: playFrom,
                                  )
                                : null,
                            description: songs.isEmpty
                                ? '这张专辑暂时没有可播放曲目'
                                : '${songs.length} 首 · ${_sortOption.label}',
                            padding: EdgeInsets.fromLTRB(
                              context.echoSpacing.md,
                              compact
                                  ? context.echoSpacing.sm
                                  : context.echoSpacing.lg,
                              context.echoSpacing.md,
                              context.echoSpacing.xs,
                            ),
                          ),
                        ),
                      ),
                      if (songs.isEmpty)
                        const SliverToBoxAdapter(
                          child: EchoEmptyState(
                            title: '暂无曲目',
                            description: '服务器没有为这张专辑返回可播放歌曲。',
                            icon: AppIcons.music,
                            padding: EdgeInsets.all(32),
                          ),
                        )
                      else
                        SliverList(
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final song = songs[index];
                            return SongListItem(
                              song: song,
                              index: index,
                              variant: SongListItemVariant.albumTrack,
                              onTap: () => playFrom(index),
                              onLongPress: () => showSongOptionsSheet(
                                context: context,
                                song: song,
                              ),
                            );
                          }, childCount: songs.length),
                        ),
                    ],
                    SliverToBoxAdapter(
                      child: SizedBox(
                        key: const ValueKey<String>(
                          'album-detail-bottom-spacer',
                        ),
                        height:
                            context.echoSpacing.xxl +
                            context.echoShellBottomObstruction,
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

  Future<void> _selectSortOption() async {
    final option = await showMediaSongSortSheet(
      context: context,
      current: _sortOption,
    );
    if (!mounted || option == null || option == _sortOption) return;
    setState(() => _sortOption = option);
  }

  void _retry() {
    ref.invalidate(albumDetailProvider(widget.albumId));
  }

  Future<void> _toggleStarred(Album album) async {
    final repository = ref.read(musicRepositoryProvider);
    if (repository == null) return;

    try {
      final nextStarred = !album.starred;
      await repository.setAlbumStarred(album.id, nextStarred);
      ref.invalidate(albumDetailProvider(widget.albumId));
      ref.invalidate(starredProvider);
      ref.invalidate(recentAlbumsProvider);
      ref.invalidate(frequentAlbumsProvider);
      if (mounted) {
        if (nextStarred) EchoHaptics.play(context, EchoHaptic.detent);
        ToastNotifier.show(
          nextStarred ? '已收藏专辑' : '已取消收藏专辑',
          kind: EchoMessageKind.success,
        );
      }
    } catch (error) {
      if (mounted) {
        ToastNotifier.show('操作失败: $error', kind: EchoMessageKind.error);
      }
    }
  }

  Future<void> _downloadAlbum(Album album, List<Song> songs) async {
    final libraryId = ref.read(authStateProvider).currentLibrary?.id ?? '';
    if (libraryId.isEmpty) return;

    await ref
        .read(downloadServiceProvider)
        .enqueueAlbum(
          songs,
          libraryId: libraryId,
          albumId: album.id,
          name: album.name,
        );
    if (mounted) {
      ToastNotifier.show(
        '已添加 ${songs.length} 首歌曲到本机下载队列',
        kind: EchoMessageKind.success,
      );
    }
  }
}

/// Derive a track bookmark from successful plays in this library. A sorted
/// view or a stale track ID must not suggest the wrong track number.
Widget? _lastHeardTrack(
  WidgetRef ref, {
  required String albumId,
  required List<Song> songs,
  required ValueChanged<int> onPlay,
}) {
  final libraryId = ref.watch(
    authStateProvider.select((s) => s.currentLibrary?.id),
  );
  if (libraryId == null) return null;
  final recentId = ref.watch(
    songHistoryProvider(libraryId).select(
      (history) => history.valueOrNull
          ?.where((s) => s.albumId == albumId)
          .firstOrNull
          ?.id,
    ),
  );
  final active = ref.watch(playerProvider.select((s) => s.currentSong?.id));
  if (recentId == null || recentId == active) return null;
  final index = songs.indexWhere((s) => s.id == recentId);
  if (index < 0) return null;
  return EchoButton.ghost(
    label: '上次听到第 ${index + 1} 首',
    leadingIcon: AppIcons.play,
    semanticLabel: '从上次听到的第 ${index + 1} 首开始播放，${songs[index].title}',
    onPressed: () => onPlay(index),
  );
}

class _AlbumIdentityHeader extends StatelessWidget {
  const _AlbumIdentityHeader({
    required this.heading,
    required this.songCount,
    required this.titleKey,
    required this.onPlay,
    required this.onToggleStarred,
    required this.heroTag,
    required this.onDownload,
  });

  final _AlbumHeading heading;
  final Object? heroTag;
  final int? songCount;
  final Key titleKey;
  final VoidCallback? onPlay;
  final VoidCallback? onToggleStarred;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final starred = heading.album?.starred ?? false;
    final actions = EchoMediaActions(
      playLabel: '播放全部',
      onPlay: onPlay,
      secondaryActions: [
        EchoMediaAction.favorite(
          label: starred ? '取消收藏专辑' : '收藏专辑',
          selected: starred,
          onPressed: onToggleStarred,
        ),
        EchoMediaAction(
          icon: AppIcons.downloadOutline,
          label: '保存专辑到本机',
          onPressed: onDownload,
        ),
      ],
    );
    return MediaDetailHeaderSurface(
      coverArtId: heading.coverArt,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < context.echoBreakpoints.medium;
          final wide = constraints.maxWidth >= 680;
          final padding = compact
              ? EdgeInsets.symmetric(
                  horizontal: context.echoSpacing.md,
                  vertical: context.echoSpacing.sm,
                )
              : EdgeInsets.all(context.echoSpacing.lg);

          if (compact) {
            final artwork = SizedBox.square(
              dimension: 112,
              child: MediaDetailArtwork(
                coverArtId: heading.coverArt,
                semanticLabel: '${heading.name} 封面',
                heroTag: heroTag,
                requestSize: 480,
              ),
            );

            return Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(child: artwork),
                  SizedBox(height: context.echoSpacing.sm),
                  _AlbumInformation(
                    heading: heading,
                    songCount: songCount,
                    titleKey: titleKey,
                    compact: true,
                    actions: actions,
                  ),
                ],
              ),
            );
          }

          final artwork = ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: wide ? 280 : 260,
              maxHeight: wide ? 280 : 260,
            ),
            child: AspectRatio(
              aspectRatio: 1,
              child: MediaDetailArtwork(
                coverArtId: heading.coverArt,
                semanticLabel: '${heading.name} 封面',
                heroTag: heroTag,
              ),
            ),
          );
          final information = _AlbumInformation(
            heading: heading,
            songCount: songCount,
            titleKey: titleKey,
            actions: actions,
          );

          return Padding(
            padding: padding,
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      artwork,
                      SizedBox(width: context.echoSpacing.xl),
                      Expanded(child: information),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Center(child: artwork),
                      SizedBox(height: context.echoSpacing.lg),
                      information,
                    ],
                  ),
          );
        },
      ),
    );
  }
}

class _AlbumInformation extends StatelessWidget {
  const _AlbumInformation({
    required this.heading,
    required this.songCount,
    required this.titleKey,
    this.actions,
    this.compact = false,
  });

  final _AlbumHeading heading;
  final int? songCount;
  final Key titleKey;
  final Widget? actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final artist = heading.artist?.trim();
    final album = heading.album;
    final showFullText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final metadata = <String>[
      if (album?.year case final year?) '$year',
      if (album?.genre?.trim() case final genre? when genre.isNotEmpty) genre,
      if (songCount != null) '$songCount 首',
      if (album != null) album.durationString,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          key: titleKey,
          header: true,
          child: Text(
            heading.name,
            maxLines: compact && !showFullText ? 2 : null,
            overflow: compact && !showFullText
                ? TextOverflow.ellipsis
                : TextOverflow.visible,
            style: compact
                ? context.echoTypography.headline
                : context.echoTypography.display,
          ),
        ),
        if (artist != null && artist.isNotEmpty) ...<Widget>[
          SizedBox(
            height: compact ? context.echoSpacing.xxs : context.echoSpacing.xs,
          ),
          Text(
            artist,
            maxLines: compact && !showFullText ? 2 : null,
            overflow: compact && !showFullText
                ? TextOverflow.ellipsis
                : TextOverflow.visible,
            style:
                (compact
                        ? context.echoTypography.body.copyWith(
                            fontWeight: FontWeight.w600,
                          )
                        : context.echoTypography.title)
                    .copyWith(color: context.echoColors.muted),
          ),
        ],
        SizedBox(
          height: compact ? context.echoSpacing.xs : context.echoSpacing.sm,
        ),
        Wrap(
          spacing: context.echoSpacing.xs,
          runSpacing: context.echoSpacing.xxs,
          children: <Widget>[
            if (album == null) const EchoSkeleton.line(width: 100, height: 18),
            for (final item in metadata)
              Text(
                item,
                style: context.echoTypography.metadata.copyWith(
                  color: context.echoColors.muted,
                ),
              ),
          ],
        ),
        if (actions != null) ...<Widget>[
          SizedBox(
            height: compact ? context.echoSpacing.sm : context.echoSpacing.lg,
          ),
          actions!,
        ],
      ],
    );
  }
}
