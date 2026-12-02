import '../../../utils/pinyin_helper.dart';

/// Collects library records in A–Z groups, preserving their order within
/// each group. Names without an alphabetical initial are listed last.
Map<String, List<T>> groupLibraryItemsByInitial<T>(
  Iterable<T> items,
  String Function(T) nameOf,
) {
  final groups = <String, List<T>>{};
  for (final item in items) {
    final letter = PinyinUtils.getFirstChar(nameOf(item));
    (groups[letter] ??= []).add(item);
  }
  final other = groups.remove('#');
  final letters = groups.keys.toList()..sort();
  return {
    for (final letter in letters) letter: groups[letter]!,
    if (other != null) '#': other,
  };
}
