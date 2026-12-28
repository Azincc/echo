/// 单行歌词
class LyricsLine {
  final int? startMs;
  final String value;

  LyricsLine({this.startMs, required this.value});

  late final LyricText parts = LyricText.parse(value);

  static final _visibleCharacter = RegExp(
    r'[^\s\u0000-\u001F\u007F-\u009F\u00AD\u034F\u061C\u180E'
    r'\u200B-\u200F\u2028-\u202F\u2060-\u206F\uFE00-\uFE0F\uFEFF]',
    unicode: true,
  );

  static bool hasVisibleText(String text) => _visibleCharacter.hasMatch(text);

  factory LyricsLine.fromJson(Map<String, dynamic> json) {
    return LyricsLine(
      startMs: json['start'] as int?,
      value: json['value'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() {
    return {if (startMs != null) 'start': startMs, 'value': value};
  }
}

/// A display-only split. Keep the provider's raw text intact for caching.
class LyricText {
  const LyricText(this.primary, [this.secondary]);

  final String primary;
  final String? secondary;

  static final _lineBreak = RegExp(r'[\r\n]+');
  static final _latin = RegExp(r'[A-Za-z]');
  static final _han = RegExp(r'[\u4e00-\u9fff]');
  static final _enZhBoundary = RegExp(
    r'^(.*?[A-Za-z0-9][^\u4e00-\u9fff]*?)\s+([\u4e00-\u9fff].*)$',
  );
  static final _zhEnBoundary = RegExp(r'^([\u4e00-\u9fff].*?)\s+([A-Za-z].*)$');

  factory LyricText.parse(String raw, {bool splitInline = true}) {
    final text = raw.trim();
    final lines = text.split(_lineBreak);
    if (lines.length > 1) {
      return LyricText(lines.first.trim()).withTranslation(lines[1]);
    }
    if (splitInline && _latin.hasMatch(text) && _han.hasMatch(text)) {
      final match =
          _enZhBoundary.firstMatch(text) ?? _zhEnBoundary.firstMatch(text);
      if (match != null) {
        return LyricText(match[1]!.trim()).withTranslation(match[2]!);
      }
    }
    return LyricText(text);
  }

  LyricText withTranslation(String value) {
    final translation = value.trim();
    if (translation == primary || !LyricsLine.hasVisibleText(translation)) {
      return this;
    }
    return LyricText(primary, translation);
  }
}
