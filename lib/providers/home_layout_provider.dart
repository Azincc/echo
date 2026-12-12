import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/logger.dart';

enum HomeSection {
  recentAlbums('最近播放'),
  randomSongs('随心听'),
  newestAlbums('最近入库'),
  frequentAlbums('常听专辑'),
  listeningAndDownloads('聆听与下载', isLibrary: true),
  favorites('收藏', isLibrary: true),
  playlists('我的歌单', isLibrary: true),
  libraryBrowse('浏览完整曲库', isLibrary: true);

  const HomeSection(this.label, {this.isLibrary = false});

  final String label;
  final bool isLibrary;
}

class HomeLayout {
  const HomeLayout._(
    this.order,
    this.hidden,
    this.libraryMerged, [
    this.recentSongs = false,
  ]);

  static const defaults = HomeLayout._(HomeSection.values, {}, false);

  final List<HomeSection> order;
  final Set<HomeSection> hidden;
  final bool libraryMerged;
  final bool recentSongs;

  HomeLayout withRecentSongs(bool songs) => songs == recentSongs
      ? this
      : HomeLayout._(order, hidden, libraryMerged, songs);

  List<HomeSection> get editableSections =>
      order.where((s) => libraryMerged || !s.isLibrary).toList();

  List<HomeSection> get visibleSections =>
      editableSections.where((s) => !hidden.contains(s)).toList();

  HomeLayout withLibraryMerged(bool merged) => merged == libraryMerged
      ? this
      : HomeLayout._(order, hidden, merged, recentSongs);

  HomeLayout withVisibility(HomeSection section, bool visible) {
    final wasVisible = !hidden.contains(section);
    if (wasVisible == visible) return this;
    final next = {...hidden};
    if (visible) {
      next.remove(section);
    } else {
      next.add(section);
    }
    return HomeLayout._(
      order,
      Set.unmodifiable(next),
      libraryMerged,
      recentSongs,
    );
  }

  /// [toIndex] is the final position among the rows shown in the editor.
  HomeLayout move(HomeSection section, int toIndex) {
    final rows = editableSections;
    final from = rows.indexOf(section);
    if (from < 0 || toIndex < 0 || toIndex >= rows.length || from == toIndex) {
      return this;
    }
    rows.removeAt(from);
    rows.insert(toIndex, section);
    var index = 0;
    // Keep the positions of library sections while the library tab is separate.
    final next = [
      for (final item in order)
        if (libraryMerged || !item.isLibrary) rows[index++] else item,
    ];
    return HomeLayout._(
      List.unmodifiable(next),
      hidden,
      libraryMerged,
      recentSongs,
    );
  }

  Map<String, Object> toJson() => {
    'order': order.map((s) => s.name).toList(),
    'hidden': hidden.map((s) => s.name).toList(),
    'libraryMerged': libraryMerged,
    'recentSongs': recentSongs,
  };

  factory HomeLayout.fromJson(Map<String, dynamic> json) {
    final byName = HomeSection.values.asNameMap();
    Set<HomeSection> readSections(Object? value) => {
      if (value is List)
        for (final id in value)
          if (byName[id] case final section?) section,
    };
    return HomeLayout._(
      List.unmodifiable({
        ...readSections(json['order']),
        ...HomeSection.values,
      }),
      Set.unmodifiable(readSections(json['hidden'])),
      json['libraryMerged'] == true,
      json['recentSongs'] == true,
    );
  }
}

final homeLayoutProvider =
    StateNotifierProvider<HomeLayoutNotifier, HomeLayout>(
      (ref) => HomeLayoutNotifier(),
    );

/// Wait before building navigation or starting queries for visible sections.
final homeLayoutReadyProvider = FutureProvider<void>(
  (ref) => ref.watch(homeLayoutProvider.notifier).loaded,
);

class HomeLayoutNotifier extends StateNotifier<HomeLayout> {
  HomeLayoutNotifier() : super(HomeLayout.defaults) {
    loaded = _load();
  }

  static const _key = 'home_layout_v1';
  late final Future<void> loaded;
  Future<void> _pendingSave = Future.value();
  bool _initialized = false;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null && mounted) {
        state = HomeLayout.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (error) {
      Logger.warnWithTag('HOME_LAYOUT', 'Could not read home layout', error);
    } finally {
      _initialized = true;
    }
  }

  Future<void> setRecentSongs(bool songs) =>
      _update((layout) => layout.withRecentSongs(songs));

  Future<void> setLibraryMerged(bool merged) =>
      _update((layout) => layout.withLibraryMerged(merged));

  Future<void> setVisible(HomeSection section, bool visible) =>
      _update((layout) => layout.withVisibility(section, visible));

  Future<void> move(HomeSection section, int toIndex) =>
      _update((layout) => layout.move(section, toIndex));

  Future<void> reset() => _update((_) => HomeLayout.defaults);

  Future<void> _update(HomeLayout Function(HomeLayout) change) async {
    if (!_initialized) await loaded;
    if (!mounted) return;
    final next = change(state);
    if (identical(next, state)) return;
    state = next;
    // Serialize writes so rapid edits cannot save an earlier order last.
    _pendingSave = _pendingSave
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          if (!await prefs.setString(_key, jsonEncode(next.toJson()))) {
            throw StateError('Home layout was not saved');
          }
        })
        .catchError((Object error) {
          Logger.warnWithTag(
            'HOME_LAYOUT',
            'Could not save home layout',
            error,
          );
        });
    await _pendingSave;
  }
}
