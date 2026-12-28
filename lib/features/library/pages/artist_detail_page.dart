import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderSliverMainAxisGroup;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/song.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/echo_media_actions.dart';
import '../../../widgets/song_list_item.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../discover/widgets/home_pins.dart';
import '../../player/widgets/song_options_sheet.dart';
import '../widgets/album_options_sheet.dart';
import '../widgets/media_detail_components.dart';
import '../widgets/media_detail_scaffold.dart';
import 'album_detail_page.dart';

class ArtistDetailPage extends ConsumerStatefulWidget {
  const ArtistDetailPage({
    super.key,
    required this.artistId,
    this.initialArtist,
    this.heroTag,
  });

  final String artistId;
  final Artist? initialArtist;
  final Object? heroTag;

  @override
  ConsumerState<ArtistDetailPage> createState() => _ArtistDetailPageState();
}

class _ArtistDetailPageState extends ConsumerState<ArtistDetailPage> {
  static const int _topSongsPreviewCount = 5;

  bool _showAllTopSongs = false;

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(artistDetailProvider(widget.artistId));
    final loadFailed = ref.watch(
      artistDetailLoadFailedProvider(widget.artistId),
    );
    final detail = detailAsync.valueOrNull;
    final artist =
        detail?.artist ?? (detailAsync.isLoading ? widget.initialArtist : null);
    final currentArtistName = detail?.artist.name;
    final topSongsAsync = currentArtistName == null
        ? null
        : ref.watch(topSongsByArtistProvider(currentArtistName));
    final topSongsLoadFailed = currentArtistName == null
        ? false
        : ref.watch(topSongsByArtistLoadFailedProvider(currentArtistName));

    return VisibleRemoteRetryScope(
      debugLabel: 'artist_detail_page',
      isLoading: detailAsync.isLoading || (topSongsAsync?.isLoading ?? false),
      requestKey: widget.artistId,
      shouldRetry: (ref) =>
          loadFailed || detailAsync.hasError || topSongsLoadFailed,
      onRetry: (ref) {
        ref.invalidate(artistDetailProvider(widget.artistId));
        if (currentArtistName?.isNotEmpty == true) {
          ref.invalidate(topSongsByArtistProvider(currentArtistName!));
        }
      },
      child: DefaultTabController(
        length: 2,
        animationDuration: context.echoMotion.resolve(
          context,
          context.echoMotion.state,
        ),
        child: MediaDetailScaffold(
          category: '歌手',
          name: artist?.name,
          loadingView: artist == null && detailAsync.isLoading
              ? const MediaDetailLoadingView(circularArtwork: true)
              : null,
          actions: <Widget>[
            if (artist != null) HomePinButton(pin: HomePin.artist(artist)),
            EchoIconButton(
              icon: AppIcons.info,
              label: '歌曲来源说明',
              onPressed: _showSongSourceInfo,
            ),
          ],
          bodyBuilder: (titleKey) {
            if (artist == null) {
              return loadFailed || detailAsync.hasError
                  ? EchoErrorState(
                      title: '歌手加载失败',
                      description: '无法读取歌手详情。请检查网络后重试。',
                      actionLabel: '重试',
                      onAction: _retryArtist,
                    )
                  : const EchoEmptyState(
                      title: '歌手不存在',
                      description: '服务器没有返回这位歌手，内容可能已经被移动或删除。',
                      icon: AppIcons.people,
                    );
            }

            final songs = detail?.songs ?? const <Song>[];

            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1400),
                child: EchoScrollBody(
                  builder: (context, view) => NestedScrollView(
                    headerSliverBuilder: (context, _) => <Widget>[
                      SliverOverlapAbsorber(
                        handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                          context,
                        ),
                        sliver: _ArtistHeaderGroup(
                          slivers: [
                            PinnedHeaderSliver(
                              child: SizedBox(height: view.top),
                            ),
                            SliverToBoxAdapter(
                              child: _ArtistIdentityHeader(
                                artistName: artist.name,
                                coverArtId: artist.coverArt,
                                starred: artist.starred,
                                songCount: detail?.songs.length,
                                albumCount:
                                    detail?.albums.length ?? artist.albumCount,
                                titleKey: titleKey,
                                heroTag: widget.heroTag,
                                onToggleStarred: detail == null
                                    ? null
                                    : () => _toggleArtistStarred(
                                        artist.id,
                                        artist.starred,
                                      ),
                                onPlay: songs.isEmpty
                                    ? null
                                    : () => ref
                                          .read(playerProvider.notifier)
                                          .playQueue(
                                            songs,
                                            sourceLabel: '歌手 · ${artist.name}',
                                          ),
                              ),
                            ),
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
                                    message: '网络连接异常，当前可能显示缓存的歌手内容。',
                                    onRetry: _retryArtist,
                                  ),
                                ),
                              ),
                            if (detail != null)
                              PinnedHeaderSliver(
                                child: EchoHeaderBackdrop(
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: context.echoSpacing.md,
                                      vertical: context.echoSpacing.xs,
                                    ),
                                    child: const EchoSegmentedControl(
                                      labels: ['歌曲', '专辑'],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    body: detail == null
                        ? const _ArtistSectionPage(
                            storageKey: 'artist-detail-loading',
                            slivers: [MediaDetailLoadingSliver()],
                          )
                        : TabBarView(
                            children: [
                              _ArtistSectionPage(
                                storageKey: 'artist-detail-songs',
                                slivers: _buildSongSlivers(
                                  artist.name,
                                  songs,
                                  topSongsAsync!,
                                ),
                              ),
                              _ArtistSectionPage(
                                storageKey: 'artist-detail-albums',
                                slivers: _buildAlbumSlivers(detail.albums),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _buildSongSlivers(
    String artistName,
    List<Song> songs,
    AsyncValue<List<Song>> topSongsAsync,
  ) {
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: topSongsAsync.whenEchoContent(
          data: (topSongs) {
            if (topSongs.isEmpty) return const SizedBox.shrink();
            final visibleSongs = _showAllTopSongs
                ? topSongs
                : topSongs.take(_topSongsPreviewCount).toList();
            return Padding(
              padding: EdgeInsets.only(
                top: context.echoSpacing.lg,
                bottom: context.echoSpacing.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  EchoSectionHeader(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.echoSpacing.md,
                    ),
                    title: '热门歌曲',
                    description: '${topSongs.length} 首来自远程热门结果',
                    actionLabel: topSongs.length > _topSongsPreviewCount
                        ? (_showAllTopSongs ? '收起' : '显示所有')
                        : null,
                    onAction: () {
                      setState(() => _showAllTopSongs = !_showAllTopSongs);
                    },
                  ),
                  SizedBox(height: context.echoSpacing.xs),
                  for (var index = 0; index < visibleSongs.length; index++)
                    SongListItem(
                      song: visibleSongs[index],
                      index: index,
                      variant: SongListItemVariant.standard,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: context.echoSpacing.md,
                        vertical: context.echoSpacing.xs,
                      ),
                      onTap: () {
                        final queueIndex = topSongs.indexWhere(
                          (song) => song.id == visibleSongs[index].id,
                        );
                        ref
                            .read(playerProvider.notifier)
                            .playQueue(
                              topSongs,
                              startIndex: queueIndex < 0 ? index : queueIndex,
                              sourceLabel: '热门歌曲 · $artistName',
                            );
                      },
                      onLongPress: () => showSongOptionsSheet(
                        context: context,
                        song: visibleSongs[index],
                      ),
                    ),
                ],
              ),
            );
          },
          loading: () => const _TopSongsSkeleton(),
          error: (error, stackTrace) => Padding(
            padding: EdgeInsets.fromLTRB(
              context.echoSpacing.md,
              context.echoSpacing.md,
              context.echoSpacing.md,
              0,
            ),
            child: MediaLoadNotice(
              message: '热门歌曲暂时不可用。',
              onRetry: () =>
                  ref.invalidate(topSongsByArtistProvider(artistName)),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: EchoSectionHeader(
          title: '所有歌曲',
          description: songs.isEmpty ? '没有可播放歌曲' : '${songs.length} 首',
          actionLabel: songs.isEmpty ? null : '播放全部',
          onAction: songs.isEmpty
              ? null
              : () => ref
                    .read(playerProvider.notifier)
                    .playQueue(songs, sourceLabel: '歌手 · $artistName'),
          padding: EdgeInsets.fromLTRB(
            context.echoSpacing.md,
            context.echoSpacing.lg,
            context.echoSpacing.md,
            context.echoSpacing.xs,
          ),
        ),
      ),
    ];

    if (songs.isEmpty) {
      slivers.add(
        const SliverToBoxAdapter(
          child: EchoEmptyState(
            title: '暂无歌曲',
            description: '服务器没有为这位歌手返回可播放歌曲。',
            icon: AppIcons.music,
            padding: EdgeInsets.all(32),
          ),
        ),
      );
    } else {
      slivers.add(
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            final song = songs[index];
            return SongListItem(
              song: song,
              index: index,
              variant: SongListItemVariant.standard,
              onTap: () => ref
                  .read(playerProvider.notifier)
                  .playQueue(
                    songs,
                    startIndex: index,
                    sourceLabel: '歌手 · $artistName',
                  ),
              onLongPress: () =>
                  showSongOptionsSheet(context: context, song: song),
            );
          }, childCount: songs.length),
        ),
      );
    }
    return slivers;
  }

  List<Widget> _buildAlbumSlivers(List<Album> albums) {
    if (albums.isEmpty) {
      return const <Widget>[
        SliverToBoxAdapter(
          child: EchoEmptyState(
            title: '暂无专辑',
            description: '服务器没有为这位歌手返回专辑。',
            icon: AppIcons.albumOutline,
          ),
        ),
      ];
    }

    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final useList = MediaQuery.sizeOf(context).width < 520 || textScale > 1.5;
    if (useList) {
      return <Widget>[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            context.echoSpacing.md - context.echoSpacing.xs,
            context.echoSpacing.lg,
            context.echoSpacing.md - context.echoSpacing.xs,
            0,
          ),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              final album = albums[index];
              return Padding(
                padding: EdgeInsets.only(bottom: context.echoSpacing.sm),
                child: _ArtistAlbumRow(
                  album: album,
                  onPressed: () => _openAlbum(album),
                  onLongPress: () => showAlbumOptionsSheet(
                    context: context,
                    ref: ref,
                    album: album,
                  ),
                ),
              );
            }, childCount: albums.length),
          ),
        ),
      ];
    }

    return <Widget>[
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          context.echoSpacing.md,
          context.echoSpacing.lg,
          context.echoSpacing.md,
          0,
        ),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 220,
            mainAxisExtent: 286,
            crossAxisSpacing: 16,
            mainAxisSpacing: 20,
          ),
          delegate: SliverChildBuilderDelegate((context, index) {
            final album = albums[index];
            return MediaDetailAlbumTile(
              album: album,
              onPressed: () => _openAlbum(album),
              onLongPress: () => showAlbumOptionsSheet(
                context: context,
                ref: ref,
                album: album,
              ),
            );
          }, childCount: albums.length),
        ),
      ),
    ];
  }

  void _openAlbum(Album album) {
    Navigator.of(context).push<void>(
      EchoPageRoute<void>(
        context: context,
        builder: (context) => AlbumDetailPage(
          albumId: album.id,
          initialAlbum: album,
          heroTag: 'album-cover-${album.id}',
        ),
      ),
    );
  }

  void _retryArtist() {
    ref.invalidate(artistDetailProvider(widget.artistId));
  }

  Future<void> _toggleArtistStarred(
    String artistId,
    bool currentStarred,
  ) async {
    final repository = ref.read(musicRepositoryProvider);
    if (repository == null) return;
    final nextStarred = !currentStarred;

    try {
      await repository.setArtistStarred(artistId, nextStarred);
      ref.invalidate(artistDetailProvider(artistId));
      ref.invalidate(allArtistsProvider);
      ref.invalidate(starredProvider);
      if (mounted) {
        if (nextStarred) EchoHaptics.play(context, EchoHaptic.detent);
        ToastNotifier.show(
          nextStarred ? '已收藏歌手' : '已取消收藏歌手',
          kind: EchoMessageKind.success,
        );
      }
    } catch (error) {
      if (mounted) {
        ToastNotifier.show('操作失败: $error', kind: EchoMessageKind.error);
      }
    }
  }

  Future<void> _showSongSourceInfo() {
    return showEchoBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '歌曲来源说明',
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '当前歌手歌曲来源为该歌手作为专辑艺术家的专辑下的所有歌曲，可能出现错漏。',
                style: sheetContext.echoTypography.body,
              ),
              SizedBox(height: sheetContext.echoSpacing.lg),
              EchoButton.secondary(
                label: '知道了',
                expand: true,
                onPressed: () => Navigator.of(sheetContext).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ArtistIdentityHeader extends StatelessWidget {
  const _ArtistIdentityHeader({
    required this.artistName,
    required this.coverArtId,
    required this.titleKey,
    required this.heroTag,
    required this.starred,
    required this.songCount,
    required this.albumCount,
    required this.onToggleStarred,
    required this.onPlay,
  });

  final String artistName;
  final String? coverArtId;
  final bool starred;
  final Key titleKey;
  final Object? heroTag;
  final int? songCount;
  final int? albumCount;
  final VoidCallback? onToggleStarred;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    return MediaDetailHeaderSurface(
      coverArtId: coverArtId,
      child: Padding(
        padding: EdgeInsets.all(context.echoSpacing.lg),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 680;
            final portrait = SizedBox.square(
              dimension: wide ? 200 : 160,
              child: MediaDetailArtwork(
                coverArtId: coverArtId,
                semanticLabel: '$artistName 照片',
                heroTag: heroTag,
                circular: true,
                requestSize: 480,
              ),
            );
            final information = Column(
              crossAxisAlignment: wide
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: <Widget>[
                Semantics(
                  key: titleKey,
                  header: true,
                  child: Text(
                    artistName,
                    textAlign: wide ? TextAlign.start : TextAlign.center,
                    style: context.echoTypography.display,
                  ),
                ),
                if (songCount != null || albumCount != null) ...[
                  SizedBox(height: context.echoSpacing.sm),
                  Text(
                    [
                      if (songCount != null) '$songCount 首歌曲',
                      if (albumCount != null) '$albumCount 张专辑',
                    ].join(' · '),
                    textAlign: wide ? TextAlign.start : TextAlign.center,
                    style: context.echoTypography.body.copyWith(
                      color: context.echoColors.muted,
                    ),
                  ),
                ],
                SizedBox(height: context.echoSpacing.lg),
                EchoMediaActions(
                  playLabel: '播放歌曲',
                  onPlay: onPlay,
                  alignment: wide ? WrapAlignment.start : WrapAlignment.center,
                  secondaryActions: [
                    EchoMediaAction.favorite(
                      label: starred ? '取消收藏歌手' : '收藏歌手',
                      selected: starred,
                      onPressed: onToggleStarred,
                    ),
                  ],
                ),
              ],
            );

            if (!wide) {
              return Column(
                children: <Widget>[
                  portrait,
                  SizedBox(height: context.echoSpacing.lg),
                  information,
                ],
              );
            }
            return Row(
              children: <Widget>[
                portrait,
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

/// The outer scroll view must stop with both the measured toolbar and
/// the section switcher visible. Flutter's main-axis group uses its pinned
/// extents internally but doesn't publish them to the overlap absorber.
class _ArtistHeaderGroup extends SliverMainAxisGroup {
  const _ArtistHeaderGroup({required super.slivers});

  @override
  RenderSliverMainAxisGroup createRenderObject(BuildContext context) =>
      _RenderArtistHeaderGroup();
}

class _RenderArtistHeaderGroup extends RenderSliverMainAxisGroup {
  @override
  void performLayout() {
    super.performLayout();
    if (geometry!.scrollOffsetCorrection != null) return;
    var pinned = 0.0;
    for (var item = firstChild; item != null; item = childAfter(item)) {
      pinned += item.geometry!.maxScrollObstructionExtent;
    }
    geometry = geometry!.copyWith(maxScrollObstructionExtent: pinned);
  }
}

class _ArtistSectionPage extends StatelessWidget {
  const _ArtistSectionPage({required this.storageKey, required this.slivers});

  final String storageKey;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      key: PageStorageKey<String>(storageKey),
      slivers: [
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        ...slivers,
        SliverToBoxAdapter(
          child: SizedBox(
            key: const ValueKey<String>('artist-detail-bottom-spacer'),
            height:
                context.echoSpacing.xxl + context.echoShellBottomObstruction,
          ),
        ),
      ],
    );
  }
}

class _ArtistAlbumRow extends StatelessWidget {
  const _ArtistAlbumRow({
    required this.album,
    required this.onPressed,
    required this.onLongPress,
  });

  final Album album;
  final VoidCallback onPressed;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return EchoPressable(
      semanticLabel: '${album.name}，${album.songCount} 首',
      onPressed: onPressed,
      onLongPress: onLongPress,
      borderRadius: context.echoRadii.surface,
      minimumSize: const Size(double.infinity, 104),
      child: Padding(
        padding: EdgeInsets.all(context.echoSpacing.xs),
        child: Row(
          children: <Widget>[
            SizedBox.square(
              dimension: 88,
              child: MediaDetailArtwork(
                coverArtId: album.coverArt,
                semanticLabel: '${album.name} 封面',
                heroTag: 'album-cover-${album.id}',
                requestSize: 320,
              ),
            ),
            SizedBox(width: context.echoSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(album.name, style: context.echoTypography.title),
                  SizedBox(height: context.echoSpacing.xxs),
                  Text(
                    <String>[
                      if (album.year != null) '${album.year}',
                      '${album.songCount} 首',
                    ].join(' · '),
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
              color: context.echoColors.muted,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

class _TopSongsSkeleton extends StatelessWidget {
  const _TopSongsSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(context.echoSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const EchoSkeleton.line(width: 160, height: 24),
          SizedBox(height: context.echoSpacing.md),
          for (var index = 0; index < 3; index++) ...<Widget>[
            Row(
              children: <Widget>[
                const EchoSkeleton.circle(),
                SizedBox(width: context.echoSpacing.sm),
                const Expanded(child: EchoSkeleton.line(height: 18)),
              ],
            ),
            SizedBox(height: context.echoSpacing.sm),
          ],
        ],
      ),
    );
  }
}
