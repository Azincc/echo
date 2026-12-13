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

enum HomeStyle {
  spotlight('大卡片'),
  rail('封面横滑'),
  shelf('双排'),
  grid('网格'),
  list('列表'),
  numbered('序号');

  const HomeStyle(this.label);
  final String label;
}

typedef HomeDisplay = ({HomeStyle style, int count});

// Recently played has two independent feeds. Switching between them must not
// overwrite the album layout with a song layout (or vice versa).
enum HomeFeed {
  recentAlbums(HomeStyle.spotlight, 10, [4, 6, 10], '张'),
  recentSongs(HomeStyle.list, 4, [4, 6, 10, 20], '首'),
  randomSongs(HomeStyle.list, 6, [4, 6, 10, 20], '首'),
  newestAlbums(HomeStyle.rail, 20, [4, 6, 10, 20], '张'),
  frequentAlbums(HomeStyle.shelf, 10, [4, 6, 10], '张'),
  playlists(HomeStyle.list, 0, [4, 6, 10, 0], '个');

  const HomeFeed(this.defaultStyle, this.defaultCount, this.counts, this.unit);
  final HomeStyle defaultStyle;
  final int defaultCount;
  final List<int> counts;
  final String unit;

  List<HomeStyle> get styles => switch (this) {
    recentSongs || randomSongs => const [HomeStyle.list, HomeStyle.numbered],
    playlists => const [HomeStyle.list, HomeStyle.grid],
    _ => const [
      HomeStyle.spotlight,
      HomeStyle.rail,
      HomeStyle.shelf,
      HomeStyle.grid,
    ],
  };

  String countLabel(int count) => count == 0 ? '全部' : '$count $unit';

  HomeDisplay display({HomeStyle? style, int? count}) => (
    style: styles.contains(style) ? style! : defaultStyle,
    count: counts.contains(count) ? count! : defaultCount,
  );
}

class HomeLayout {
  const HomeLayout._({
    this.order = HomeSection.values,
    this.hidden = const {},
    this.libraryMerged = false,
    this.recentSongs = false,
    this.displays = const {},
  });

  static const defaults = HomeLayout._();

  final List<HomeSection> order;
  final Set<HomeSection> hidden;
  final bool libraryMerged;
  final bool recentSongs;
  final Map<HomeFeed, HomeDisplay> displays;

  HomeLayout _copy({
    List<HomeSection>? order,
    Set<HomeSection>? hidden,
    bool? libraryMerged,
    bool? recentSongs,
    Map<HomeFeed, HomeDisplay>? displays,
  }) => HomeLayout._(
    order: order ?? this.order,
    hidden: hidden ?? this.hidden,
    libraryMerged: libraryMerged ?? this.libraryMerged,
    recentSongs: recentSongs ?? this.recentSongs,
    displays: displays ?? this.displays,
  );

  HomeFeed? feedFor(HomeSection section) => switch (section) {
    HomeSection.recentAlbums =>
      recentSongs ? HomeFeed.recentSongs : HomeFeed.recentAlbums,
    HomeSection.randomSongs => HomeFeed.randomSongs,
    HomeSection.newestAlbums => HomeFeed.newestAlbums,
    HomeSection.frequentAlbums => HomeFeed.frequentAlbums,
    HomeSection.playlists => HomeFeed.playlists,
    _ => null,
  };

  HomeDisplay displayFor(HomeFeed feed) => displays[feed] ?? feed.display();

  HomeLayout withDisplay(HomeFeed feed, {HomeStyle? style, int? count}) {
    final current = displayFor(feed);
    final next = feed.display(
      style: style ?? current.style,
      count: count ?? current.count,
    );
    if (next == current) return this;
    return _copy(displays: Map.unmodifiable({...displays, feed: next}));
  }

  HomeLayout withRecentSongs(bool songs) =>
      songs == recentSongs ? this : _copy(recentSongs: songs);

  List<HomeSection> get editableSections =>
      order.where((s) => libraryMerged || !s.isLibrary).toList();

  List<HomeSection> get visibleSections =>
      editableSections.where((s) => !hidden.contains(s)).toList();

  HomeLayout withLibraryMerged(bool merged) =>
      merged == libraryMerged ? this : _copy(libraryMerged: merged);

  HomeLayout withVisibility(HomeSection section, bool visible) {
    final wasVisible = !hidden.contains(section);
    if (wasVisible == visible) return this;
    final next = {...hidden};
    if (visible) {
      next.remove(section);
    } else {
      next.add(section);
    }
    return _copy(hidden: Set.unmodifiable(next));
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
    return _copy(order: List.unmodifiable(next));
  }

  Map<String, Object> toJson() => {
    'order': order.map((s) => s.name).toList(),
    'hidden': hidden.map((s) => s.name).toList(),
    'libraryMerged': libraryMerged,
    'recentSongs': recentSongs,
    'displays': {
      for (final entry in displays.entries)
        entry.key.name: {
          'style': entry.value.style.name,
          'count': entry.value.count,
        },
    },
  };

  factory HomeLayout.fromJson(Map<String, dynamic> json) {
    final byName = HomeSection.values.asNameMap();
    Set<HomeSection> readSections(Object? value) => {
      if (value is List)
        for (final id in value)
          if (byName[id] case final section?) section,
    };
    final displays = <HomeFeed, HomeDisplay>{};
    final saved = json['displays'];
    if (saved is Map) {
      for (final feed in HomeFeed.values) {
        final entry = saved[feed.name];
        if (entry is! Map) continue;
        final count = entry['count'];
        displays[feed] = feed.display(
          style: HomeStyle.values.asNameMap()[entry['style']],
          count: count is int ? count : null,
        );
      }
    }
    return HomeLayout._(
      order: List.unmodifiable({
        ...readSections(json['order']),
        ...HomeSection.values,
      }),
      hidden: Set.unmodifiable(readSections(json['hidden'])),
      libraryMerged: json['libraryMerged'] == true,
      recentSongs: json['recentSongs'] == true,
      displays: Map.unmodifiable(displays),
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

  Future<void> apply(HomeLayout draft) => _update((_) => draft);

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
