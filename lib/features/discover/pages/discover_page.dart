import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/album.dart';
import '../../../providers/home_layout_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/playlist_provider.dart';
import '../../../providers/navigation_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/server_connection_pill.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../library/pages/album_detail_page.dart';
import '../../library/pages/library_page.dart';
import '../../library/widgets/library_assets_section.dart';
import '../../settings/pages/app_settings_page.dart';
import '../../player/widgets/song_options_sheet.dart';
import '../widgets/discover_media_widgets.dart';
import 'home_layout_editor_page.dart';
import 'search_page.dart';
import 'song_history_page.dart';

class DiscoverPage extends ConsumerWidget {
  const DiscoverPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(homeLayoutProvider);
    final ready = !ref.watch(homeLayoutReadyProvider).isLoading;
    final sections = ready ? layout.visibleSections : const <HomeSection>[];

    Future<void> refresh() async {
      await Future.wait([
        if (sections.contains(HomeSection.listeningAndDownloads))
          refreshLibraryListeningStats(ref),
        for (final section in sections)
          if (_source(section) case final source?) ref.refresh(source),
      ]);
    }

    return VisibleRemoteRetryScope(
      branchIndex: discoverBranchIndex,
      debugLabel: 'discover_page',
      shouldRetry: (ref) => sections.any((section) => _failed(section, ref)),
      onRetry: (_) => refresh(),
      child: Scaffold(
        backgroundColor: context.echoColors.canvas,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              EchoPageHeader(
                title: '音乐流',
                primaryAction: const ServerConnectionPill(),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EchoIconButton(
                      icon: AppIcons.search,
                      label: '搜索音乐库',
                      onPressed: () => Navigator.of(context).push<void>(
                        EchoPageRoute<void>(
                          context: context,
                          builder: (_) => const SearchPage(),
                        ),
                      ),
                    ),
                    if (layout.libraryMerged) const AppSettingsButton(),
                  ],
                ),
              ),
              Expanded(
                child: EchoRefreshView(
                  onRefresh: refresh,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1400),
                      child: EchoContentReveal(
                        loading: !ready,
                        skeleton: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: context.echoPageHorizontalPadding,
                          ),
                          child: const Align(
                            alignment: Alignment.topCenter,
                            child: DiscoverRecentAlbumLoading(),
                          ),
                        ),
                        child: ListView(
                          cacheExtent: 1500,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            context.echoPageHorizontalPadding,
                            context.echoSpacing.xs,
                            context.echoPageHorizontalPadding,
                            context.echoSpacing.xxl +
                                context.echoShellBottomObstruction,
                          ),
                          children: <Widget>[
                            if (sections.isEmpty)
                              const EchoEmptyState(
                                title: '首页还没有栏目',
                                description: '在下方选择想看的内容。',
                                icon: AppIcons.tune,
                              ),
                            for (final section in sections)
                              Padding(
                                key: ValueKey(section),
                                padding: EdgeInsets.only(
                                  bottom: context.echoSpacing.xl,
                                ),
                                child: _buildSection(context, section),
                              ),
                            Align(
                              alignment: Alignment.center,
                              child: EchoButton.secondary(
                                label: '调整首页',
                                leadingIcon: AppIcons.tune,
                                onPressed: () =>
                                    Navigator.of(context).push<void>(
                                      EchoPageRoute<void>(
                                        context: context,
                                        builder: (_) =>
                                            const HomeLayoutEditorPage(),
                                      ),
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Refreshable<Future<Object?>>? _source(HomeSection section) =>
      switch (section) {
        HomeSection.recentAlbums => recentAlbumsProvider.future,
        HomeSection.randomSongs => randomSongsProvider.future,
        HomeSection.newestAlbums => newestAlbumsProvider.future,
        HomeSection.frequentAlbums => frequentAlbumsProvider.future,
        HomeSection.favorites => starredProvider.future,
        HomeSection.playlists => playlistsProvider.future,
        HomeSection.libraryBrowse || HomeSection.listeningAndDownloads => null,
      };

  bool _failed(HomeSection section, WidgetRef ref) => switch (section) {
    HomeSection.recentAlbums =>
      ref.read(recentAlbumsLoadFailedProvider) ||
          ref.read(recentAlbumsProvider).hasError,
    HomeSection.randomSongs =>
      ref.read(randomSongsLoadFailedProvider) ||
          ref.read(randomSongsProvider).hasError,
    HomeSection.newestAlbums =>
      ref.read(newestAlbumsLoadFailedProvider) ||
          ref.read(newestAlbumsProvider).hasError,
    HomeSection.frequentAlbums =>
      ref.read(frequentAlbumsLoadFailedProvider) ||
          ref.read(frequentAlbumsProvider).hasError,
    HomeSection.favorites =>
      ref.read(starredLoadFailedProvider) || ref.read(starredProvider).hasError,
    HomeSection.playlists =>
      ref.read(playlistsLoadFailedProvider) ||
          ref.read(playlistsProvider).hasError,
    HomeSection.libraryBrowse || HomeSection.listeningAndDownloads => false,
  };

  Widget _buildSection(BuildContext context, HomeSection section) {
    final Widget header;
    final Widget content;
    switch (section) {
      case HomeSection.recentAlbums:
        header = EchoSectionHeader(
          title: '最近播放',
          description: '重新打开最近听过的专辑。',
          actionLabel: '单曲历史',
          onAction: () => Navigator.of(context).push<void>(
            EchoPageRoute<void>(
              context: context,
              builder: (_) => const SongHistoryPage(),
            ),
          ),
        );
        content = const RecentAlbumsSection();
      case HomeSection.newestAlbums:
        header = const EchoSectionHeader(
          title: '最近入库',
          description: '刚加入音乐库的专辑。',
        );
        content = const NewestAlbumsSection();
      case HomeSection.frequentAlbums:
        header = const EchoSectionHeader(
          title: '常听专辑',
          description: '你最近反复回到的声音。',
        );
        content = const FrequentAlbumsSection();
      case HomeSection.randomSongs:
        return const RandomSongsSection();
      case HomeSection.favorites:
        return const LibraryFavoritesSection();
      case HomeSection.playlists:
        return const LibraryPlaylistsSection();
      case HomeSection.libraryBrowse:
        return const LibraryBrowseSection();
      case HomeSection.listeningAndDownloads:
        header = EchoSectionHeader(title: section.label);
        content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const LibraryListeningStatsBar(),
            SizedBox(height: context.echoSpacing.md),
            const LibraryDownloadsSection(showHeading: false),
          ],
        );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        SizedBox(height: context.echoSpacing.sm),
        content,
      ],
    );
  }
}

class RandomSongsSection extends ConsumerStatefulWidget {
  const RandomSongsSection({super.key});

  @override
  ConsumerState<RandomSongsSection> createState() => _RandomSongsSectionState();
}

class _RandomSongsSectionState extends ConsumerState<RandomSongsSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final randomSongsAsync = ref.watch(randomSongsProvider);
    final loadFailed = ref.watch(randomSongsLoadFailedProvider);
    final loadedSongs = randomSongsAsync.valueOrNull;
    final content = randomSongsAsync.whenEchoContent(
      skipLoadingOnRefresh: false,
      skipLoadingOnReload: false,
      data: (songs) {
        if (songs.isEmpty) {
          return DiscoverSectionMessage(
            title: loadFailed ? '随心听暂时不可用' : '还没有可播放的歌曲',
            description: loadFailed
                ? '请检查网络或当前线路，然后重试。'
                : '音乐库中有歌曲后，这里会准备一组随心选择。',
            icon: loadFailed ? AppIcons.cloudOff : AppIcons.music,
            onRetry: loadFailed
                ? () => ref.invalidate(randomSongsProvider)
                : null,
          );
        }

        final displayCount = _expanded
            ? songs.length
            : (songs.length > 6 ? 6 : songs.length);
        final visibleSongs = songs.take(displayCount).toList(growable: false);

        return LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1);
            final columns = textScale > 1.3 || constraints.maxWidth < 720
                ? 1
                : 2;
            final gap = context.echoSpacing.md;
            final itemWidth =
                (constraints.maxWidth - gap * (columns - 1)) / columns;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: gap,
                  runSpacing: context.echoSpacing.xxs,
                  children: <Widget>[
                    for (var index = 0; index < visibleSongs.length; index++)
                      SizedBox(
                        width: itemWidth,
                        child: DiscoverSongTile(
                          song: visibleSongs[index],
                          onPressed: () {
                            ref
                                .read(playerProvider.notifier)
                                .playQueue(songs, startIndex: index);
                          },
                          onOpenActions: () => showSongOptionsSheet(
                            context: context,
                            song: visibleSongs[index],
                          ),
                        ),
                      ),
                  ],
                ),
                if (songs.length > 6) ...<Widget>[
                  SizedBox(height: context.echoSpacing.xs),
                  EchoButton.ghost(
                    label: _expanded ? '收起' : '更多歌曲',
                    leadingIcon: _expanded
                        ? AppIcons.chevronUp
                        : AppIcons.chevronDown,
                    onPressed: () => setState(() => _expanded = !_expanded),
                  ),
                ],
              ],
            );
          },
        );
      },
      loading: () => const DiscoverSongLoading(),
      error: (error, stackTrace) => DiscoverSectionMessage(
        title: '随心听加载失败',
        description: '请检查网络或切换线路后重试。',
        icon: AppIcons.cloudOff,
        onRetry: () => ref.invalidate(randomSongsProvider),
      ),
    );

    return DecoratedBox(
      key: const Key('discover-random-mix'),
      decoration: BoxDecoration(
        color: context.echoColors.surface,
        borderRadius: context.echoRadii.surface,
        border: Border.all(color: context.echoColors.divider),
      ),
      child: Padding(
        padding: EdgeInsets.all(context.echoSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            EchoSectionHeader(
              title: '随心听',
              description: '从音乐库随机挑选，点一首即可开始。',
              trailing: EchoButton.primary(
                label: '立即播放',
                semanticLabel: '播放随心听',
                leadingIcon: AppIcons.shuffle,
                onPressed: loadedSongs == null || loadedSongs.isEmpty
                    ? null
                    : () => ref
                          .read(playerProvider.notifier)
                          .playQueue(loadedSongs),
              ),
            ),
            SizedBox(height: context.echoSpacing.md),
            content,
          ],
        ),
      ),
    );
  }
}

class RecentAlbumsSection extends ConsumerWidget {
  const RecentAlbumsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albumsAsync = ref.watch(recentAlbumsProvider);
    final loadFailed = ref.watch(recentAlbumsLoadFailedProvider);
    return _AlbumAsyncSection(
      albumsAsync: albumsAsync,
      loadFailed: loadFailed,
      emptyTitle: '暂无最近播放',
      emptyDescription: '播放过的专辑会出现在这里，方便再次打开。',
      errorTitle: '最近播放加载失败',
      onRetry: () => ref.invalidate(recentAlbumsProvider),
      layout: _AlbumSectionLayout.recentSpotlight,
    );
  }
}

class FrequentAlbumsSection extends ConsumerWidget {
  const FrequentAlbumsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albumsAsync = ref.watch(frequentAlbumsProvider);
    final loadFailed = ref.watch(frequentAlbumsLoadFailedProvider);
    return _AlbumAsyncSection(
      albumsAsync: albumsAsync,
      loadFailed: loadFailed,
      emptyTitle: '暂无常听专辑',
      emptyDescription: '持续聆听后，这里会整理经常播放的专辑。',
      errorTitle: '常听专辑加载失败',
      onRetry: () => ref.invalidate(frequentAlbumsProvider),
      layout: _AlbumSectionLayout.frequentShelf,
    );
  }
}

class NewestAlbumsSection extends ConsumerWidget {
  const NewestAlbumsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albumsAsync = ref.watch(newestAlbumsProvider);
    final loadFailed = ref.watch(newestAlbumsLoadFailedProvider);
    return _AlbumAsyncSection(
      albumsAsync: albumsAsync,
      loadFailed: loadFailed,
      emptyTitle: '暂无最近入库',
      emptyDescription: '新加入音乐库的专辑会按时间显示在这里。',
      errorTitle: '最近入库加载失败',
      onRetry: () => ref.invalidate(newestAlbumsProvider),
      layout: _AlbumSectionLayout.standardRail,
    );
  }
}

enum _AlbumSectionLayout { recentSpotlight, standardRail, frequentShelf }

class _AlbumAsyncSection extends StatelessWidget {
  const _AlbumAsyncSection({
    required this.albumsAsync,
    required this.loadFailed,
    required this.emptyTitle,
    required this.emptyDescription,
    required this.errorTitle,
    required this.onRetry,
    required this.layout,
  });

  final AsyncValue<List<Album>> albumsAsync;
  final bool loadFailed;
  final String emptyTitle;
  final String emptyDescription;
  final String errorTitle;
  final VoidCallback onRetry;
  final _AlbumSectionLayout layout;

  @override
  Widget build(BuildContext context) {
    return albumsAsync.whenEchoContent(
      skipLoadingOnRefresh: false,
      skipLoadingOnReload: false,
      data: (albums) {
        if (albums.isEmpty) {
          return DiscoverSectionMessage(
            title: loadFailed ? errorTitle : emptyTitle,
            description: loadFailed ? '请检查网络或当前线路，然后重试。' : emptyDescription,
            icon: loadFailed ? AppIcons.cloudOff : AppIcons.albumOutline,
            onRetry: loadFailed ? onRetry : null,
          );
        }
        return switch (layout) {
          _AlbumSectionLayout.recentSpotlight => DiscoverRecentAlbumRail(
            albums: albums,
            heroTagFor: _coverTag,
            onAlbumPressed: (album) => _openAlbum(context, album),
          ),
          _AlbumSectionLayout.standardRail => DiscoverAlbumRail(
            albums: albums,
            heroTagFor: _coverTag,
            onAlbumPressed: (album) => _openAlbum(context, album),
          ),
          _AlbumSectionLayout.frequentShelf => DiscoverFrequentAlbumShelf(
            albums: albums,
            heroTagFor: _coverTag,
            onAlbumPressed: (album) => _openAlbum(context, album),
          ),
        };
      },
      loading: () => switch (layout) {
        _AlbumSectionLayout.recentSpotlight =>
          const DiscoverRecentAlbumLoading(),
        _AlbumSectionLayout.standardRail => const DiscoverAlbumLoading(),
        _AlbumSectionLayout.frequentShelf =>
          const DiscoverFrequentAlbumLoading(),
      },
      error: (error, stackTrace) => DiscoverSectionMessage(
        title: errorTitle,
        description: '请检查网络或切换线路后重试。',
        icon: AppIcons.cloudOff,
        onRetry: onRetry,
      ),
    );
  }

  String _coverTag(Album album) => 'discover-${layout.name}-album-${album.id}';

  void _openAlbum(BuildContext context, Album album) {
    Navigator.of(context).push<void>(
      EchoPageRoute<void>(
        context: context,
        builder: (context) => AlbumDetailPage(
          albumId: album.id,
          initialAlbum: album,
          heroTag: _coverTag(album),
        ),
      ),
    );
  }
}
