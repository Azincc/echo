import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/album.dart';
import '../../../data/models/song.dart';
import '../../../providers/discover_mix_provider.dart';
import '../../../providers/home_layout_provider.dart';
import '../../../providers/home_pins_provider.dart';
import '../../../providers/song_history_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/playlist_provider.dart';
import '../../../providers/navigation_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/cover_grid.dart';
import '../../../widgets/server_connection_pill.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../library/pages/album_detail_page.dart';
import '../../library/pages/library_page.dart';
import '../../library/widgets/library_assets_section.dart';
import '../../library/widgets/library_collection_components.dart';
import '../../settings/pages/app_settings_page.dart';
import '../../player/widgets/song_options_sheet.dart';
import '../widgets/discover_media_widgets.dart';
import '../widgets/home_inline_editor.dart';
import '../widgets/home_pins.dart';
import 'home_layout_editor_page.dart';
import 'search_page.dart';
import 'song_history_page.dart';

class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});

  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  LocalHistoryEntry? _editing;

  void _startEditing() {
    if (_editing != null) return;
    // The shell checks the branch Navigator before sending Android to the
    // background. Back should discard the draft, not leave the application.
    final entry = LocalHistoryEntry(
      onRemove: () {
        if (mounted) setState(() => _editing = null);
      },
    );
    ModalRoute.of(context)!.addLocalHistoryEntry(entry);
    setState(() => _editing = entry);
  }

  @override
  Widget build(BuildContext context) {
    final layout = ref.watch(homeLayoutProvider);
    final ready = !ref.watch(homeLayoutReadyProvider).isLoading;
    if (_editing case final entry?) {
      return HomeInlineEditor(
        key: ObjectKey(layout),
        initial: layout,
        preview: (draft, section, display) =>
            _sectionContent(context, section, draft, previewDisplay: display),
        onCancel: entry.remove,
        onDone: (draft) {
          entry.remove();
          ref.read(homeLayoutProvider.notifier).apply(draft);
        },
      );
    }
    final sections = ready ? layout.visibleSections : const <HomeSection>[];
    final pins = ref.watch(currentHomePinsProvider);
    final mix = ref.watch(mixChoiceProvider);
    bool local(HomeSection section) =>
        (section == HomeSection.recentAlbums && layout.recentSongs) ||
        (section == HomeSection.randomSongs && mix.kind != MixKind.random);

    Future<void> refresh() async {
      if (sections.contains(HomeSection.randomSongs) &&
          mix.kind != MixKind.random) {
        ref.invalidate(customMixProvider(mix));
      }
      await Future.wait([
        if (sections.contains(HomeSection.listeningAndDownloads))
          refreshLibraryListeningStats(ref),
        for (final section in sections)
          if (!local(section))
            if (_source(section) case final source?) ref.refresh(source),
      ]);
    }

    return Scaffold(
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
                  EchoIconButton(
                    icon: AppIcons.tune,
                    label: '编辑首页',
                    onPressed: ready ? _startEditing : null,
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
                          if (pins.isNotEmpty) HomePinsSection(pins: pins),
                          if (sections.isEmpty && pins.isEmpty)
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
                              child: local(section)
                                  ? _sectionContent(context, section, layout)
                                  : _buildSection(context, section, layout),
                            ),
                          Align(
                            alignment: Alignment.center,
                            child: EchoButton.secondary(
                              label: '调整首页',
                              leadingIcon: AppIcons.tune,
                              onPressed: () => Navigator.of(context).push<void>(
                                EchoPageRoute<void>(
                                  context: context,
                                  builder: (_) => const HomeLayoutEditorPage(),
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
    );
  }

  FutureProvider<Object?>? _discoverySource(HomeSection section) =>
      switch (section) {
        HomeSection.recentAlbums => recentAlbumsProvider,
        HomeSection.randomSongs => randomSongsProvider,
        HomeSection.newestAlbums => newestAlbumsProvider,
        HomeSection.frequentAlbums => frequentAlbumsProvider,
        _ => null,
      };

  Refreshable<Future<Object?>>? _source(HomeSection section) =>
      switch (section) {
        HomeSection.favorites => starredProvider.future,
        HomeSection.playlists => playlistsProvider.future,
        _ => _discoverySource(section)?.future,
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
    _ => false,
  };

  Widget _buildSection(
    BuildContext context,
    HomeSection section,
    HomeLayout layout,
  ) {
    final content = _sectionContent(context, section, layout);
    final source = _discoverySource(section);
    // The library sections already manage their own retries.
    if (source == null) return content;
    return Consumer(
      child: content,
      builder: (_, ref, child) => VisibleRemoteRetryScope(
        branchIndex: discoverBranchIndex,
        debugLabel: section.name,
        isLoading: ref.watch(source.select((value) => value.isLoading)),
        shouldRetry: (ref) => _failed(section, ref),
        onRetry: (ref) => ref.invalidate(source),
        child: child!,
      ),
    );
  }

  Widget _sectionContent(
    BuildContext context,
    HomeSection section,
    HomeLayout layout, {
    HomeDisplay? previewDisplay,
  }) {
    final preview = previewDisplay != null;
    HomeDisplay displayFor(HomeFeed feed) =>
        previewDisplay ?? layout.displayFor(feed);
    final Widget header;
    final Widget content;
    switch (section) {
      case HomeSection.recentAlbums:
        return _RecentSection(
          songs: layout.recentSongs,
          display: displayFor(layout.feedFor(section)!),
          preview: preview,
        );
      case HomeSection.newestAlbums:
        header = const EchoSectionHeader(
          title: '最近入库',
          description: '刚加入音乐库的专辑。',
        );
        content = NewestAlbumsSection(
          display: displayFor(HomeFeed.newestAlbums),
        );
      case HomeSection.frequentAlbums:
        header = const EchoSectionHeader(
          title: '常听专辑',
          description: '你最近反复回到的声音。',
        );
        content = FrequentAlbumsSection(
          display: displayFor(HomeFeed.frequentAlbums),
        );
      case HomeSection.randomSongs:
        return RandomSongsSection(
          display: displayFor(HomeFeed.randomSongs),
          preview: preview,
        );
      case HomeSection.favorites:
        return const LibraryFavoritesSection();
      case HomeSection.playlists:
        final display = displayFor(HomeFeed.playlists);
        return LibraryPlaylistsSection(
          grid: display.style == HomeStyle.grid,
          limit: display.count,
          preview: preview,
        );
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
    if (preview) return content;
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

class _RecentSection extends ConsumerWidget {
  const _RecentSection({
    required this.songs,
    required this.display,
    required this.preview,
  });

  final bool songs;
  final HomeDisplay display;
  final bool preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(homeLibraryIdProvider);
    final history = songs && library.isNotEmpty
        ? ref.watch(songHistoryProvider(library))
        : const AsyncData<List<Song>>([]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!preview)
          EchoSectionHeader(
            title: '最近播放',
            trailing: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.echoColors.raised,
                    borderRadius: context.echoRadii.pill,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final showSongs in [false, true])
                        EchoPressable(
                          semanticLabel: showSongs ? '最近单曲' : '最近专辑',
                          selected: showSongs == songs,
                          onPressed: () => ref
                              .read(homeLayoutProvider.notifier)
                              .setRecentSongs(showSongs),
                          child: Container(
                            constraints: BoxConstraints(
                              minWidth:
                                  context.echoInteraction.minimumTouchTarget,
                              minHeight:
                                  context.echoInteraction.minimumTouchTarget,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: context.echoRadii.pill,
                              color: showSongs == songs
                                  ? context.echoColors.accent.withValues(
                                      alpha: .14,
                                    )
                                  : null,
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: context.echoSpacing.sm,
                            ),
                            child: Center(
                              widthFactor: 1,
                              heightFactor: 1,
                              child: Text(
                                showSongs ? '单曲' : '专辑',
                                style: context.echoTypography.label.copyWith(
                                  color: showSongs == songs
                                      ? context.echoColors.accent
                                      : context.echoColors.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                EchoButton.ghost(
                  label: '单曲历史',
                  onPressed: () => Navigator.of(context).push<void>(
                    EchoPageRoute<void>(
                      context: context,
                      builder: (_) => const SongHistoryPage(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (!preview) SizedBox(height: context.echoSpacing.sm),
        if (!songs)
          RecentAlbumsSection(display: display)
        else
          history.whenEchoContent(
            loading: () => const DiscoverSongLoading(count: 3),
            error: (_, _) => DiscoverSectionMessage(
              title: '无法读取单曲历史',
              description: '请重新读取本机记录。',
              icon: AppIcons.history,
              onRetry: () => ref.invalidate(songHistoryProvider(library)),
            ),
            data: (items) => items.isEmpty
                ? const DiscoverSectionMessage(
                    title: '还没有听过的歌曲',
                    description: '在本机听过的歌曲会出现在这里。',
                    icon: AppIcons.history,
                  )
                : Column(
                    children: [
                      for (final (index, song)
                          in items.take(display.count).indexed)
                        DiscoverSongTile(
                          song: song,
                          number: display.style == HomeStyle.numbered
                              ? index + 1
                              : null,
                          onPressed: () => ref
                              .read(playerProvider.notifier)
                              .playQueue(
                                items,
                                startIndex: index,
                                sourceLabel: '单曲历史',
                              ),
                          onOpenActions: () => showSongOptionsSheet(
                            context: context,
                            song: song,
                          ),
                        ),
                    ],
                  ),
          ),
      ],
    );
  }
}

class RandomSongsSection extends ConsumerStatefulWidget {
  const RandomSongsSection({
    super.key,
    required this.display,
    required this.preview,
  });

  final HomeDisplay display;
  final bool preview;

  @override
  ConsumerState<RandomSongsSection> createState() => _RandomSongsSectionState();
}

class _RandomSongsSectionState extends ConsumerState<RandomSongsSection> {
  bool _expanded = false;

  Future<void> _chooseMix(MixChoice current) async {
    final song = ref.read(playerProvider).currentSong;
    final libraryId = ref.read(homeLibraryIdProvider);
    final kind = await showEchoBottomSheet<MixKind>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (context) => EchoBottomSheet(
        title: '选择随心听',
        constrainToAvailableHeight: true,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final kind in MixKind.values)
                if (kind != MixKind.similar ||
                    (song != null && !song.isPreview))
                  EchoActionRow(
                    icon: kind == current.kind
                        ? AppIcons.check
                        : AppIcons.music,
                    title: kind.label,
                    selected: kind == current.kind,
                    subtitle: kind == MixKind.similar
                        ? song?.title
                        : kind.description,
                    onPressed: () => Navigator.pop(context, kind),
                  ),
            ],
          ),
        ),
      ),
    );
    if (!mounted ||
        kind == null ||
        libraryId != ref.read(homeLibraryIdProvider)) {
      return;
    }
    ref.read(mixChoiceProvider.notifier).state = (
      kind: kind,
      seed: kind == MixKind.similar ? song : null,
    );
    setState(() => _expanded = false);
  }

  @override
  Widget build(BuildContext context) {
    final mix = ref.watch(mixChoiceProvider);
    final random = mix.kind == MixKind.random;
    final source = random ? randomSongsProvider : customMixProvider(mix);
    final randomSongsAsync = ref.watch(source);
    final loadFailed = random && ref.watch(randomSongsLoadFailedProvider);
    final loadedSongs = randomSongsAsync.valueOrNull;
    final isAlbum = mix.kind == MixKind.album;
    final label = isAlbum ? loadedSongs?.firstOrNull?.album : mix.seed?.title;
    final sourceLabel = random
        ? '随心听'
        : '${mix.kind.label}${label == null ? '' : ' · $label'}';
    void play(int index) {
      if (loadedSongs == null || loadedSongs.isEmpty) return;
      ref
          .read(playerProvider.notifier)
          .playQueue(
            loadedSongs,
            startIndex: index,
            albumQueue: isAlbum,
            sourceLabel: sourceLabel,
          );
    }

    final content = randomSongsAsync.whenEchoContent(
      skipLoadingOnRefresh: loadedSongs?.isNotEmpty == true,
      data: (songs) {
        if (songs.isEmpty && !random) {
          return DiscoverSectionMessage(
            title: '暂无符合条件的歌曲',
            description: switch (mix.kind) {
              MixKind.similar => '曲库没有返回相似歌曲，请更换曲目或选择其他主题。',
              MixKind.favorites => '给喜欢的歌曲点亮红心后再来看看。',
              _ => '试试换一批，或选择其他主题。',
            },
            icon: AppIcons.music,
          );
        }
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

        final displayCount = _expanded ? songs.length : widget.display.count;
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
                          number: widget.display.style == HomeStyle.numbered
                              ? index + 1
                              : null,
                          onPressed: () => play(index),
                          onOpenActions: () => showSongOptionsSheet(
                            context: context,
                            song: visibleSongs[index],
                          ),
                        ),
                      ),
                  ],
                ),
                if (!widget.preview &&
                    songs.length > widget.display.count) ...<Widget>[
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
        description: mix.kind == MixKind.similar
            ? '请检查网络和曲库的相似歌曲支持，或选择其他主题。'
            : '请检查网络或切换线路后重试。',
        icon: AppIcons.cloudOff,
        onRetry: () => ref.invalidate(source),
      ),
    );

    if (widget.preview) return content;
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
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: context.echoSpacing.sm,
                runSpacing: context.echoSpacing.xs,
                children: [
                  Semantics(
                    header: true,
                    child: Text('随心听', style: context.echoTypography.headline),
                  ),
                  EchoButton.primary(
                    label: '立即播放',
                    semanticLabel: '播放随心听',
                    leadingIcon: isAlbum ? AppIcons.play : AppIcons.shuffle,
                    onPressed: loadedSongs == null || loadedSongs.isEmpty
                        ? null
                        : () => play(0),
                  ),
                ],
              ),
            ),
            if (label != null)
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: context.echoTypography.body.copyWith(
                  color: context.echoColors.muted,
                ),
              ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                EchoButton.ghost(
                  label: mix.kind.label,
                  semanticLabel: '选择随心听：${mix.kind.label}',
                  trailingIcon: AppIcons.chevronDown,
                  onPressed: () => _chooseMix(mix),
                ),
                EchoButton.ghost(
                  label: '换一批',
                  leadingIcon: AppIcons.refresh,
                  onPressed: randomSongsAsync.isLoading
                      ? null
                      : () {
                          setState(() => _expanded = false);
                          ref.invalidate(source);
                        },
                ),
              ],
            ),
            SizedBox(height: context.echoSpacing.xs),
            content,
          ],
        ),
      ),
    );
  }
}

class RecentAlbumsSection extends ConsumerWidget {
  const RecentAlbumsSection({super.key, required this.display});

  final HomeDisplay display;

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
      feed: HomeFeed.recentAlbums,
      display: display,
    );
  }
}

class FrequentAlbumsSection extends ConsumerWidget {
  const FrequentAlbumsSection({super.key, required this.display});

  final HomeDisplay display;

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
      feed: HomeFeed.frequentAlbums,
      display: display,
    );
  }
}

class NewestAlbumsSection extends ConsumerWidget {
  const NewestAlbumsSection({super.key, required this.display});

  final HomeDisplay display;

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
      feed: HomeFeed.newestAlbums,
      display: display,
    );
  }
}

class _AlbumAsyncSection extends StatelessWidget {
  const _AlbumAsyncSection({
    required this.albumsAsync,
    required this.loadFailed,
    required this.emptyTitle,
    required this.emptyDescription,
    required this.errorTitle,
    required this.onRetry,
    required this.feed,
    required this.display,
  });

  final AsyncValue<List<Album>> albumsAsync;
  final bool loadFailed;
  final String emptyTitle;
  final String emptyDescription;
  final String errorTitle;
  final VoidCallback onRetry;
  final HomeFeed feed;
  final HomeDisplay display;

  @override
  Widget build(BuildContext context) {
    return albumsAsync.whenEchoContent(
      skipLoadingOnRefresh: albumsAsync.valueOrNull?.isNotEmpty == true,
      data: (items) {
        final albums = items.take(display.count).toList(growable: false);
        if (albums.isEmpty) {
          return DiscoverSectionMessage(
            title: loadFailed ? errorTitle : emptyTitle,
            description: loadFailed ? '请检查网络或当前线路，然后重试。' : emptyDescription,
            icon: loadFailed ? AppIcons.cloudOff : AppIcons.albumOutline,
            onRetry: loadFailed ? onRetry : null,
          );
        }
        return switch (display.style) {
          HomeStyle.spotlight => DiscoverRecentAlbumRail(
            albums: albums,
            heroTagFor: _coverTag,
            onAlbumPressed: (album) => _openAlbum(context, album),
          ),
          HomeStyle.shelf => DiscoverFrequentAlbumShelf(
            albums: albums,
            heroTagFor: _coverTag,
            onAlbumPressed: (album) => _openAlbum(context, album),
          ),
          HomeStyle.grid => CoverGrid(
            children: [
              for (final album in albums)
                EchoAlbumTile(
                  album: album,
                  heroTag: _coverTag(album),
                  onPressed: () => _openAlbum(context, album),
                  allowFullText:
                      MediaQuery.textScalerOf(context).scale(1) > 1.3,
                ),
            ],
          ),
          _ => DiscoverAlbumRail(
            albums: albums,
            heroTagFor: _coverTag,
            onAlbumPressed: (album) => _openAlbum(context, album),
          ),
        };
      },
      loading: () => switch (display.style) {
        HomeStyle.spotlight => const DiscoverRecentAlbumLoading(),
        HomeStyle.shelf => const DiscoverFrequentAlbumLoading(),
        _ => const DiscoverAlbumLoading(),
      },
      error: (error, stackTrace) => DiscoverSectionMessage(
        title: errorTitle,
        description: '请检查网络或切换线路后重试。',
        icon: AppIcons.cloudOff,
        onRetry: onRetry,
      ),
    );
  }

  // Two shelves may now share both a style and an album.
  String _coverTag(Album album) => 'discover-${feed.name}-album-${album.id}';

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
