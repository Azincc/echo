import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/album.dart';
import '../../../data/repositories/music_repository.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/song_list_item.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../discover/widgets/home_pins.dart';
import '../../player/widgets/song_options_sheet.dart';
import '../widgets/album_options_sheet.dart';
import '../widgets/library_collection_components.dart';
import 'album_detail_page.dart';
import 'artist_detail_page.dart';

enum StarredTab { songs, albums, artists }

class StarredPage extends ConsumerWidget {
  const StarredPage({super.key, this.initialTab = StarredTab.songs});

  final StarredTab initialTab;

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(starredProvider);
    await ref.read(starredProvider.future);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final starredAsync = ref.watch(starredProvider);
    final loadFailed = ref.watch(starredLoadFailedProvider);
    final value = starredAsync.valueOrNull;
    final total = value == null
        ? null
        : value.songs.length + value.albums.length + value.artists.length;

    return VisibleRemoteRetryScope(
      debugLabel: 'starred_page',
      isLoading: starredAsync.isLoading,
      shouldRetry: (ref) => loadFailed || starredAsync.hasError,
      onRetry: (ref) => ref.invalidate(starredProvider),
      child: DefaultTabController(
        length: StarredTab.values.length,
        initialIndex: initialTab.index,
        animationDuration: context.echoMotion.resolve(
          context,
          context.echoMotion.state,
        ),
        child: EchoScaffold(
          topBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              EchoTopBar.back(
                context: context,
                title: '收藏夹',
                actions: [
                  Builder(
                    builder: (context) {
                      final tabs = DefaultTabController.of(context);
                      return ListenableBuilder(
                        listenable: tabs,
                        builder: (_, _) => HomePinButton(
                          pin: HomePin.favorites(
                            StarredTab.values[tabs.index].name,
                          ),
                        ),
                      );
                    },
                  ),
                ],
                subtitle: total == null ? null : '$total 项收藏',
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  context.echoPageHorizontalPadding,
                  0,
                  context.echoPageHorizontalPadding,
                  context.echoSpacing.sm,
                ),
                child: const EchoSegmentedControl(
                  labels: ['歌曲', '专辑', '歌手'],
                  semanticLabels: ['歌曲收藏', '专辑收藏', '歌手收藏'],
                ),
              ),
            ],
          ),
          body: starredAsync.whenEchoContent(
            skipLoadingOnRefresh: starredAsync.asData?.value.isEmpty == false,
            data: (starred) {
              if (loadFailed && starred.isEmpty) {
                return EchoErrorState(
                  title: '收藏加载失败',
                  description: '请检查网络或服务器状态后重试。',
                  actionLabel: '重试',
                  onAction: () => ref.invalidate(starredProvider),
                );
              }
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1400),
                  child: EchoTabBarView(
                    children: <Widget>[
                      _buildSongsTab(context, ref, starred),
                      _buildAlbumsTab(context, ref, starred),
                      _buildArtistsTab(context, ref, starred),
                    ],
                  ),
                ),
              );
            },
            loading: () => const EchoMediaListSkeleton(count: 7),
            error: (error, stackTrace) => EchoErrorState(
              title: '收藏加载失败',
              description: '请检查网络或服务器状态后重试。',
              actionLabel: '重试',
              onAction: () => ref.invalidate(starredProvider),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSongsTab(
    BuildContext context,
    WidgetRef ref,
    StarredResult starred,
  ) {
    final songs = starred.songs;
    if (songs.isEmpty) {
      return _refreshableEmpty(
        context: context,
        ref: ref,
        title: '暂无收藏歌曲',
        description: '在歌曲操作中点亮红心后，会显示在这里。',
        icon: AppIcons.heartOutline,
      );
    }

    return EchoRefreshView(
      onRefresh: () => _refresh(ref),
      child: EchoScrollBody(
        builder: (context, view) => ListView.builder(
          key: const ValueKey<String>('starred-songs-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(
            top: view.top,
            bottom:
                context.echoSpacing.xxl + context.echoShellBottomObstruction,
          ),
          itemCount: songs.length + 1,
          itemBuilder: (context, listIndex) {
            if (listIndex == 0) {
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  context.echoPageHorizontalPadding,
                  context.echoSpacing.sm,
                  context.echoPageHorizontalPadding,
                  context.echoSpacing.xs,
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: context.echoSpacing.sm,
                  runSpacing: context.echoSpacing.xs,
                  children: <Widget>[
                    Text(
                      '歌曲 (${songs.length})',
                      style: context.echoTypography.headline,
                    ),
                    EchoButton.ghost(
                      label: '播放全部',
                      leadingIcon: AppIcons.play,
                      onPressed: () => ref
                          .read(playerProvider.notifier)
                          .playQueue(songs, sourceLabel: '收藏 · 歌曲'),
                    ),
                  ],
                ),
              );
            }

            final index = listIndex - 1;
            final song = songs[index];
            return SongListItem(
              song: song,
              index: index,
              variant: SongListItemVariant.standard,
              contentPadding: EdgeInsets.symmetric(
                horizontal: context.echoPageHorizontalPadding,
                vertical: context.echoSpacing.xs,
              ),
              onTap: () => ref
                  .read(playerProvider.notifier)
                  .playQueue(songs, startIndex: index, sourceLabel: '收藏 · 歌曲'),
              onLongPress: () =>
                  showSongOptionsSheet(context: context, song: song),
            );
          },
        ),
      ),
    );
  }

  Widget _buildAlbumsTab(
    BuildContext context,
    WidgetRef ref,
    StarredResult starred,
  ) {
    final albums = starred.albums;
    if (albums.isEmpty) {
      return _refreshableEmpty(
        context: context,
        ref: ref,
        title: '暂无收藏专辑',
        description: '长按专辑并点亮收藏后，会显示在这里。',
        icon: AppIcons.albumOutline,
      );
    }

    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final largeText = textScale >= 1.6;
    final content = largeText
        ? EchoScrollBody(
            builder: (context, view) => ListView.builder(
              key: const ValueKey<String>('starred-albums-list-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.only(
                top: view.top,
                bottom:
                    context.echoSpacing.xxl +
                    context.echoShellBottomObstruction,
              ),
              itemCount: albums.length,
              itemBuilder: (context, index) {
                final album = albums[index];
                return EchoAlbumRow(
                  album: album,
                  heroTag: _coverTag(album),
                  onPressed: () => _openAlbum(context, album),
                  onLongPress: () => showAlbumOptionsSheet(
                    context: context,
                    ref: ref,
                    album: album,
                  ),
                );
              },
            ),
          )
        : EchoScrollBody(
            builder: (context, view) => GridView.builder(
              key: const ValueKey<String>('starred-albums-grid-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                context.echoPageHorizontalPadding,
                view.top + context.echoSpacing.md,
                context.echoPageHorizontalPadding,
                context.echoSpacing.xxl + context.echoShellBottomObstruction,
              ),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                mainAxisExtent: 220 + 76 * textScale,
                crossAxisSpacing: context.echoSpacing.sm,
                mainAxisSpacing: context.echoSpacing.md,
              ),
              itemCount: albums.length,
              itemBuilder: (context, index) {
                final album = albums[index];
                return EchoAlbumTile(
                  album: album,
                  heroTag: _coverTag(album),
                  onPressed: () => _openAlbum(context, album),
                  onLongPress: () => showAlbumOptionsSheet(
                    context: context,
                    ref: ref,
                    album: album,
                  ),
                );
              },
            ),
          );

    return EchoRefreshView(onRefresh: () => _refresh(ref), child: content);
  }

  Widget _buildArtistsTab(
    BuildContext context,
    WidgetRef ref,
    StarredResult starred,
  ) {
    final artists = starred.artists;
    if (artists.isEmpty) {
      return _refreshableEmpty(
        context: context,
        ref: ref,
        title: '暂无收藏歌手',
        description: '收藏的歌手会集中显示在这里。',
        icon: AppIcons.profile,
      );
    }

    return EchoRefreshView(
      onRefresh: () => _refresh(ref),
      child: EchoScrollBody(
        builder: (context, view) => ListView.builder(
          key: const ValueKey<String>('starred-artists-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(
            top: view.top,
            bottom:
                context.echoSpacing.xxl + context.echoShellBottomObstruction,
          ),
          itemCount: artists.length,
          itemBuilder: (context, index) {
            final artist = artists[index];
            final heroTag = 'starred-artist-${artist.id}';
            return EchoArtistRow(
              artist: artist,
              heroTag: heroTag,
              onPressed: () => Navigator.of(context).push<void>(
                EchoPageRoute<void>(
                  context: context,
                  builder: (_) => ArtistDetailPage(
                    artistId: artist.id,
                    initialArtist: artist,
                    heroTag: heroTag,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _refreshableEmpty({
    required BuildContext context,
    required WidgetRef ref,
    required String title,
    required String description,
    required IconData icon,
  }) {
    return EchoRefreshView(
      onRefresh: () => _refresh(ref),
      child: EchoScrollBody(
        builder: (context, view) => CustomScrollView(
          key: const ValueKey<String>('starred-empty-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverPadding(
              padding: EdgeInsets.only(
                top: view.top,
                bottom: context.echoShellBottomObstruction,
              ),
              sliver: SliverFillRemaining(
                hasScrollBody: false,
                child: EchoEmptyState(
                  title: title,
                  description: description,
                  icon: icon,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _coverTag(Album album) => 'starred-album-${album.id}';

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
