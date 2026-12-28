import '../../../data/models/playlist.dart';
import '../../../data/models/song.dart';
import '../../../utils/pinyin_helper.dart';

enum SongSortOption {
  defaultOrder,
  alphabeticalAsc,
  alphabeticalDesc,
  durationAsc,
  durationDesc,
  updatedAsc,
  updatedDesc,
}

const selectableSongSortOptions = <SongSortOption>[
  SongSortOption.defaultOrder,
  SongSortOption.alphabeticalAsc,
  SongSortOption.alphabeticalDesc,
  SongSortOption.durationAsc,
  SongSortOption.durationDesc,
  SongSortOption.updatedAsc,
  SongSortOption.updatedDesc,
];

const selectableSongSortOptionsWithoutDefault = <SongSortOption>[
  SongSortOption.alphabeticalAsc,
  SongSortOption.alphabeticalDesc,
  SongSortOption.durationAsc,
  SongSortOption.durationDesc,
  SongSortOption.updatedAsc,
  SongSortOption.updatedDesc,
];

extension SongSortOptionX on SongSortOption {
  String get label {
    switch (this) {
      case SongSortOption.defaultOrder:
        return '默认顺序';
      case SongSortOption.alphabeticalAsc:
        return '字母 A-Z';
      case SongSortOption.alphabeticalDesc:
        return '字母 Z-A';
      case SongSortOption.durationAsc:
        return '时长从短到长';
      case SongSortOption.durationDesc:
        return '时长从长到短';
      case SongSortOption.updatedAsc:
        return '时间从旧到新';
      case SongSortOption.updatedDesc:
        return '时间从新到旧';
    }
  }

  bool get usesAlphabeticalIndexBar => this == SongSortOption.alphabeticalAsc;

  int numericSortKey(Song song) => switch (this) {
    SongSortOption.durationAsc => song.duration ?? -1,
    SongSortOption.durationDesc => -(song.duration ?? -1),
    SongSortOption.updatedAsc => song.created?.millisecondsSinceEpoch ?? -1,
    SongSortOption.updatedDesc => -(song.created?.millisecondsSinceEpoch ?? -1),
    _ => 0,
  };
}

List<Song> sortSongs(List<Song> songs, SongSortOption option) {
  if (songs.length < 2 || option == SongSortOption.defaultOrder) {
    return List<Song>.of(songs);
  }

  final sorted = List<Song>.of(songs);
  sorted.sort((left, right) => compareSongsForSort(left, right, option));
  return sorted;
}

/// Compares two songs using the same ordering as [sortSongs].
///
/// Keeping the comparator public lets callers sort richer row models while
/// retaining metadata such as a song's original position in a playlist.
int compareSongsForSort(Song left, Song right, SongSortOption option) {
  if (option == SongSortOption.defaultOrder) return 0;
  final numeric = option
      .numericSortKey(left)
      .compareTo(option.numericSortKey(right));
  if (numeric != 0) return numeric;
  return option == SongSortOption.alphabeticalDesc
      ? _compareSongAlphabetically(right, left)
      : _compareSongAlphabetically(left, right);
}

enum PlaylistSortOption {
  defaultOrder,
  alphabeticalAsc,
  alphabeticalDesc,
  durationAsc,
  durationDesc,
  updatedAsc,
  updatedDesc,
}

const selectablePlaylistSortOptions = <PlaylistSortOption>[
  PlaylistSortOption.defaultOrder,
  PlaylistSortOption.alphabeticalAsc,
  PlaylistSortOption.alphabeticalDesc,
  PlaylistSortOption.durationAsc,
  PlaylistSortOption.durationDesc,
  PlaylistSortOption.updatedAsc,
  PlaylistSortOption.updatedDesc,
];

extension PlaylistSortOptionX on PlaylistSortOption {
  String get label {
    switch (this) {
      case PlaylistSortOption.defaultOrder:
        return '默认顺序';
      case PlaylistSortOption.alphabeticalAsc:
        return '字母 A-Z';
      case PlaylistSortOption.alphabeticalDesc:
        return '字母 Z-A';
      case PlaylistSortOption.durationAsc:
        return '时长从短到长';
      case PlaylistSortOption.durationDesc:
        return '时长从长到短';
      case PlaylistSortOption.updatedAsc:
        return '更新时间从旧到新';
      case PlaylistSortOption.updatedDesc:
        return '更新时间从新到旧';
    }
  }
}

List<Playlist> sortPlaylists(
  List<Playlist> playlists,
  PlaylistSortOption option,
) {
  final sorted = List<Playlist>.of(playlists);

  int updated(Playlist playlist) =>
      (playlist.changed ?? playlist.created)?.millisecondsSinceEpoch ?? -1;

  void sortBy(int Function(Playlist) key, {bool descending = false}) {
    sorted.sort((left, right) {
      final result = key(left).compareTo(key(right));
      if (result == 0) return _comparePlaylistAlphabetically(left, right);
      return descending ? -result : result;
    });
  }

  switch (option) {
    case PlaylistSortOption.defaultOrder:
      return sorted;
    case PlaylistSortOption.alphabeticalAsc:
      sorted.sort(_comparePlaylistAlphabetically);
    case PlaylistSortOption.alphabeticalDesc:
      sorted.sort((left, right) => _comparePlaylistAlphabetically(right, left));
    case PlaylistSortOption.durationAsc:
      sortBy((playlist) => playlist.duration);
    case PlaylistSortOption.durationDesc:
      sortBy((playlist) => playlist.duration, descending: true);
    case PlaylistSortOption.updatedAsc:
      sortBy(updated);
    case PlaylistSortOption.updatedDesc:
      sortBy(updated, descending: true);
  }
  return sorted;
}

int _compareSongAlphabetically(Song left, Song right) {
  return _compareAlphabetically(
    primaryLeft: left.title,
    primaryRight: right.title,
    secondaryLeft: left.artist,
    secondaryRight: right.artist,
  );
}

int _comparePlaylistAlphabetically(Playlist left, Playlist right) {
  return _compareAlphabetically(
    primaryLeft: left.name,
    primaryRight: right.name,
    secondaryLeft: left.owner,
    secondaryRight: right.owner,
  );
}

int _compareAlphabetically({
  required String primaryLeft,
  required String primaryRight,
  String? secondaryLeft,
  String? secondaryRight,
}) {
  final leftPinyin = PinyinUtils.getPinyin(primaryLeft).toLowerCase();
  final rightPinyin = PinyinUtils.getPinyin(primaryRight).toLowerCase();
  final primaryResult = leftPinyin.compareTo(rightPinyin);
  if (primaryResult != 0) return primaryResult;

  final leftRaw = primaryLeft.toLowerCase();
  final rightRaw = primaryRight.toLowerCase();
  final rawResult = leftRaw.compareTo(rightRaw);
  if (rawResult != 0) return rawResult;

  final leftSecondary = (secondaryLeft ?? '').toLowerCase();
  final rightSecondary = (secondaryRight ?? '').toLowerCase();
  return leftSecondary.compareTo(rightSecondary);
}
