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
import '../../library/widgets/album_options_sheet.dart';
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
    final ready = !ref.watch(homeLayoutReadyProvider).isLoading;
    if (_editing case final entry?) {
      final layout = ref.watch(homeLayoutProvider);
      return HomeInlineEditor(
        key: const ValueKey('home-inline-editor'),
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
    // Changing the recent segment must not rebuild every cached shelf or
    // replace the segmented control while its thumb is still moving.
    ref.watch(
      homeLayoutProvider.select(
        (layout) => (
          layout.order,
          layout.hidden,
          layout.libraryMerged,
          layout.displays,
        ),
      ),
    );
    final layout = ref.read(homeLayoutProvider);
    final sections = ready ? layout.visibleSections : const <HomeSection>[];
    final pins = ref.watch(currentHomePinsProvider);
    final inset = context.echoSpacing.xs;
    final gutter = context.echoPageHorizontalPadding - inset;
    final mix = ref.watch(mixChoiceProvider);
    bool local(HomeSection section) =>
        (section == HomeSection.recentAlbums &&
            ref.read(homeLayoutProvider).recentSongs) ||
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

    return EchoScaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: EchoPageList(
            header: SafeArea(
              bottom: false,
              child: EchoPageHeader(
                title: '音乐流',
                primaryAction: const ServerConnectionPill(),
                inlinePrimaryAction: !layout.libraryMerged,
                trailing: EchoHeaderActions(
                  actions: [
                    if (!context.echoHasDockSearch)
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
            ),
            onRefresh: refresh,
            cacheExtent: 1500,
            padding: EdgeInsets.fromLTRB(
              gutter,
              context.echoSpacing.xs,
              gutter,
              context.echoSpacing.xxl + context.echoShellBottomObstruction,
            ),
            children: !ready
                ? const [DiscoverRecentAlbumLoading()]
                : <Widget>[
                    if (pins.isNotEmpty)
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: inset),
                        child: HomePinsSection(pins: pins),
                      ),
                    if (sections.isEmpty && pins.isEmpty)
                      const EchoEmptyState(
                        title: '首页还没有栏目',
                        description: '在下方选择想看的内容。',
                        icon: AppIcons.tune,
                      ),
                    for (final section in sections)
                      Padding(
                        key: ValueKey(section),
                        padding: EdgeInsets.symmetric(
                          horizontal: section == HomeSection.recentAlbums
                              ? 0
                              : inset,
                        ).copyWith(bottom: context.echoSpacing.xl),
                        child:
                            section == HomeSection.recentAlbums ||
                                local(section)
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
    );
  }

  FutureProvider<Object?>? _discoverySource(HomeSection section) =>
      switch (section) {
        HomeSection.randomSongs => randomSongsProvider,
        HomeSection.newestAlbums => newestAlbumsProvider,
        HomeSection.frequentAlbums => frequentAlbumsProvider,
        _ => null,
      };

  Refreshable<Future<Object?>>? _source(HomeSection section) =>
      switch (section) {
        HomeSection.recentAlbums => recentAlbumsProvider.future,
        HomeSection.favorites => starredProvider.future,
        HomeSection.playlists => playlistsProvider.future,
        _ => _discoverySource(section)?.future,
      };

  bool _failed(HomeSection section, WidgetRef ref) => switch (section) {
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
        if (preview) {
          return _RecentSection(
            songs: layout.recentSongs,
            display: previewDisplay,
            preview: true,
          );
        }
        return Consumer(
          builder: (_, ref, _) {
            final recent = ref.watch(homeLayoutProvider);
            return _RecentSection(
              songs: recent.recentSongs,
              display: recent.displayFor(recent.feedFor(section)!),
              preview: false,
            );
          },
        );
      case HomeSection.newestAlbums:
        header = const EchoSectionHeader(title: '最近入库');
        content = NewestAlbumsSection(
          display: displayFor(HomeFeed.newestAlbums),
        );
      case HomeSection.frequentAlbums:
        header = const EchoSectionHeader(title: '常听专辑');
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
    final gutter = EdgeInsets.symmetric(
      horizontal: preview ? 0 : context.echoSpacing.xs,
    );
    final history = songs && library.isNotEmpty
        ? ref.watch(songHistoryProvider(library))
        : const AsyncData<List<Song>>([]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!preview)
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: context.echoSpacing.sm,
            runSpacing: context.echoSpacing.xs,
            children: [
              Semantics(
                header: true,
                child: EchoPressable(
                  semanticLabel: '最近播放，查看单曲历史',
                  feedbackAlignment: AlignmentDirectional.centerStart,
                  onPressed: () => Navigator.of(context).push<void>(
                    EchoPageRoute<void>(
                      context: context,
                      builder: (_) => const SongHistoryPage(),
                    ),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.echoSpacing.xs,
                      vertical: context.echoSpacing.xxs,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            '最近播放',
                            style: context.echoTypography.headline,
                          ),
                        ),
                        Icon(
                          AppIcons.chevronRight,
                          size: 22,
                          color: context.echoColors.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: gutter,
                child: SizedBox(
                  width:
                      132 *
                      MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
                  child: EchoGlassCluster(
                    blurBackdrop: false,
                    child: EchoSegments(
                      labels: const ['专辑', '单曲'],
                      semanticLabels: const ['最近专辑', '最近单曲'],
                      selected: songs ? 1 : 0,
                      onSelected: (index) {
                        EchoHaptics.play(context, EchoHaptic.selection);
                        ref
                            .read(homeLayoutProvider.notifier)
                            .setRecentSongs(index == 1);
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        if (!preview) SizedBox(height: context.echoSpacing.sm),
        if (!songs)
          Padding(
            padding: gutter,
            child: RecentAlbumsSection(display: display, preview: preview),
          )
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
                          key: ValueKey(song.id),
                          song: song,
                          number: display.style == HomeStyle.numbered
                              ? index + 1
                              : null,
                          onPressed: () => ref
                              .read(playerProvider.notifier)
                              .playQueue(
                                items,
                                startIndex: index,
                                sourceLabel: HomeSection.recentAlbums.label,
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
    final label = (isAlbum ? loadedSongs?.firstOrNull?.album : mix.seed?.title)
        ?.trim();
    final sourceLabel = [
      HomeSection.randomSongs.label,
      if (!random) mix.kind.label,
      if (label != null && label.isNotEmpty) label,
    ].join(' · ');
    Future<void> play(int index) async {
      if (loadedSongs == null || loadedSongs.isEmpty) return;
      await ref
          .read(playerProvider.notifier)
          .playQueue(
            loadedSongs,
            startIndex: index,
            albumQueue: isAlbum,
            sourceLabel: sourceLabel,
          );
    }

    final cardPadding = EdgeInsets.symmetric(
      horizontal: context.echoSpacing.sm - context.echoSpacing.xs,
      vertical: context.echoSpacing.xs,
    );
    Widget padCard(Widget child) =>
        widget.preview ? child : Padding(padding: cardPadding, child: child);

    final content = randomSongsAsync.whenEchoContent(
      skipLoadingOnRefresh: loadedSongs?.isNotEmpty == true,
      data: (songs) {
        if (songs.isEmpty && !random) {
          return padCard(
            DiscoverSectionMessage(
              title: '暂无符合条件的歌曲',
              description: switch (mix.kind) {
                MixKind.similar => '曲库没有返回相似歌曲，请更换曲目或选择其他主题。',
                MixKind.favorites => '给喜欢的歌曲点亮红心后再来看看。',
                _ => '试试换一批，或选择其他主题。',
              },
              icon: AppIcons.music,
            ),
          );
        }
        if (songs.isEmpty) {
          return padCard(
            DiscoverSectionMessage(
              title: loadFailed ? '随心听暂时不可用' : '还没有可播放的歌曲',
              description: loadFailed
                  ? '请检查网络或当前线路，然后重试。'
                  : '音乐库中有歌曲后，这里会准备一组随心选择。',
              icon: loadFailed ? AppIcons.cloudOff : AppIcons.music,
              onRetry: loadFailed
                  ? () => ref.invalidate(randomSongsProvider)
                  : null,
            ),
          );
        }

        final displayCount = _expanded ? songs.length : widget.display.count;
        final visibleSongs = songs.take(displayCount).toList(growable: false);
        final hasMoreToggle =
            !widget.preview && songs.length > widget.display.count;

        return LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1);
            final columns = textScale > 1.3 || constraints.maxWidth < 720
                ? 1
                : 2;
            if (columns == 1 && !widget.preview) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var index = 0; index < visibleSongs.length; index++)
                    EchoCanvasGroupSlot(
                      isFirst: index == 0,
                      isLast:
                          index == visibleSongs.length - 1 && !hasMoreToggle,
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
                  if (hasMoreToggle)
                    EchoCanvasGroupFooterAction(
                      icon: _expanded
                          ? AppIcons.chevronUp
                          : AppIcons.chevronDown,
                      label: _expanded ? '收起' : '更多歌曲',
                      onPressed: () => setState(() => _expanded = !_expanded),
                    ),
                ],
              );
            }

            final gap = context.echoSpacing.md;
            final itemWidth =
                (constraints.maxWidth -
                    (widget.preview ? 0 : cardPadding.horizontal) -
                    gap * (columns - 1)) /
                columns;

            return padCard(
              Column(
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
                  if (hasMoreToggle) ...<Widget>[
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
              ),
            );
          },
        );
      },
      loading: () => padCard(const DiscoverSongLoading()),
      error: (error, stackTrace) => padCard(
        DiscoverSectionMessage(
          title: '随心听加载失败',
          description: mix.kind == MixKind.similar
              ? '请检查网络和曲库的相似歌曲支持，或选择其他主题。'
              : '请检查网络或切换线路后重试。',
          icon: AppIcons.cloudOff,
          onRetry: () => ref.invalidate(source),
        ),
      ),
    );

    if (widget.preview) return content;
    final spacing = context.echoSpacing;
    return Column(
      key: const Key('discover-random-mix'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EchoGlassCluster(
          blurBackdrop: false,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: spacing.xs,
            runSpacing: spacing.xs,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Semantics(
                      header: true,
                      child: Text(
                        '随心听',
                        style: context.echoTypography.headline,
                      ),
                    ),
                  ),
                  SizedBox(width: spacing.xs),
                  EchoGlassOrb(
                    label: '播放随心听',
                    icon: AppIcons.play,
                    haptic: EchoHaptic.detent,
                    onPressed: loadedSongs == null || loadedSongs.isEmpty
                        ? null
                        : () => play(0),
                  ),
                ],
              ),
              EchoGlassSurface(
                interactive: true,
                color: context.echoColors.surface,
                radius: 24,
                clip: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: EchoButton.ghost(
                        pill: true,
                        label: mix.kind.label,
                        semanticLabel: '选择随心听：${mix.kind.label}',
                        trailingIcon: AppIcons.chevronDown,
                        onPressed: () => _chooseMix(mix),
                      ),
                    ),
                    SizedBox(
                      height: 18,
                      child: VerticalDivider(
                        width: spacing.xs,
                        color: context.echoColors.divider,
                      ),
                    ),
                    EchoIconButton(
                      icon: AppIcons.refresh,
                      label: '换一批',
                      onPressed: randomSongsAsync.isLoading
                          ? null
                          : () {
                              EchoHaptics.play(context, EchoHaptic.control);
                              setState(() => _expanded = false);
                              ref.invalidate(source);
                            },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (label != null && label.isNotEmpty)
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.echoTypography.body.copyWith(
              color: context.echoColors.muted,
            ),
          ),
        SizedBox(height: spacing.sm),
        EchoCanvasGroup(child: content),
      ],
    );
  }
}

class RecentAlbumsSection extends ConsumerWidget {
  const RecentAlbumsSection({
    super.key,
    required this.display,
    this.preview = false,
  });

  final HomeDisplay display;
  final bool preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albumsAsync = ref.watch(recentAlbumsProvider);
    final loadFailed = ref.watch(recentAlbumsLoadFailedProvider);
    final content = _AlbumAsyncSection(
      albumsAsync: albumsAsync,
      loadFailed: loadFailed,
      emptyTitle: '暂无最近播放',
      emptyDescription: '播放过的专辑会出现在这里，方便再次打开。',
      errorTitle: '最近播放加载失败',
      onRetry: () => ref.invalidate(recentAlbumsProvider),
      section: HomeSection.recentAlbums,
      display: display,
    );
    if (preview) return content;
    return VisibleRemoteRetryScope(
      branchIndex: discoverBranchIndex,
      debugLabel: HomeSection.recentAlbums.name,
      isLoading: albumsAsync.isLoading,
      shouldRetry: (_) => loadFailed || albumsAsync.hasError,
      onRetry: (ref) => ref.invalidate(recentAlbumsProvider),
      child: content,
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
      section: HomeSection.frequentAlbums,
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
      section: HomeSection.newestAlbums,
      display: display,
    );
  }
}

class _AlbumAsyncSection extends ConsumerWidget {
  const _AlbumAsyncSection({
    required this.albumsAsync,
    required this.loadFailed,
    required this.emptyTitle,
    required this.emptyDescription,
    required this.errorTitle,
    required this.onRetry,
    required this.section,
    required this.display,
  });

  final AsyncValue<List<Album>> albumsAsync;
  final bool loadFailed;
  final String emptyTitle;
  final String emptyDescription;
  final String errorTitle;
  final VoidCallback onRetry;
  final HomeSection section;
  final HomeDisplay display;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void showOptions(Album album) {
      showAlbumOptionsSheet(context: context, ref: ref, album: album);
    }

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
            sectionLabel: section.label,
            heroTagFor: _coverTag,
            onAlbumPressed: (album) => _openAlbum(context, album),
            onAlbumLongPress: showOptions,
          ),
          HomeStyle.shelf => DiscoverFrequentAlbumShelf(
            albums: albums,
            heroTagFor: _coverTag,
            onAlbumPressed: (album) => _openAlbum(context, album),
            onAlbumLongPress: showOptions,
          ),
          HomeStyle.grid => CoverGrid(
            children: [
              for (final album in albums)
                EchoAlbumTile(
                  album: album,
                  heroTag: _coverTag(album),
                  onPressed: () => _openAlbum(context, album),
                  onLongPress: () => showOptions(album),
                  allowFullText:
                      MediaQuery.textScalerOf(context).scale(1) > 1.3,
                ),
            ],
          ),
          _ => DiscoverAlbumRail(
            albums: albums,
            heroTagFor: _coverTag,
            onAlbumPressed: (album) => _openAlbum(context, album),
            onAlbumLongPress: showOptions,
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
  String _coverTag(Album album) => 'discover-${section.name}-album-${album.id}';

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
