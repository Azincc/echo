import 'package:echoes/core/utils/lrc_parser.dart';
import 'package:echoes/data/models/lyric_timeline.dart';
import 'package:echoes/data/models/lyrics.dart';
import 'package:echoes/data/models/lyrics_line.dart';
import 'package:echoes/data/models/structured_lyrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'skip a second version in the same language when choosing a translation',
    () {
      StructuredLyrics track(String lang, String text) => StructuredLyrics(
        synced: true,
        lang: lang,
        lines: [LyricsLine(startMs: 0, value: text)],
      );
      final lyrics = Lyrics(
        sourceId: 'subsonic',
        entries: [
          track('eng', 'Original'),
          track('en-US', 'Alternate'),
          track('zh-Hans', '译文'),
        ],
      );
      final pair = LyricTimeline.fromLyrics(lyrics)!.at(Duration.zero)!;
      expect(pair.primary, 'Original');
      expect(pair.secondary, '译文');
    },
  );

  test(
    'pair tracks by their adjusted starts without reusing missing lines',
    () {
      final original = StructuredLyrics(
        synced: true,
        offsetMs: 500,
        lines: [
          LyricsLine(startMs: 1000, value: 'First'),
          LyricsLine(startMs: 1400, value: 'Second'),
          LyricsLine(startMs: 3000, value: 'Third'),
          LyricsLine(startMs: 4000, value: 'Fourth'),
        ],
      );
      final translation = StructuredLyrics(
        synced: true,
        offsetMs: -100,
        lines: [
          LyricsLine(value: 'Untimed'),
          LyricsLine(startMs: 1880, value: '第二句'),
          LyricsLine(startMs: 3600, value: ' Third '),
          LyricsLine(startMs: 5100, value: 'Too late'),
        ],
      );
      final timeline = LyricTimeline.fromLyrics(
        Lyrics(sourceId: 'netease', entries: [original, translation]),
      )!;
      expect(timeline.at(const Duration(milliseconds: 1499)), isNull);
      expect(
        timeline.at(const Duration(milliseconds: 1500))?.secondary,
        isNull,
      );
      final pair = timeline.at(
        const Duration(milliseconds: 1600),
        calibrationMs: 200,
        leadMs: 500,
      )!;
      expect(pair.primary, 'Second');
      expect(pair.secondary, '第二句');
      expect(
        timeline.at(const Duration(milliseconds: 3500))?.secondary,
        isNull,
      );
      expect(
        timeline.at(const Duration(milliseconds: 4500))?.secondary,
        isNull,
      );
    },
  );

  test('resolve bilingual LRC rows, inline lyrics and blank intervals', () {
    final timeline = LyricTimeline.fromLyrics(
      Lyrics(
        sourceId: 'subsonic',
        entries: [
          LrcParser.parse(
            '[00:01.00]First\n[00:01.00]第一句\n'
            '[00:02.00]Second 第二句\n[00:03.00]\n[00:04.00]第 4 行',
          ),
        ],
      ),
    )!;
    final first = timeline.at(const Duration(seconds: 1))!;
    expect(first.primary, 'First');
    expect(first.secondary, '第一句');
    final second = timeline.at(const Duration(seconds: 2))!;
    expect(second.primary, 'Second');
    expect(second.secondary, '第二句');
    expect(timeline.at(const Duration(seconds: 3)), isNull);
    expect(timeline.at(const Duration(seconds: 4))?.primary, '第 4 行');
  });
}
