import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../data/models/song.dart';
import '../../../data/repositories/music_repository.dart';
import '../../../providers/api_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/song_list_item.dart';
import '../../library/pages/album_detail_page.dart';
import '../../library/pages/artist_detail_page.dart';
import '../../library/widgets/library_collection_components.dart';
import '../../player/widgets/song_options_sheet.dart';

class SearchResultsList extends ConsumerStatefulWidget {
  const SearchResultsList({
    super.key,
    required this.query,
    required this.firstPage,
  });

  final String query;
  final SearchResult firstPage;

  @override
  ConsumerState<SearchResultsList> createState() => _SearchResultsListState();
}

class _SearchResultsListState extends ConsumerState<SearchResultsList> {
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
      await ref.read(ensureActiveAddressProvider.future);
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

  @override
  Widget build(BuildContext context) {
    final count =
        _songs.items.length + _albums.items.length + _artists.items.length;
    final summary = _songs.hasMore || _albums.hasMore || _artists.hasMore
        ? '已显示 $count 项结果'
        : '找到 $count 项结果';
    final rowPadding = EdgeInsets.symmetric(vertical: context.echoSpacing.xs);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000),
        child: CustomScrollView(
          key: const ValueKey<String>('search_results_list'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                context.echoPageHorizontalPadding,
                context.echoSpacing.xs,
                context.echoPageHorizontalPadding,
                context.echoSpacing.xxl + context.echoShellBottomObstruction,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: Semantics(
                      key: const ValueKey<String>('search_results_summary'),
                      container: true,
                      liveRegion: true,
                      excludeSemantics: true,
                      label: '“${widget.query}”搜索完成，$summary',
                      child: Text(
                        summary,
                        style: context.echoTypography.metadata.copyWith(
                          color: context.echoColors.muted,
                        ),
                      ),
                    ),
                  ),
                  ..._section(
                    _songs,
                    '歌曲',
                    (song, index) => SongListItem(
                      song: song,
                      index: index,
                      variant: SongListItemVariant.standard,
                      contentPadding: rowPadding,
                      onTap: () => ref
                          .read(playerProvider.notifier)
                          .playQueue(_songs.items, startIndex: index),
                      onLongPress: () =>
                          showSongOptionsSheet(context: context, song: song),
                      onMorePressed: () =>
                          showSongOptionsSheet(context: context, song: song),
                    ),
                  ),
                  ..._section(_albums, '专辑', (album, _) {
                    final heroTag = 'search-album-${album.id}';
                    return EchoAlbumRow(
                      album: album,
                      heroTag: heroTag,
                      contentPadding: rowPadding,
                      onPressed: () => Navigator.of(context).push<void>(
                        EchoPageRoute<void>(
                          context: context,
                          builder: (context) => AlbumDetailPage(
                            albumId: album.id,
                            initialAlbum: album,
                            heroTag: heroTag,
                          ),
                        ),
                      ),
                    );
                  }),
                  ..._section(_artists, '歌手', (artist, _) {
                    final heroTag = 'search-artist-${artist.id}';
                    return EchoArtistRow(
                      artist: artist,
                      heroTag: heroTag,
                      contentPadding: rowPadding,
                      onPressed: () => Navigator.of(context).push<void>(
                        EchoPageRoute<void>(
                          context: context,
                          builder: (context) => ArtistDetailPage(
                            artistId: artist.id,
                            initialArtist: artist,
                            heroTag: heroTag,
                          ),
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _section<T>(
    _CategoryResults<T> section,
    String label,
    Widget Function(T, int) row,
  ) {
    if (section.items.isEmpty) return [];
    return [
      SliverToBoxAdapter(
        child: EchoSectionHeader(
          key: ValueKey<String>('search_section_${section.category.name}s'),
          title: label,
          padding: EdgeInsets.only(
            top: context.echoSpacing.md,
            bottom: context.echoSpacing.xs,
          ),
          trailing: Text(
            '${section.items.length} 项',
            style: context.echoTypography.metadata.copyWith(
              color: context.echoColors.muted,
            ),
          ),
        ),
      ),
      SliverList.builder(
        itemCount: section.items.length,
        itemBuilder: (context, index) => row(section.items[index], index),
      ),
      if (section.hasMore)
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
