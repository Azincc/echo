import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/utils/logger.dart';

DateTime _monday(DateTime day) =>
    DateTime(day.year, day.month, day.day - (day.weekday - DateTime.monday));

final weeklyListeningTimeProvider = FutureProvider.autoDispose
    .family<Duration, String>((ref, libraryId) {
      final now = DateTime.now();
      final week = _monday(now);
      final nextWeek = DateTime(week.year, week.month, week.day + 7);
      final rollover = Timer(nextWeek.difference(now), ref.invalidateSelf);
      ref.onDispose(rollover.cancel);
      return ref.watch(listeningTimeRecorderProvider).read(libraryId, now);
    });

final Provider<ListeningTimeRecorder> listeningTimeRecorderProvider = Provider((
  ref,
) {
  var disposed = false;
  final recorder = ListeningTimeRecorder((libraryId) {
    if (!disposed) ref.invalidate(weeklyListeningTimeProvider(libraryId));
  });
  ref.onDispose(() {
    disposed = true;
    recorder.setPlayingLibrary(null);
  });
  return recorder;
});

/// Measures time with an active, ready audio source. Seeking across a song
/// changes the playhead but contributes no extra listening time.
class ListeningTimeRecorder {
  ListeningTimeRecorder(this._onSaved);

  final void Function(String libraryId) _onSaved;
  final Stopwatch _elapsed = Stopwatch();
  String? _libraryId;
  Timer? _checkpoint;
  static Future<void> _writes = Future.value();

  void setPlayingLibrary(String? libraryId) {
    if (libraryId == _libraryId) return;
    _elapsed.stop();
    _flush();
    _checkpoint?.cancel();
    _libraryId = libraryId;
    if (libraryId != null) {
      _elapsed.start();
      _checkpoint = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _flush(),
      );
    }
  }

  void _flush() {
    final id = _libraryId;
    final elapsed = _elapsed.elapsed;
    _elapsed.reset();
    if (id == null || elapsed.inMilliseconds == 0) return;
    final until = DateTime.now();
    final week = _monday(until);
    final milliseconds = min(
      elapsed.inMilliseconds,
      until.difference(week).inMilliseconds,
    );
    _writes = _writes
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          final key = 'weekly_listening_ms_$id';
          final total = _stored(prefs, key, week) + milliseconds;
          final saved = await prefs.setStringList(key, [
            week.toIso8601String(),
            total.toString(),
          ]);
          if (!saved) throw StateError('Could not save weekly listening time');
          _onSaved(id);
        })
        .catchError((Object error) {
          Logger.warnWithTag(
            'STATS',
            'Failed to save weekly listening time',
            error,
          );
        });
  }

  int _stored(SharedPreferences prefs, String key, DateTime week) {
    final entry = prefs.getStringList(key);
    if (entry == null ||
        entry.length != 2 ||
        entry.first != week.toIso8601String()) {
      return 0;
    }
    return int.tryParse(entry.last) ?? 0;
  }

  Future<Duration> read(String libraryId, DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    await _writes;
    final week = _monday(now);
    final running = libraryId == _libraryId
        ? min(_elapsed.elapsedMilliseconds, now.difference(week).inMilliseconds)
        : 0;
    return Duration(
      milliseconds:
          _stored(prefs, 'weekly_listening_ms_$libraryId', week) + running,
    );
  }
}
