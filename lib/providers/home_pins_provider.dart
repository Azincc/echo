import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/logger.dart';
import '../data/models/album.dart';
import '../data/models/artist.dart';
import '../data/models/playlist.dart';
import 'auth_provider.dart';

enum HomePinType {
  album('专辑'),
  playlist('歌单'),
  artist('歌手'),
  favorites('收藏夹');

  const HomePinType(this.label);
  final String label;
}

/// A shortcut, never a copy of a playlist or its contents.
class HomePin {
  const HomePin._(this.type, this.id, this.name, this.coverArt);

  HomePin.album(Album album)
    : this._(HomePinType.album, album.id, album.name, album.coverArt);
  HomePin.artist(Artist artist)
    : this._(HomePinType.artist, artist.id, artist.name, artist.coverArt);
  HomePin.playlist(Playlist playlist)
    : this._(
        HomePinType.playlist,
        playlist.id,
        playlist.name,
        playlist.coverArt,
      );
  HomePin.favorites(String tab)
    : this._(HomePinType.favorites, tab, switch (tab) {
        'albums' => '收藏的专辑',
        'artists' => '收藏的歌手',
        _ => '收藏的歌曲',
      }, null);

  final HomePinType type;
  final String id;
  final String name;
  final String? coverArt;

  bool matches(HomePin other) => type == other.type && id == other.id;

  factory HomePin.fromJson(Map<String, dynamic> json) => HomePin._(
    HomePinType.values.byName(json['type'] as String),
    json['id'] as String,
    json['name'] as String,
    json['coverArt'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'id': id,
    'name': name,
    'coverArt': coverArt,
  };
}

final homeLibraryIdProvider = Provider<String>(
  (ref) =>
      ref.watch(authStateProvider.select((s) => s.currentLibrary?.id ?? '')),
);

final currentHomePinsProvider =
    StateNotifierProvider<HomePinsNotifier, List<HomePin>>(
      (ref) => HomePinsNotifier(ref.watch(homeLibraryIdProvider)),
    );

class HomePinsNotifier extends StateNotifier<List<HomePin>> {
  HomePinsNotifier(this.libraryId) : super(const []) {
    loaded = _load();
  }

  static const limit = 6;
  final String libraryId;
  String get _key => 'home_pins_v1_$libraryId';
  late final Future<void> loaded;
  Future<void> _writes = Future.value();

  Future<void> _load() async {
    if (libraryId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final pins = <HomePin>[];
      for (final line in prefs.getStringList(_key) ?? const <String>[]) {
        try {
          final pin = HomePin.fromJson(
            jsonDecode(line) as Map<String, dynamic>,
          );
          if (!pins.any(pin.matches)) pins.add(pin);
        } catch (e) {
          Logger.warn('Skipping invalid home shortcut', e);
        }
      }
      if (mounted) state = List.unmodifiable(pins.take(limit));
    } catch (e) {
      Logger.warn('Could not load home shortcuts', e);
    }
  }

  Future<bool> setPinned(HomePin pin, bool pinned) async {
    await loaded;
    if (!mounted || libraryId.isEmpty) return false;
    final remaining = state.where((entry) => !pin.matches(entry)).toList();
    if (pinned && remaining.length >= limit) return false;
    return _save([if (pinned) pin, ...remaining]);
  }

  /// A deletion has no replacement name. Do not pin an edited playlist.
  Future<void> updatePlaylist(String id, {String? name}) async {
    await loaded;
    bool matches(HomePin p) => p.type == HomePinType.playlist && p.id == id;
    if (!mounted || !state.any(matches)) return;
    await _save([
      for (final pin in state)
        if (!matches(pin))
          pin
        else if (name != null)
          HomePin._(pin.type, id, name, pin.coverArt),
    ]);
  }

  Future<bool> _save(List<HomePin> pins) async {
    final previous = state;
    final snapshot = List<HomePin>.unmodifiable(pins);
    state = snapshot;
    var saved = false;
    _writes = _writes.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        saved = await prefs.setStringList(
          _key,
          snapshot.map(jsonEncode).toList(),
        );
      } catch (e) {
        Logger.warn('Could not save home shortcuts', e);
      }
      if (!saved && mounted && identical(state, snapshot)) state = previous;
    });
    await _writes;
    return saved;
  }
}
