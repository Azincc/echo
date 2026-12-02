import 'package:flutter/foundation.dart';

import '../../../data/models/song.dart';
import '../../../utils/pinyin_helper.dart';
import 'library_sorting.dart';

class SongListOrder {
  const SongListOrder({
    required this.songs,
    this.indexTags = const [],
    this.firstIndexByTag = const {},
  });

  final List<Song> songs;
  final List<String> indexTags;
  final Map<String, int> firstIndexByTag;
}

/// Prepares the ordering once per library snapshot or sort change. Only sort
/// fields cross the isolate boundary, so rows and playback retain the original
/// Song objects (including metadata that may differ for the same id).
Future<SongListOrder> prepareSongListOrder(
  List<Song> songs,
  SongSortOption option,
) async {
  if (songs.isEmpty || option == SongSortOption.defaultOrder) {
    return SongListOrder(songs: songs);
  }
  final rows = List.generate(songs.length, (index) {
    final song = songs[index];
    return _SortRow(
      index,
      song.title,
      song.artist,
      option.numericSortKey(song),
    );
  }, growable: false);
  final request = (rows: rows, option: option);
  final order = rows.length < 128
      ? await _orderRows(request)
      : await compute(_orderRows, request, debugLabel: 'Sort library songs');
  return SongListOrder(
    songs: [for (final index in order.indices) songs[index]],
    indexTags: order.firstIndexByTag.keys.toList(growable: false),
    firstIndexByTag: order.firstIndexByTag,
  );
}

typedef _SortRequest = ({List<_SortRow> rows, SongSortOption option});
typedef _IndexOrder = ({List<int> indices, Map<String, int> firstIndexByTag});

final _nonAscii = RegExp(r'[^\x00-\x7f]');

class _SortRow {
  _SortRow(this.index, this.title, this.artist, this.numericKey);

  final int index;
  final String title;
  final String? artist;
  final int numericKey;

  late final String rawKey = title.toLowerCase();
  late final String artistKey = (artist ?? '').toLowerCase();
  late final String pinyin = _nonAscii.hasMatch(title)
      ? PinyinUtils.getPinyin(title).toLowerCase()
      : rawKey;

  String get tag {
    if (pinyin.isEmpty) return '#';
    final letter = pinyin.codeUnitAt(0);
    return letter >= 97 && letter <= 122 ? pinyin[0].toUpperCase() : '#';
  }

  int compareTitle(_SortRow other) {
    final phonetic = pinyin.compareTo(other.pinyin);
    if (phonetic != 0) return phonetic;
    final raw = rawKey.compareTo(other.rawKey);
    return raw == 0 ? artistKey.compareTo(other.artistKey) : raw;
  }
}

Future<_IndexOrder> _orderRows(_SortRequest request) async {
  final (:rows, :option) = request;
  if (option.usesAlphabeticalIndexBar) {
    // A-Z is a grouped view; accumulating buckets preserves the order of
    // songs within each letter and builds jump offsets in the same pass.
    final groups = <String, List<int>>{};
    for (final row in rows) {
      (groups[row.tag] ??= []).add(row.index);
      if (kIsWeb && (row.index + 1) % 128 == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    final letters = groups.keys.where((letter) => letter != '#').toList()
      ..sort();
    if (groups.containsKey('#')) letters.add('#');
    final indices = <int>[];
    final firstIndexByTag = <String, int>{};
    for (final letter in letters) {
      firstIndexByTag[letter] = indices.length;
      indices.addAll(groups[letter]!);
    }
    return (indices: indices, firstIndexByTag: firstIndexByTag);
  }

  // Flutter web's compute runs on the current event loop. Resolve phonetic
  // keys in batches there so the most expensive work can yield to input.
  if (kIsWeb && rows.length >= 128) {
    for (final row in rows) {
      row.pinyin;
      if ((row.index + 1) % 128 == 0) await Future<void>.delayed(Duration.zero);
    }
  }
  rows.sort((left, right) {
    final numeric = left.numericKey.compareTo(right.numericKey);
    if (numeric != 0) return numeric;
    final title = option == SongSortOption.alphabeticalDesc
        ? right.compareTitle(left)
        : left.compareTitle(right);
    return title == 0 ? left.index.compareTo(right.index) : title;
  });
  return (
    indices: [for (final row in rows) row.index],
    firstIndexByTag: const <String, int>{},
  );
}
