import 'song.dart';

class ExternalPlaylist {
  const ExternalPlaylist({
    required this.id,
    required this.name,
    required this.creator,
    required this.coverUrl,
    required this.trackCount,
  });

  factory ExternalPlaylist.fromJson(Map<String, dynamic> json) =>
      ExternalPlaylist(
        id: json['id'] as String,
        name: json['name'] as String,
        creator: json['creator'] as String? ?? '',
        coverUrl: json['cover_url'] as String? ?? '',
        trackCount: json['track_count'] as int? ?? 0,
      );

  final String id;
  final String name;
  final String creator;
  final String coverUrl;
  final int trackCount;
}

class ExternalPlaylistDetail {
  ExternalPlaylistDetail.fromJson(Map<String, dynamic> json)
    : playlist = ExternalPlaylist.fromJson(json),
      unavailable = json['missing'] as int? ?? 0,
      songs = (json['tracks'] as List)
          .cast<Map<String, dynamic>>()
          .map((song) {
            final id = song['id'] as String;
            return Song(
              id: 'gd_netease_$id',
              title: song['title'] as String,
              artist: song['artist'] as String?,
              album: song['album'] as String?,
              track: song['track_number'] as int?,
              duration: (song['duration_ms'] as int? ?? 0) ~/ 1000,
              isPreview: true,
              previewSource: 'netease',
              previewTrackId: id,
              previewLyricId: song['lyric_id']?.toString() ?? id,
              previewPicId: song['pic_id']?.toString(),
              previewCoverUrl: song['cover_url'] as String?,
            );
          })
          .toList(growable: false);

  final ExternalPlaylist playlist;
  final int unavailable;
  final List<Song> songs;
}

class ExternalPlaylistImport {
  ExternalPlaylistImport.fromJson(Map<String, dynamic> json)
    : status = json['status'] as String,
      total = json['total'] as int? ?? 0,
      added = json['added'] as int? ?? 0,
      failed = json['failed'] as int? ?? 0,
      playlistId = json['playlist_id'] as String?,
      playlistName = json['playlist_name'] as String?,
      error = json['error'] as String?;

  final String status;
  final int total;
  final int added;
  final int failed;
  final String? playlistId;
  final String? playlistName;
  final String? error;

  bool get running => status == 'pending' || status == 'running';
  bool get canRetry => status == 'partial' || status == 'failed';
}
