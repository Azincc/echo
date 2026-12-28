import 'package:lpinyin/lpinyin.dart' as lp;

class PinyinUtils {
  /// 获取字符串的首字符（用于索引和排序）
  ///
  /// 如果是中文，返回拼音首字母（大写）
  /// 如果是英文，返回首字母（大写）
  /// 如果是其他字符，返回 '#'
  static String getFirstChar(String str) {
    if (str.isEmpty) return '#';

    var initial = str[0];
    if (lp.ChineseHelper.isChinese(initial)) {
      // Only the first word determines the index. Preserve the library's
      // phrase lookup for polyphones such as 重庆, without transliterating
      // the remainder of every album or artist name.
      final text = lp.ChineseHelper.convertToSimplifiedChinese(str);
      final phrase = lp.PinyinHelper.convertToMultiPinyin(
        text,
        '',
        lp.PinyinFormat.WITHOUT_TONE,
      );
      final pinyin = phrase?.pinyin ?? getPinyin(text[0]);
      if (pinyin.isEmpty) return '#';
      initial = pinyin[0];
    }
    final letter = initial.toUpperCase();
    final code = letter.codeUnitAt(0);
    return code >= 65 && code <= 90 ? letter : '#';
  }

  /// 获取字符串的拼音
  ///
  /// [defPinyin] 默认拼音，如果转换失败则返回此值
  /// [format] 拼音格式，默认为不带声调
  static String getPinyin(
    String str, {
    String defPinyin = '#',
    lp.PinyinFormat format = lp.PinyinFormat.WITHOUT_TONE,
  }) {
    // lpinyin 2.x 使用 PinyinHelper.getPinyin
    try {
      return lp.PinyinHelper.getPinyin(str, separator: '', format: format);
    } catch (e) {
      return defPinyin;
    }
  }
}
