import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/playlist.dart';
import '../../../data/models/song.dart';
import '../../../data/repositories/music_repository.dart';
import '../../../providers/api_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/playlist_provider.dart';
import '../../../widgets/song_list_item.dart';
import '../../library/pages/album_detail_page.dart';
import '../../library/pages/artist_detail_page.dart';
import '../../library/pages/playlist_detail_page.dart';
import '../../library/widgets/library_collection_components.dart';
import '../../player/widgets/song_options_sheet.dart';

Future<void> playSearchResult(
  BuildContext context,
  WidgetRef ref,
  String query,
  List<Song> songs,
  int index,
) async {
  final libraryId = ref.read(activeLibraryProvider)?.id;
  final player = ref.read(playerProvider.notifier);
  final label = '搜索 · $query';
  FocusScope.of(context).unfocus();
  await player.playQueue(songs, startIndex: index, sourceLabel: label);
  if (!context.mounted || ref.read(activeLibraryProvider)?.id != libraryId) {
    return;
  }
  final state = ref.read(playerProvider);
  if (state.sourceLabel != label ||
      state.restoreLabel == null ||
      state.currentSong?.id != songs[index].id) {
    return;
  }
  showEchoMessage(
    context,
    '已改播搜索结果',
    actionLabel: '恢复原队列',
    onAction: () {
      if (!context.mounted ||
          ref.read(activeLibraryProvider)?.id != libraryId) {
        return;
      }
      final current = ref.read(playerProvider);
      if (current.restoreLabel == state.restoreLabel &&
          current.sourceLabel == label) {
        ref.read(playerProvider.notifier).restorePreviousQueue();
      }
    },
  );
}

enum _Filter {
  all('综合'),
  song('歌曲'),
  album('专辑'),
  artist('歌手'),
  playlist('歌单');

  const _Filter(this.label);
  final String label;
}

class SearchResultsList extends ConsumerStatefulWidget {
  const SearchResultsList({
    super.key,
    required this.query,
    required this.firstPage,
    required this.playlists,
    required this.playlistFailed,
    required this.searchFailed,
    required this.onSelected,
  });

  final String query;
  final SearchResult firstPage;
  final List<Playlist> playlists;
  final bool playlistFailed;
  final bool searchFailed;
  final VoidCallback onSelected;

  @override
  ConsumerState<SearchResultsList> createState() => _SearchResultsListState();
}

class _SearchResultsListState extends ConsumerState<SearchResultsList> {
  _Filter _filter = _Filter.all;
  late final _songs = _CategoryResults<Song>(
    SearchCategory.song,
    widget.firstPage.songs,
    (page) => page.songs,
    (s) => s.id,
  );
  late final _albums = _CategoryResults<Album>(
    SearchCategory.album,
    widget.firstPage.albums,
    (page) => page.albums,
    (a) => a.id,
  );
  late final _artists = _CategoryResults<Artist>(
    SearchCategory.artist,
    widget.firstPage.artists,
    (page) => page.artists,
    (a) => a.id,
  );

  Future<void> _loadMore<T>(_CategoryResults<T> section) async {
    if (!section.hasMore || section.loading) return;
    setState(() {
      section.loading = true;
      section.failed = false;
    });
    try {
      final repository = ref.read(musicRepositoryProvider);
      if (repository == null) throw StateError('没有可用的音乐库');
      await ref.read(ensureActiveAddressProvider)();
      if (!mounted) return;
      final result = await repository.searchCategoryPage(
        query: widget.query,
        category: section.category,
        offset: section.offset,
      );
      if (!mounted) return;
      setState(() {
        section.append(result);
        section.loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        section.failed = true;
        section.loading = false;
      });
    }
  }

  void _select(_Filter filter) {
    FocusScope.of(context).unfocus();
    setState(() => _filter = filter);
  }

  Object? _bestMatch() {
    final term = widget.query.toLowerCase();
    bool exact(String text) => text.trim().toLowerCase() == term;
    return _artists.items.where((item) => exact(item.name)).firstOrNull ??
        _albums.items.where((item) => exact(item.name)).firstOrNull ??
        widget.playlists.where((item) => exact(item.name)).firstOrNull ??
        _songs.items.where((item) => exact(item.title)).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final count =
        _songs.items.length +
        _albums.items.length +
        _artists.items.length +
        widget.playlists.length;
    final summary = _songs.hasMore || _albums.hasMore || _artists.hasMore
        ? '已找到至少 $count 项结果'
        : '找到 $count 项结果';
    final best = _filter == _Filter.all ? _bestMatch() : null;
    final sections = [
      ..._section(_Filter.song, _songs.items, best, _songs),
      ..._section(_Filter.album, _albums.items, best, _albums),
      ..._section(_Filter.artist, _artists.items, best, _artists),
      ..._section(_Filter.playlist, widget.playlists, best),
    ];
    final padding = context.echoPageHorizontalPadding;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: padding),
              child: _SearchFilters(selected: _filter, onChanged: _select),
            ),
            Expanded(
              child: KeyedSubtree(
                key: PageStorageKey((widget.query, _filter)),
                child: CustomScrollView(
                  key: const ValueKey<String>('search_results_list'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        padding,
                        context.echoSpacing.xs,
                        padding,
                        context.echoSpacing.xxl +
                            context.echoShellBottomObstruction,
                      ),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          if (_filter == _Filter.all)
                            SliverToBoxAdapter(
                              child: Semantics(
                                key: const ValueKey<String>(
                                  'search_results_summary',
                                ),
                                container: true,
                                liveRegion: true,
                                excludeSemantics: true,
                                label: '“${widget.query}”搜索完成，$summary',
                                child: Text(
                                  summary,
                                  style: context.echoTypography.metadata
                                      .copyWith(
                                        color: context.echoColors.muted,
                                      ),
                                ),
                              ),
                            ),
                          if (widget.playlistFailed || widget.searchFailed)
                            SliverToBoxAdapter(
                              child: EchoButton.ghost(
                                label: widget.playlistFailed
                                    ? '歌单加载失败，重试'
                                    : '音乐搜索失败，重试',
                                onPressed: () {
                                  if (widget.playlistFailed) {
                                    ref.invalidate(playlistsProvider);
                                  }
                                  if (widget.searchFailed) {
                                    ref.invalidate(
                                      searchProvider(widget.query),
                                    );
                                  }
                                },
                              ),
                            ),
                          if (best != null)
                            SliverToBoxAdapter(
                              child: Column(
                                children: [
                                  EchoSectionHeader(
                                    title: '最佳匹配',
                                    padding: EdgeInsets.only(
                                      top: context.echoSpacing.md,
                                    ),
                                  ),
                                  _row(
                                    best,
                                    best is Song
                                        ? _songs.items.indexOf(best)
                                        : 0,
                                  ),
                                ],
                              ),
                            ),
                          ...sections,
                          if (sections.isEmpty && best == null)
                            SliverToBoxAdapter(
                              child: EchoEmptyState(
                                title: '没有匹配的${_filter.label}',
                                description: '可以尝试更短的关键词，或查看其他分类。',
                                icon: AppIcons.fileSearch,
                                actionLabel: '查看综合结果',
                                onAction: () => _select(_Filter.all),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _open(Widget page) {
    FocusScope.of(context).unfocus();
    widget.onSelected();
    Navigator.of(
      context,
    ).push<void>(EchoPageRoute<void>(context: context, builder: (_) => page));
  }

  Widget _row(Object item, int index) {
    final padding = EdgeInsets.symmetric(vertical: context.echoSpacing.xs);
    switch (item) {
      case Song song:
        void options() {
          widget.onSelected();
          showSongOptionsSheet(context: context, song: song);
        }
        return SongListItem(
          song: song,
          index: index,
          variant: SongListItemVariant.standard,
          contentPadding: padding,
          onTap: () {
            widget.onSelected();
            playSearchResult(context, ref, widget.query, _songs.items, index);
          },
          onLongPress: options,
          onMorePressed: options,
        );
      case Album album:
        final tag = 'search-album-${album.id}';
        return EchoAlbumRow(
          album: album,
          heroTag: tag,
          contentPadding: padding,
          onPressed: () => _open(
            AlbumDetailPage(
              albumId: album.id,
              initialAlbum: album,
              heroTag: tag,
            ),
          ),
        );
      case Artist artist:
        final tag = 'search-artist-${artist.id}';
        return EchoArtistRow(
          artist: artist,
          heroTag: tag,
          contentPadding: padding,
          onPressed: () => _open(
            ArtistDetailPage(
              artistId: artist.id,
              initialArtist: artist,
              heroTag: tag,
            ),
          ),
        );
      case Playlist playlist:
        return EchoActionRow(
          title: playlist.name,
          icon: AppIcons.playlist,
          subtitle: '歌单 · ${playlist.songCount} 首',
          onPressed: () => _open(
            PlaylistDetailPage(
              playlistId: playlist.id,
              initialPlaylist: playlist,
            ),
          ),
        );
      default:
        throw StateError('Unsupported search result');
    }
  }

  List<Widget> _section<T extends Object>(
    _Filter type,
    List<T> items,
    Object? best, [
    _CategoryResults<T>? section,
  ]) {
    if (_filter != _Filter.all && _filter != type || items.isEmpty) return [];
    // Preserve original song indexes even when the best match is shown above.
    const previewLimit = 3;
    final preview = _filter == _Filter.all
        ? items.indexed
              .where((entry) => !identical(entry.$2, best))
              .take(previewLimit + 1)
              .toList()
        : null;
    if (preview != null && preview.isEmpty) return [];
    final hasAll =
        preview != null &&
        (preview.length > previewLimit || section?.hasMore == true);
    final label = type.label;
    return [
      if (preview != null)
        SliverToBoxAdapter(
          child: EchoSectionHeader(
            key: ValueKey<String>('search_section_${type.name}s'),
            title: label,
            padding: EdgeInsets.only(
              top: context.echoSpacing.md,
              bottom: context.echoSpacing.xs,
            ),
            actionLabel: hasAll ? '查看全部' : null,
            onAction: () => _select(type),
          ),
        ),
      SliverList.builder(
        itemCount: preview == null
            ? items.length
            : preview.length.clamp(0, previewLimit),
        itemBuilder: (context, index) {
          final original = preview?[index].$1 ?? index;
          return _row(items[original], original);
        },
      ),
      if (preview == null && section != null && section.hasMore)
        SliverToBoxAdapter(
          child: EchoContentReveal(
            loading: section.loading,
            skeleton: Semantics(
              liveRegion: true,
              label: '正在加载$label',
              child: SizedBox(
                height: context.echoInteraction.buttonHeight,
                child: const Center(
                  child: EchoSkeleton.line(width: 108, height: 18),
                ),
              ),
            ),
            child: EchoButton.ghost(
              label: section.failed ? '加载失败，重试$label' : '查看更多$label',
              onPressed: () => _loadMore(section),
            ),
          ),
        ),
    ];
  }
}

class _SearchFilters extends StatelessWidget {
  const _SearchFilters({required this.selected, required this.onChanged});
  final _Filter selected;
  final ValueChanged<_Filter> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final radius = context.echoRadii.pill;
    return LayoutBuilder(
      builder: (context, constraints) {
        final minimumWidth =
            MediaQuery.textScalerOf(context).scale(13) * 2 +
            context.echoSpacing.md;
        final wide =
            constraints.maxWidth / _Filter.values.length >= minimumWidth;
        final bar = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final type in _Filter.values)
              SizedBox(
                width: wide
                    ? constraints.maxWidth / _Filter.values.length
                    : minimumWidth,
                child: EchoPressable(
                  key: ValueKey('search_filter_${type.name}'),
                  semanticLabel: '搜索分类：${type.label}',
                  onPressed: () => onChanged(type),
                  selected: selected == type,
                  borderRadius: radius,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      color: type == selected
                          ? colors.accent.withValues(alpha: 0.14)
                          : Colors.transparent,
                    ),
                    child: Center(
                      child: Text(
                        type.label,
                        style: context.echoTypography.label.copyWith(
                          color: selected == type
                              ? colors.accent
                              : colors.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
        return EchoSurface(
          level: EchoSurfaceLevel.raised,
          borderRadius: radius,
          child: SizedBox(
            height: context.echoInteraction.minimumTouchTarget,
            child: wide
                ? bar
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: bar,
                  ),
          ),
        );
      },
    );
  }
}

class _CategoryResults<T> {
  _CategoryResults(this.category, this.items, this.select, this.idOf)
    : offset = items.length,
      hasMore = items.length >= category.pageSize;

  final SearchCategory category;
  final List<T> Function(SearchResult) select;
  final String Function(T) idOf;
  List<T> items;
  int offset;
  bool hasMore;
  bool loading = false;
  bool failed = false;

  void append(SearchResult page) {
    final received = select(page);
    final ids = items.map(idOf).toSet();
    final added = received.where((item) => ids.add(idOf(item))).toList();
    items = [...items, ...added];
    offset += received.length;
    hasMore = received.length >= category.pageSize && added.isNotEmpty;
  }
}
