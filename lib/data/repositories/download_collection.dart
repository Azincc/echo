import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';

/// Only membership belongs here. DownloadTask remains the authority for which
/// files are available; a track can occur in several collections, or twice in one.
class DownloadCollection {
  const DownloadCollection({
    required this.id,
    required this.name,
    required this.isAlbum,
    required this.songIds,
  });

  final String id;
  final String name;
  final bool isAlbum;
  final List<String> songIds;

  String get label => '${isAlbum ? '专辑' : '歌单'} · $name';

  List<Song> playable(Map<String, Song> available) => [
    for (final id in songIds)
      if (available[id] case final song?) song,
  ];

  static String _prefix(String libraryId) =>
      'downloads.${jsonEncode(libraryId)}.';

  String _key(String libraryId) =>
      '${_prefix(libraryId)}${jsonEncode([isAlbum, id])}';

  static final _changes = StreamController<String>.broadcast();

  static Stream<List<DownloadCollection>> watch(String libraryId) async* {
    yield await read(libraryId);
    yield* _changes.stream.where((id) => id == libraryId).asyncMap(read);
  }

  Future<void> save(String libraryId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key(libraryId), [name, ...songIds]);
    _changes.add(libraryId);
  }

  Future<void> forget(String libraryId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(libraryId));
    _changes.add(libraryId);
  }

  static Future<List<DownloadCollection>> read(String libraryId) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = _prefix(libraryId);
    final result = <DownloadCollection>[];
    for (final key in prefs.getKeys().where((k) => k.startsWith(prefix))) {
      try {
        final values = prefs.getStringList(key);
        if (values == null || values.length < 2) continue;
        if (jsonDecode(key.substring(prefix.length)) case [
          bool isAlbum,
          String id,
        ]) {
          result.add(
            DownloadCollection(
              id: id,
              name: values.first,
              isAlbum: isAlbum,
              songIds: values.sublist(1),
            ),
          );
        }
      } on FormatException {
        // Ignore malformed membership without losing the playable tracks.
      }
    }
    return result..sort((a, b) => a.name.compareTo(b.name));
  }
}
