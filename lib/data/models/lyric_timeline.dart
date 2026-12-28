import 'dart:ui' show PlatformDispatcher;

import 'lyrics.dart';
import 'lyrics_line.dart';
import 'structured_lyrics.dart';

/// Pair translations once per song. Only the original track drives line changes.
class LyricTimeline {
  LyricTimeline._(this._original, this._text);

  final StructuredLyrics _original;
  final Map<int, LyricText> _text;

  static LyricTimeline? fromLyrics(Lyrics lyrics) {
    final tracks = lyrics.entries
        .where(
          (entry) =>
              entry.synced && entry.lines.any((line) => line.startMs != null),
        )
        .toList();
    if (tracks.isEmpty) return null;

    // NetEase and Embed supply the original first, then tlyric. OpenSubsonic
    // has no marker for the original, so preserve the server's track order.
    final original = tracks.first;
    final originalLanguage = _language(original.lang);
    final alternatives = tracks
        .skip(1)
        .where(
          (track) =>
              originalLanguage == null ||
              _language(track.lang) != originalLanguage,
        );
    final language = PlatformDispatcher.instance.locale.languageCode;
    final translation =
        alternatives
            .where((track) => _language(track.lang) == language)
            .firstOrNull ??
        alternatives.firstOrNull;

    final text = <int, LyricText>{};
    for (final line in original.lines) {
      final time = line.startMs;
      if (time == null) continue;
      final previous = text[time];
      if (previous != null && LyricsLine.hasVisibleText(previous.primary)) {
        // Some LRC files store two rows with exactly the same timestamp.
        if (previous.secondary == null) {
          final other = LyricText.parse(line.value, splitInline: false);
          text[time] = previous.withTranslation(other.primary);
        }
      } else {
        text[time] = translation == null
            ? line.parts
            : LyricText.parse(line.value, splitInline: false);
      }
    }
    final timeline = LyricTimeline._(original, text);
    if (translation != null) timeline._align(translation);
    return timeline;
  }

  static String? _language(String? tag) {
    final code = tag?.trim().toLowerCase().split(RegExp('[-_]')).first;
    return switch (code) {
      '' || 'und' || 'xxx' || 'mul' => null,
      'zho' || 'chi' => 'zh',
      'eng' => 'en',
      'jpn' => 'ja',
      'kor' => 'ko',
      _ => code,
    };
  }

  void _align(StructuredLyrics translation) {
    const toleranceMs = 350;
    final times = _text.keys.toList();
    final matches = <int, ({int distance, String value})>{};
    var index = 0;
    for (final line in translation.lines) {
      final start = line.startMs;
      if (start == null || !LyricsLine.hasVisibleText(line.value)) continue;
      final at = start + translation.offsetMs - _original.offsetMs;
      // Assign to the closest start, never to both sides of a fast transition.
      while (index + 1 < times.length &&
          (times[index + 1] - at).abs() < (times[index] - at).abs()) {
        index++;
      }
      final time = times[index];
      final distance = (time - at).abs();
      if (distance > toleranceMs) continue;
      final match = matches[time];
      if (match == null || distance < match.distance) {
        matches[time] = (distance: distance, value: line.value);
      }
    }
    matches.forEach((time, match) {
      final translated = LyricText.parse(match.value, splitInline: false);
      _text[time] = _text[time]!.withTranslation(translated.primary);
    });
  }

  LyricText? at(Duration position, {int calibrationMs = 0, int leadMs = 0}) {
    final index = _original.lineIndexAt(
      position,
      calibrationMs: calibrationMs,
      leadMs: leadMs,
    );
    if (index < 0) return null;
    final text = _text[_original.lines[index].startMs];
    return text != null && LyricsLine.hasVisibleText(text.primary)
        ? text
        : null;
  }
}
