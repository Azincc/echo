import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/song.dart';
import 'gd_music_provider.dart';
import 'offline_download_provider.dart';

// ── Enums ──

/// Search type: keyword, artist, album, or playlist ID
enum ExploreSearchType { song, artist, album, playlist }

// ── Remote search state ──

@immutable
class ExploreRemoteState {
  final List<Song> songs;
  final int page;
  final bool isLoading;
  final bool hasMore;
  final String? error;
  final int retryCount;
  final String query;
  final String source;
  final ExploreSearchType searchType;

  const ExploreRemoteState({
    this.songs = const [],
    this.page = 0,
    this.isLoading = false,
    this.hasMore = true,
    this.error,
    this.retryCount = 0,
    this.query = '',
    this.source = 'netease',
    this.searchType = ExploreSearchType.song,
  });

  ExploreRemoteState copyWith({
    List<Song>? songs,
    int? page,
    bool? isLoading,
    bool? hasMore,
    String? error,
    bool clearError = false,
    int? retryCount,
    String? query,
    String? source,
    ExploreSearchType? searchType,
  }) {
    return ExploreRemoteState(
      songs: songs ?? this.songs,
      page: page ?? this.page,
      isLoading: isLoading ?? this.isLoading,
      hasMore: hasMore ?? this.hasMore,
      error: clearError ? null : (error ?? this.error),
      retryCount: retryCount ?? this.retryCount,
      query: query ?? this.query,
      source: source ?? this.source,
      searchType: searchType ?? this.searchType,
    );
  }
}

// ── Constants ──

const exploreRemotePageSize = 30;
const _remoteSearchRetryTimeout = Duration(seconds: 15);
const _remoteSearchInitialRetryDelay = Duration(milliseconds: 500);

// ── StateNotifier ──

class ExploreRemoteSearchNotifier extends StateNotifier<ExploreRemoteState> {
  final Ref _ref;
  final Duration retryTimeout;
  final Duration initialRetryDelay;
  int _generation = 0;

  ExploreRemoteSearchNotifier(
    this._ref, {
    this.retryTimeout = _remoteSearchRetryTimeout,
    this.initialRetryDelay = _remoteSearchInitialRetryDelay,
  }) : super(const ExploreRemoteState());

  /// Start a new search, resetting all state.
  Future<void> search({
    required String keyword,
    required String source,
    required ExploreSearchType type,
  }) async {
    final q = keyword.trim();
    final generation = ++_generation;
    if (q.isEmpty) {
      state = const ExploreRemoteState();
      return;
    }

    state = ExploreRemoteState(
      query: q,
      source: source,
      searchType: type,
      isLoading: true,
      hasMore: true,
    );

    await _fetchPage(1, generation);
  }

  /// Load the next page (called by scroll listener).
  Future<void> loadNextPage() async {
    if (state.isLoading || !state.hasMore || state.query.isEmpty) return;
    state = state.copyWith(isLoading: true, clearError: true);
    await _fetchPage(state.page + 1, _generation);
  }

  /// Reset all state.
  void reset() {
    _generation++;
    state = const ExploreRemoteState();
  }

  /// Fetch a single page with auto-retry on error.
  Future<void> _fetchPage(int page, int generation) async {
    final request = state;
    if (request.source == 'netease') {
      final config = _ref.read(activeEmbedServiceConfigProvider);
      if (config.isEnabledAndConfigured) {
        try {
          // Embed owns the ordered retries. Give both providers time to respond.
          final embed = _ref.read(embedServiceClientProvider);
          final isPlaylist = request.searchType == ExploreSearchType.playlist;
          final playlist = isPlaylist
              ? await embed.findExternalPlaylist(config, request.query)
              : null;
          final result = isPlaylist
              ? (playlist == null
                    ? null
                    : (songs: playlist.songs, hasMore: false))
              : await embed.searchExternalTracks(
                  config: config,
                  source: request.source,
                  query: request.query,
                  page: page,
                  limit: exploreRemotePageSize,
                  album: request.searchType == ExploreSearchType.album,
                );
          if (!mounted || generation != _generation) return;
          if (result != null) {
            // Album pages contain the selected album's ordered tracklist, even
            // when its localized title differs from the search term.
            _acceptPage(
              page,
              request.searchType == ExploreSearchType.artist
                  ? (
                      songs: _catalogPage(request, result.songs).songs,
                      hasMore: result.hasMore,
                    )
                  : result,
            );
            return;
          }
        } catch (error) {
          if (!mounted || generation != _generation) return;
          final detail = error.toString().replaceFirst('Exception: ', '');
          state = state.copyWith(isLoading: false, error: '搜索失败：$detail');
          return;
        }
      }
    }

    final stopwatch = Stopwatch()..start();
    Object? lastError;
    var attempt = 0;

    while (stopwatch.elapsed < retryTimeout) {
      if (!mounted || generation != _generation) return;
      final remaining = retryTimeout - stopwatch.elapsed;
      try {
        final result = await _requestPage(page, generation).timeout(remaining);

        if (!mounted || generation != _generation) return;
        if (page == 1 &&
            result.songs.isEmpty &&
            (state.searchType == ExploreSearchType.song ||
                state.searchType == ExploreSearchType.playlist)) {
          throw const _EmptyGdStudioResponse();
        }

        _acceptPage(page, result);
        return;
      } catch (e) {
        lastError = e;
        if (!mounted || generation != _generation) return;
        attempt += 1;
        final retryRemaining = retryTimeout - stopwatch.elapsed;
        if (retryRemaining <= Duration.zero) break;

        final delay = _retryDelay(attempt, retryRemaining);
        if (delay > Duration.zero) {
          await Future.delayed(delay);
        }
      }
    }

    if (!mounted || generation != _generation) return;
    state = state.copyWith(
      isLoading: false,
      error: lastError is _EmptyGdStudioResponse
          ? '加载失败：远程接口持续返回空结果'
          : '加载失败：远程接口请求失败，请重试',
      retryCount: attempt,
    );
  }

  void _acceptPage(int page, ({List<Song> songs, bool hasMore}) result) {
    state = state.copyWith(
      songs: page == 1 ? result.songs : [...state.songs, ...result.songs],
      page: page,
      isLoading: false,
      hasMore: result.hasMore,
      clearError: true,
      retryCount: 0,
    );
  }

  Future<({List<Song> songs, bool hasMore})> _requestPage(
    int page,
    int generation,
  ) async {
    final request = state;
    final client = _ref.read(gdMusicApiClientProvider);
    if (request.searchType == ExploreSearchType.playlist) {
      return (
        songs: await client.searchPlaylist(playlistId: request.query),
        hasMore: false,
      );
    }

    if (request.searchType == ExploreSearchType.album && page == 1) {
      // GD's "_album" lookup returns the tracks of its first matching album.
      final album = await client.searchSongs(
        keyword: request.query,
        source: '${request.source}_album',
        count: exploreRemotePageSize,
        page: page,
      );
      final tracks = _catalogPage(request, album).songs;
      if (tracks.isNotEmpty || !mounted || generation != _generation) {
        return (songs: tracks, hasMore: false);
      }
      // Some sources return no album, or resolve a different album. Search
      // the selected source's ordinary catalog and check its album metadata.
    }

    final candidates = await client.searchSongs(
      keyword: request.query,
      source: request.source,
      count: exploreRemotePageSize,
      page: page,
    );
    return _catalogPage(request, candidates);
  }

  ({List<Song> songs, bool hasMore}) _catalogPage(
    ExploreRemoteState request,
    List<Song> candidates,
  ) {
    final query = request.query.toLowerCase();
    final tracks = request.searchType == ExploreSearchType.song
        ? candidates
        : candidates.where((song) {
            if (song.previewSource != request.source) return false;
            final field = request.searchType == ExploreSearchType.album
                ? song.album
                : song.artist;
            return field?.toLowerCase().contains(query) ?? false;
          }).toList();
    return (songs: tracks, hasMore: candidates.length >= exploreRemotePageSize);
  }

  Duration _retryDelay(int attempt, Duration remaining) {
    final shift = attempt > 3 ? 3 : attempt - 1;
    final requested = Duration(
      milliseconds: initialRetryDelay.inMilliseconds * (1 << shift),
    );
    return requested < remaining ? requested : remaining;
  }
}

class _EmptyGdStudioResponse implements Exception {
  const _EmptyGdStudioResponse();
}

// ── Providers ──

final exploreSearchTypeProvider = StateProvider<ExploreSearchType>(
  (ref) => ExploreSearchType.song,
);

final exploreRemoteSourceProvider = StateProvider<String>((ref) => 'netease');

final exploreRemoteSearchProvider =
    StateNotifierProvider.autoDispose<
      ExploreRemoteSearchNotifier,
      ExploreRemoteState
    >((ref) => ExploreRemoteSearchNotifier(ref));
