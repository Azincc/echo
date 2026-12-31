part of 'song_metadata_edit_page.dart';

enum _MetadataFieldKey {
  title,
  artist,
  album,
  albumArtist,
  trackNumber,
  discNumber,
  year,
  genre,
  coverUrl,
  composer,
  label,
  comment,
  lyrics,
}

const _metadataFieldOrder = _MetadataFieldKey.values;

String _metadataFieldLabel(_MetadataFieldKey field) {
  return switch (field) {
    _MetadataFieldKey.title => '标题',
    _MetadataFieldKey.artist => '歌手',
    _MetadataFieldKey.album => '专辑',
    _MetadataFieldKey.albumArtist => '专辑歌手',
    _MetadataFieldKey.trackNumber => '曲号',
    _MetadataFieldKey.discNumber => '碟号',
    _MetadataFieldKey.year => '年份',
    _MetadataFieldKey.genre => '流派',
    _MetadataFieldKey.coverUrl => '封面 URL',
    _MetadataFieldKey.composer => '作曲',
    _MetadataFieldKey.label => '厂牌',
    _MetadataFieldKey.comment => '备注',
    _MetadataFieldKey.lyrics => '歌词',
  };
}

String _metadataFieldValue(
  _MetadataFieldKey field,
  EditableSongMetadata metadata,
) {
  return switch (field) {
    _MetadataFieldKey.title => metadata.title.trim(),
    _MetadataFieldKey.artist => metadata.artist.trim(),
    _MetadataFieldKey.album => metadata.album.trim(),
    _MetadataFieldKey.albumArtist => metadata.albumArtist.trim(),
    _MetadataFieldKey.trackNumber =>
      metadata.trackNumber > 0 ? '${metadata.trackNumber}' : '',
    _MetadataFieldKey.discNumber =>
      metadata.discNumber > 0 ? '${metadata.discNumber}' : '',
    _MetadataFieldKey.year => metadata.year > 0 ? '${metadata.year}' : '',
    _MetadataFieldKey.genre => metadata.genre.trim(),
    _MetadataFieldKey.coverUrl => metadata.coverUrl.trim(),
    _MetadataFieldKey.composer => metadata.composer.trim(),
    _MetadataFieldKey.label => metadata.label.trim(),
    _MetadataFieldKey.comment => metadata.comment.trim(),
    _MetadataFieldKey.lyrics => metadata.lyrics.trim(),
  };
}

/// Keep the editable values separate from the file snapshot and write intent.
/// Only the two fields required by /metadata/apply are always sent.
class _MetadataDraft {
  _MetadataDraft(Song song) {
    final library = EditableSongMetadata(
      title: song.title,
      artist: song.artist ?? '',
      album: song.album ?? '',
      trackNumber: song.track ?? 0,
      discNumber: song.discNumber ?? 0,
      year: song.year ?? 0,
      genre: song.genre ?? '',
    );
    for (final key in _metadataFieldOrder) {
      final value = _metadataFieldValue(key, library);
      _original[key] = value;
      _fields[key] = TextEditingController(text: value);
    }
  }

  final _original = <_MetadataFieldKey, String>{};
  final _fields = <_MetadataFieldKey, TextEditingController>{};

  TextEditingController operator [](_MetadataFieldKey key) => _fields[key]!;
  String original(_MetadataFieldKey key) => _original[key]!;
  String value(_MetadataFieldKey key) => this[key].text.trim();

  bool changed(_MetadataFieldKey key) {
    final text = value(key);
    if (text == original(key)) return false;
    if (key == _MetadataFieldKey.trackNumber ||
        key == _MetadataFieldKey.discNumber ||
        key == _MetadataFieldKey.year) {
      // Leading zeros alone must not rewrite compound tags such as 3/12.
      return int.tryParse(text, radix: 10)?.toString() != original(key);
    }
    return true;
  }

  Set<_MetadataFieldKey> get changes =>
      _metadataFieldOrder.where(changed).toSet();

  void mergeFile(EditableSongMetadata file) {
    for (final key in _metadataFieldOrder) {
      // The cover field is a replacement URL, never a library ID or signed URL.
      if (key == _MetadataFieldKey.coverUrl) continue;
      final tag = _metadataFieldValue(key, file);
      if (tag.isEmpty &&
          (key == _MetadataFieldKey.title || key == _MetadataFieldKey.artist)) {
        continue;
      }
      if (!changed(key) && tag != original(key)) this[key].text = tag;
      _original[key] = tag;
    }
  }

  void restore(_MetadataFieldKey key) => this[key].text = original(key);

  EditableSongMetadata metadata({bool forWrite = false}) {
    String optional(_MetadataFieldKey key) =>
        !forWrite || changed(key) ? value(key) : '';
    int number(_MetadataFieldKey key) => int.tryParse(optional(key)) ?? 0;
    return EditableSongMetadata(
      title: value(_MetadataFieldKey.title),
      artist: value(_MetadataFieldKey.artist),
      album: optional(_MetadataFieldKey.album),
      albumArtist: optional(_MetadataFieldKey.albumArtist),
      trackNumber: number(_MetadataFieldKey.trackNumber),
      discNumber: number(_MetadataFieldKey.discNumber),
      year: number(_MetadataFieldKey.year),
      genre: optional(_MetadataFieldKey.genre),
      coverUrl: optional(_MetadataFieldKey.coverUrl),
      composer: optional(_MetadataFieldKey.composer),
      label: optional(_MetadataFieldKey.label),
      comment: optional(_MetadataFieldKey.comment),
      lyrics: optional(_MetadataFieldKey.lyrics),
      setAlbumArtist:
          forWrite && optional(_MetadataFieldKey.albumArtist).isNotEmpty,
      clearFields: [
        if (forWrite)
          for (final key in changes)
            if (key != _MetadataFieldKey.coverUrl &&
                key != _MetadataFieldKey.title &&
                key != _MetadataFieldKey.artist &&
                value(key).isEmpty)
              key.name,
      ],
    );
  }

  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
  }
}
