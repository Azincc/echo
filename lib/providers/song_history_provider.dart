import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/logger.dart';
import '../data/models/song.dart';

final songHistoryProvider =
    AsyncNotifierProvider.family<SongHistoryNotifier, List<Song>, String>(
      SongHistoryNotifier.new,
    );

class SongHistoryNotifier extends FamilyAsyncNotifier<List<Song>, String> {
  static const _limit = 100;
  Future<void> _pendingWrite = Future.value();
  String get _key => 'song_history_v1_$arg';

  @override
  Future<List<Song>> build(String libraryId) async {
    final preferences = await SharedPreferences.getInstance();
    final entries = preferences.getStringList(_key) ?? const <String>[];
    final songs = <Song>[];
    for (final entry in entries) {
      try {
        songs.add(Song.fromJson(jsonDecode(entry) as Map<String, dynamic>));
      } catch (error) {
        Logger.warnWithTag('HISTORY', 'Skipping unreadable song', error);
      }
    }
    return songs;
  }

  Future<void> record(Song song) {
    if (arg.isEmpty || song.id.isEmpty || song.isPreview) return Future.value();
    // Rapid skips can arrive while the initial read or the preceding save runs.
    _pendingWrite = _pendingWrite
        .then((_) async {
          final previous = await future;
          final songs = [
            song,
            ...previous.where((entry) => entry.id != song.id).take(_limit - 1),
          ];
          final preferences = await SharedPreferences.getInstance();
          final entries = songs
              .map((entry) => jsonEncode(entry.toJson()))
              .toList();
          if (!await preferences.setStringList(_key, entries)) {
            throw StateError('Could not save song history');
          }
          state = AsyncData(songs);
        })
        .catchError((Object error) {
          Logger.warnWithTag('HISTORY', 'Failed to record played song', error);
        });
    return _pendingWrite;
  }
}
