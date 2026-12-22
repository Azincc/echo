import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/artist.dart';
import '../../../providers/music_provider.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../utils/library_initial_groups.dart';
import '../widgets/library_alphabet_index.dart';
import '../widgets/library_collection_components.dart';
import 'artist_detail_page.dart';

/// Alphabetical artist collection with stable A-Z navigation.
class ArtistListPage extends ConsumerStatefulWidget {
  const ArtistListPage({super.key});

  @override
  ConsumerState<ArtistListPage> createState() => _ArtistListPageState();
}

class _ArtistListPageState extends ConsumerState<ArtistListPage> {
  final _scrollController = ItemScrollController();
  double _leadingEdge = 0;
  final _positions = ItemPositionsListener.create();
  final _currentTag = ValueNotifier('');
  List<Artist>? _source;
  List<({Artist artist, String tag})> _rows = [];
  Map<String, int> _firstIndex = {};
  List<String> _letters = [];

  @override
  void initState() {
    super.initState();
    _positions.itemPositions.addListener(_updateCurrentTag);
  }

  @override
  void dispose() {
    _positions.itemPositions.removeListener(_updateCurrentTag);
    _currentTag.dispose();
    super.dispose();
  }

  void _indexArtists(List<Artist> artists) {
    if (identical(artists, _source)) return;
    final groups = groupLibraryItemsByInitial(artists, (artist) => artist.name);
    final rows = <({Artist artist, String tag})>[];
    final firstIndex = <String, int>{};
    for (final group in groups.entries) {
      firstIndex[group.key] = rows.length;
      for (final artist in group.value) {
        rows.add((artist: artist, tag: group.key));
      }
    }
    _source = artists;
    _rows = rows;
    _firstIndex = firstIndex;
    _letters = firstIndex.keys.toList(growable: false);
    _updateCurrentTag();
  }

  void _updateCurrentTag() {
    if (_rows.isEmpty) return;
    var first = _rows.length;
    for (final item in _positions.itemPositions.value) {
      if (item.itemTrailingEdge > _leadingEdge &&
          item.itemLeadingEdge < 1 &&
          item.index < first) {
        first = item.index;
      }
    }
    _currentTag.value = _rows[first == _rows.length ? 0 : first].tag;
  }

  void _jumpToLetter(String letter) {
    final index = _firstIndex[letter];
    if (index != null && _scrollController.isAttached) {
      _scrollController.jumpTo(
        index: index,
        alignment: index == 0 ? 0 : _leadingEdge,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final artistsAsync = ref.watch(allArtistsProvider);
    final loadFailed = ref.watch(allArtistsLoadFailedProvider);
    final artistCount = artistsAsync.valueOrNull?.length;

    return VisibleRemoteRetryScope(
      debugLabel: 'artist_list_page',
      isLoading: artistsAsync.isLoading,
      shouldRetry: (ref) => loadFailed || artistsAsync.hasError,
      onRetry: (ref) => ref.invalidate(allArtistsProvider),
      child: EchoScaffold(
        topBar: EchoTopBar.back(
          context: context,
          title: '所有歌手',
          subtitle: artistCount == null ? null : '$artistCount 位歌手',
        ),
        body: artistsAsync.whenEchoContent(
          skipLoadingOnRefresh: artistsAsync.asData?.value.isNotEmpty == true,
          data: (artists) {
            if (artists.isEmpty) {
              if (loadFailed) {
                return EchoErrorState(
                  title: '歌手列表加载失败',
                  description: '请检查网络或服务器状态后重试。',
                  actionLabel: '重试',
                  onAction: () => ref.invalidate(allArtistsProvider),
                );
              }
              return const EchoEmptyState(
                title: '暂无歌手',
                description: '同步音乐库后，歌手会按名称分组显示在这里。',
                icon: AppIcons.profile,
              );
            }

            _indexArtists(artists);
            return LayoutBuilder(
              builder: (context, constraints) => LibraryAlphabetIndex(
                tags: _letters,
                currentTag: _currentTag,
                onJump: _jumpToLetter,
                mode: libraryHasIndexGutter(constraints.maxWidth)
                    ? LibraryAlphabetIndexMode.external
                    : LibraryAlphabetIndexMode.floating,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: libraryCollectionMaxWidth,
                    ),
                    child: EchoScrollBody(
                      builder: (context, view) {
                        _leadingEdge = view.alignment;
                        return ScrollablePositionedList.builder(
                          key: const ValueKey('artist-list-scroll'),
                          itemScrollController: _scrollController,
                          itemPositionsListener: _positions,
                          itemCount: _rows.length,
                          padding: EdgeInsets.only(
                            top: view.top,
                            bottom:
                                context.echoSpacing.xxl +
                                context.echoShellBottomObstruction,
                          ),
                          itemBuilder: (context, index) {
                            final row = _rows[index];
                            final heroTag = 'library-artist-${row.artist.id}';
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (index == _firstIndex[row.tag])
                                  EchoLibrarySectionLabel(label: row.tag),
                                EchoArtistRow(
                                  artist: row.artist,
                                  heroTag: heroTag,
                                  onPressed: () =>
                                      Navigator.of(context).push<void>(
                                        EchoPageRoute<void>(
                                          context: context,
                                          builder: (_) => ArtistDetailPage(
                                            artistId: row.artist.id,
                                            initialArtist: row.artist,
                                            heroTag: heroTag,
                                          ),
                                        ),
                                      ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
          },
          loading: () => const EchoMediaListSkeleton(circle: true),
          error: (error, stackTrace) => EchoErrorState(
            title: '歌手列表加载失败',
            description: '请检查网络或服务器状态后重试。',
            actionLabel: '重试',
            onAction: () => ref.invalidate(allArtistsProvider),
          ),
        ),
      ),
    );
  }
}
