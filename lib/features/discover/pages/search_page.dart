import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/playlist.dart';
import '../../../data/repositories/music_repository.dart';
import '../../../providers/explore_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/library_recents_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/offline_download_provider.dart';
import '../../../providers/playlist_provider.dart';
import '../../../widgets/visible_remote_retry_scope.dart';
import '../../explore/widgets/explore_search_panel.dart';
import '../widgets/search_results_list.dart';

/// 搜索页面
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.explore = false});

  final bool explore;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  static const Duration _searchDebounce = Duration(milliseconds: 500);
  static final _exploreAvailable = activeEmbedServiceConfigProvider.select(
    (config) => config.isEnabledAndConfigured,
  );

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'library_search');
  Timer? _searchTimer;
  String _draftQuery = '';
  String _query = '';
  late bool _explore = widget.explore;

  @override
  void didUpdateWidget(SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.explore != widget.explore) _explore = widget.explore;
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _scheduleSearch(String value) {
    _searchTimer?.cancel();
    _searchTimer = null;

    final query = value.trim();
    if (_draftQuery != query) {
      setState(() => _draftQuery = query);
    }
    if (query.isEmpty) {
      _commitSearch('');
      return;
    }
    if (query == _query) return;

    _searchTimer = Timer(_searchDebounce, () {
      _searchTimer = null;
      if (!mounted) return;
      _commitSearch(query);
    });
  }

  void _submitSearch(String value) {
    _searchTimer?.cancel();
    _searchTimer = null;
    _searchFocusNode.unfocus();
    _commitSearch(value);
    if (!_explore || !ref.read(_exploreAvailable)) _recordSearch();
  }

  void _recordSearch() {
    final libraryId = ref.read(activeLibraryProvider)?.id;
    if (libraryId == null || _query.isEmpty) return;
    unawaited(
      ref
          .read(
            libraryRecentsProvider((libraryId, LibraryRecents.search)).notifier,
          )
          .record(_query),
    );
  }

  void _repeatSearch(String query) {
    _searchController.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _submitSearch(query);
  }

  void _submitExploreSearch(String name, ExploreSearchType type) {
    final query = name.trim();
    if (query.isEmpty) return;
    ref.read(exploreSearchTypeProvider.notifier).state = type;
    _repeatSearch(query);
  }

  void _commitSearch(String value) {
    final query = value.trim();
    if (_query == query && _draftQuery == query) return;
    setState(() {
      _draftQuery = query;
      _query = query;
    });
  }

  void _clearSearch() {
    _searchTimer?.cancel();
    _searchTimer = null;
    _searchController.clear();
    _commitSearch('');
    _searchFocusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final library = activeLibraryProvider.select((value) => value?.id);
    final libraryId = ref.watch(library);
    ref.listen(library, (previous, current) {
      if (previous != null && previous != current) _clearSearch();
    });
    final embedConfig = ref.watch(activeEmbedServiceConfigProvider);
    final canExplore = embedConfig.isEnabledAndConfigured;
    ref.listen(_exploreAvailable, (_, available) {
      if (!available && _explore) setState(() => _explore = false);
    });
    final showExplore = canExplore && _explore;
    final exploreType = canExplore
        ? ref.watch(exploreSearchTypeProvider)
        : ExploreSearchType.song;
    final committedQueryIsVisible = _query.isNotEmpty && _draftQuery == _query;
    // Keep the library-wide playlist list alive between adjacent drafts. Only
    // the three remote media categories need to be fetched per query.
    final playlists = libraryId != null && _query.isNotEmpty && !showExplore
        ? ref.watch(playlistsProvider)
        : null;
    final searchResultAsync = !committedQueryIsVisible
        ? null
        : ref.watch(searchProvider(_query));
    final searchLoadFailed = !committedQueryIsVisible
        ? false
        : ref.watch(searchLoadFailedProvider(_query));

    return VisibleRemoteRetryScope(
      debugLabel: 'search_page',
      isLoading: searchResultAsync?.isLoading ?? false,
      requestKey: (committedQueryIsVisible, _query),
      shouldRetry: (ref) =>
          committedQueryIsVisible &&
          (searchLoadFailed || ref.read(searchProvider(_query)).hasError),
      onRetry: (ref) {
        if (committedQueryIsVisible) ref.invalidate(searchProvider(_query));
      },
      child: Scaffold(
        backgroundColor: context.echoColors.canvas,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoPageHeader(
                title: showExplore ? '外部探索' : '搜索',
                leading: EchoIconButton(
                  glass: true,
                  icon: AppIcons.back,
                  label: '返回',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                trailing: canExplore
                    ? EchoHeaderActions(
                        actions: [
                          EchoButton.ghost(
                            pill: true,
                            label: showExplore ? '返回本库' : '外部探索',
                            leadingIcon: showExplore
                                ? AppIcons.library
                                : AppIcons.discover,
                            onPressed: () {
                              _searchFocusNode.unfocus();
                              setState(() => _explore = !showExplore);
                            },
                          ),
                        ],
                      )
                    : null,
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  context.echoPageHorizontalPadding,
                  0,
                  context.echoPageHorizontalPadding,
                  context.echoSpacing.sm,
                ),
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _searchController,
                  builder: (context, value, child) {
                    final draftQuery = value.text.trim();
                    late final String helperText;
                    if (showExplore) {
                      helperText = draftQuery.isEmpty
                          ? '输入后会自动搜索，也可以按搜索键立即开始。'
                          : '长按歌手或专辑名，可以复制或继续搜索。';
                    } else if (draftQuery.isEmpty) {
                      helperText = '输入后会自动搜索，也可以按搜索键立即开始。';
                    } else if (draftQuery != _query) {
                      helperText = '停止输入后将自动搜索。';
                    } else if (searchResultAsync != null &&
                        searchResultAsync.isLoading &&
                        (!searchResultAsync.isRefreshing ||
                            searchResultAsync.valueOrNull?.isEmpty != false)) {
                      helperText = '正在搜索“$_query”。';
                    } else if (searchLoadFailed ||
                        (searchResultAsync?.hasError ?? false)) {
                      helperText = '搜索未完成，请重试。';
                    } else {
                      helperText = '正在显示“$_query”的结果。';
                    }
                    return EchoTextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      label: showExplore ? '外部搜索' : '搜索音乐库',
                      hintText: showExplore
                          ? switch (exploreType) {
                              ExploreSearchType.song => '输入歌名，可加上歌手名',
                              ExploreSearchType.artist => '输入歌手名',
                              ExploreSearchType.album => '输入专辑名',
                              ExploreSearchType.playlist => '输入网易云歌单名称、链接或 ID',
                            }
                          : '歌曲、专辑、歌手或歌单',
                      helperText: helperText,
                      leadingIcon: AppIcons.search,
                      autofocus: !showExplore,
                      textInputAction: TextInputAction.search,
                      onChanged: _scheduleSearch,
                      onSubmitted: _submitSearch,
                      trailing: ExcludeFocus(
                        excluding: value.text.isEmpty,
                        child: ExcludeSemantics(
                          excluding: value.text.isEmpty,
                          child: IgnorePointer(
                            ignoring: value.text.isEmpty,
                            child: AnimatedOpacity(
                              opacity: value.text.isEmpty ? 0 : 1,
                              duration: context.echoMotion.resolve(
                                context,
                                context.echoMotion.feedback,
                              ),
                              curve: context.echoMotion.easeOut,
                              child: EchoIconButton(
                                icon: AppIcons.close,
                                label: '清空搜索',
                                onPressed: _clearSearch,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Expanded(
                child: EchoPanelSwitcher(
                  showSecond: showExplore,
                  keepFirstAlive: true,
                  first: _draftQuery.isEmpty
                      ? _SearchHistory(
                          libraryId: libraryId ?? '',
                          onSearch: _repeatSearch,
                        )
                      : !committedQueryIsVisible
                      ? _withBottomObstruction(
                          _SearchDraftState(query: _draftQuery),
                        )
                      : _buildSearchResults(
                          searchResultAsync!,
                          playlists: playlists,
                          searchLoadFailed: searchLoadFailed,
                        ),
                  second: canExplore
                      ? ExploreSearchPanel(
                          key: ValueKey(embedConfig),
                          query: committedQueryIsVisible ? _query : '',
                          source: ref.watch(exploreRemoteSourceProvider),
                          searchType: exploreType,
                          onSearchRequested: _submitExploreSearch,
                          libraryMatch: exploreType == ExploreSearchType.song
                              ? _libraryMatch(searchResultAsync?.asData?.value)
                              : null,
                          drafting:
                              _draftQuery.isNotEmpty &&
                              !committedQueryIsVisible,
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget? _libraryMatch(SearchResult? result) {
    if (result == null || result.isEmpty) return null;
    final song = result.songs.firstOrNull;
    if (song != null) {
      final artist = song.artist?.trim() ?? '';
      return EchoActionRow(
        icon: AppIcons.play,
        title: song.title,
        subtitle: artist.isEmpty ? '本库歌曲' : '本库歌曲 · $artist',
        semanticLabel: '播放本库歌曲，${song.title}，$artist',
        onPressed: () {
          _recordSearch();
          playSearchResult(context, ref, _query, result.songs, 0);
        },
      );
    }
    final album = result.albums.firstOrNull;
    return EchoActionRow(
      icon: AppIcons.library,
      title: album?.name ?? result.artists.first.name,
      subtitle: album == null ? '查看本库歌手结果' : '查看本库专辑结果',
      onPressed: () {
        _searchFocusNode.unfocus();
        setState(() => _explore = false);
      },
    );
  }

  Widget _buildSearchResults(
    AsyncValue<SearchResult> resultAsync, {
    required bool searchLoadFailed,
    required AsyncValue<List<Playlist>>? playlists,
  }) {
    final term = _query.toLowerCase();
    final matches =
        playlists?.valueOrNull
            ?.where((playlist) => playlist.name.toLowerCase().contains(term))
            .toList() ??
        const <Playlist>[];
    final playlistFailed =
        playlists != null &&
        (playlists.hasError || ref.watch(playlistsLoadFailedProvider));
    return resultAsync.whenEchoContent(
      skipLoadingOnRefresh: resultAsync.valueOrNull?.isEmpty == false,
      data: (result) {
        if (result.isEmpty && matches.isEmpty) {
          if (playlists?.isLoading == true) {
            return _SearchResultsLoading(query: _query);
          }
          if (searchLoadFailed || playlistFailed) {
            return Stack(
              children: <Widget>[
                _SearchStatusAnnouncement(
                  statusKey: const ValueKey<String>('search_results_error'),
                  label: '“$_query”搜索失败',
                ),
                _withBottomObstruction(
                  EchoErrorState(
                    title: '搜索失败',
                    description: '无法读取音乐库，请检查网络或当前线路后重试。',
                    actionLabel: '重试',
                    onAction: () {
                      ref.invalidate(searchProvider(_query));
                      if (playlistFailed) ref.invalidate(playlistsProvider);
                    },
                  ),
                ),
              ],
            );
          }
          return Stack(
            children: <Widget>[
              _SearchStatusAnnouncement(
                statusKey: const ValueKey<String>('search_results_empty'),
                label: '“$_query”搜索完成，没有找到相关结果',
              ),
              _withBottomObstruction(
                EchoEmptyState(
                  title: '没有找到相关结果',
                  description: '“$_query”没有匹配的歌曲、专辑、歌手或歌单。可以尝试更短的关键词。',
                  icon: AppIcons.fileSearch,
                ),
              ),
            ],
          );
        }

        return SearchResultsList(
          key: ValueKey((_query, result)),
          query: _query,
          firstPage: result,
          playlists: matches,
          playlistFailed: playlistFailed,
          searchFailed: searchLoadFailed,
          onSelected: _recordSearch,
        );
      },
      loading: () => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: _SearchResultsLoading(query: _query),
        ),
      ),
      error: (error, stackTrace) => Stack(
        children: <Widget>[
          _SearchStatusAnnouncement(
            statusKey: const ValueKey<String>('search_results_error'),
            label: '“$_query”搜索失败',
          ),
          _withBottomObstruction(
            EchoErrorState(
              title: '搜索失败',
              description: '无法读取音乐库，请检查网络或当前线路后重试。',
              actionLabel: '重试',
              onAction: () => ref.invalidate(searchProvider(_query)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _withBottomObstruction(Widget child) {
    return Padding(
      padding: EdgeInsets.only(bottom: context.echoShellBottomObstruction),
      child: child,
    );
  }
}

class _SearchHistory extends ConsumerWidget {
  const _SearchHistory({required this.libraryId, required this.onSearch});
  final String libraryId;
  final ValueChanged<String> onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = libraryRecentsProvider((libraryId, LibraryRecents.search));
    final queries = ref.watch(provider).valueOrNull ?? const <String>[];
    if (queries.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: context.echoShellBottomObstruction),
        child: const EchoEmptyState(
          title: '搜索你的音乐库',
          description: '输入歌曲、专辑、歌手或歌单名称，结果会自动出现。',
          icon: AppIcons.search,
        ),
      );
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        context.echoPageHorizontalPadding,
        0,
        context.echoPageHorizontalPadding,
        context.echoShellBottomObstruction + context.echoSpacing.lg,
      ),
      children: [
        EchoSectionHeader(
          title: '最近搜索',
          actionLabel: '清空',
          onAction: () => ref.read(provider.notifier).clear(),
        ),
        for (final query in queries)
          Row(
            children: [
              Expanded(
                child: EchoPressable(
                  semanticLabel: '搜索 $query',
                  minimumSize: Size(
                    double.infinity,
                    context.echoInteraction.minimumTouchTarget,
                  ),
                  onPressed: () => onSearch(query),
                  child: Row(
                    children: [
                      Icon(
                        AppIcons.history,
                        color: context.echoColors.muted,
                        size: 20,
                      ),
                      SizedBox(width: context.echoSpacing.sm),
                      Expanded(
                        child: Text(
                          query,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.echoTypography.body,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              EchoIconButton(
                icon: AppIcons.close,
                label: '删除搜索记录 $query',
                onPressed: () => ref.read(provider.notifier).remove(query),
              ),
            ],
          ),
      ],
    );
  }
}

class _SearchDraftState extends StatelessWidget {
  const _SearchDraftState({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    return EchoEmptyState(
      title: '准备搜索',
      description: '停止输入后将搜索“$query”。',
      icon: AppIcons.search,
    );
  }
}

class _SearchStatusAnnouncement extends StatelessWidget {
  const _SearchStatusAnnouncement({
    required this.statusKey,
    required this.label,
  });

  final Key statusKey;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: statusKey,
      container: true,
      liveRegion: true,
      label: label,
      child: const SizedBox.shrink(),
    );
  }
}

class _SearchResultsLoading extends StatelessWidget {
  const _SearchResultsLoading({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const ValueKey<String>('search_results_loading'),
      container: true,
      liveRegion: true,
      label: '正在搜索“$query”',
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          context.echoPageHorizontalPadding,
          context.echoSpacing.xs,
          context.echoPageHorizontalPadding,
          context.echoSpacing.xxl + context.echoShellBottomObstruction,
        ),
        children: <Widget>[
          const _SearchLoadingHeader(),
          SizedBox(height: context.echoSpacing.sm),
          for (var index = 0; index < 3; index++)
            const _SearchLoadingRow(artworkSize: 48, trailingAction: true),
          SizedBox(height: context.echoSpacing.xl),
          const _SearchLoadingHeader(),
          SizedBox(height: context.echoSpacing.sm),
          for (var index = 0; index < 2; index++)
            const _SearchLoadingRow(artworkSize: 72),
          SizedBox(height: context.echoSpacing.xl),
          const _SearchLoadingHeader(),
          SizedBox(height: context.echoSpacing.sm),
          for (var index = 0; index < 2; index++)
            const _SearchLoadingRow(artworkSize: 56, circular: true),
        ],
      ),
    );
  }
}

class _SearchLoadingHeader extends StatelessWidget {
  const _SearchLoadingHeader();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        const EchoSkeleton.line(width: 72, height: 22),
        const Spacer(),
        EchoSkeleton(
          width: 36,
          height: 14,
          borderRadius: context.echoRadii.pill,
        ),
      ],
    );
  }
}

class _SearchLoadingRow extends StatelessWidget {
  const _SearchLoadingRow({
    required this.artworkSize,
    this.circular = false,
    this.trailingAction = false,
  });

  final double artworkSize;
  final bool circular;
  final bool trailingAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.echoSpacing.xs),
      child: Row(
        children: <Widget>[
          if (circular)
            EchoSkeleton.circle(size: artworkSize)
          else
            EchoSkeleton(
              width: artworkSize,
              height: artworkSize,
              borderRadius: context.echoRadii.detail,
            ),
          SizedBox(width: context.echoSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const EchoSkeleton.line(height: 16),
                SizedBox(height: context.echoSpacing.xs),
                const FractionallySizedBox(
                  widthFactor: 0.64,
                  alignment: AlignmentDirectional.centerStart,
                  child: EchoSkeleton.line(height: 12),
                ),
              ],
            ),
          ),
          if (trailingAction) ...<Widget>[
            SizedBox(width: context.echoSpacing.sm),
            const EchoSkeleton.circle(size: 48),
          ],
        ],
      ),
    );
  }
}
