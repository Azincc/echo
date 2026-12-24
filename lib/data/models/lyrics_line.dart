/// 单行歌词
class LyricsLine {
  final int? startMs;
  final String value;

  LyricsLine({this.startMs, required this.value});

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
