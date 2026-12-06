import '../../../core/utils/logger.dart';
import '../../models/embed_service_config.dart';
import '../../models/song.dart';
import 'embed_service_client.dart';
import 'gd_music_api_client.dart';

/// Media operations use the same library and provider order as external search.
class ExternalTrackMedia {
  final EmbedServiceConfig config;
  final EmbedServiceClient embed;
  final GdMusicApiClient gd;

  const ExternalTrackMedia(this.config, this.embed, this.gd);

  bool _useEmbed(String source) =>
      source == 'netease' && config.isEnabledAndConfigured;

  Future<String?> _cover(Song song) async {
    final current = song.previewCoverUrl?.trim();
    if (current != null && current.isNotEmpty) return current;
    final source = song.previewSource!;
    final picId = song.previewPicId?.trim();
    try {
      if (_useEmbed(source)) {
        final url = await embed.trackCover(config, song.previewTrackId!, picId);
        if (url != null) return url.isEmpty ? null : url;
      }
      if (picId != null && picId.isNotEmpty) {
        return await gd.resolveCoverUrl(source: source, picId: picId);
      }
    } catch (error) {
      // Cover lookup is optional for both playback and editing candidates.
      Logger.warn('External track artwork unavailable', error);
    }
    return null;
  }

  Future<Song> resolvePreview(Song song) async {
    final source = song.previewSource?.trim() ?? '';
    final id = song.previewTrackId?.trim() ?? '';
    if (source.isEmpty || id.isEmpty) throw StateError('试听歌曲缺少 source/trackId');
    final existing = song.previewStreamUrl?.trim() ?? '';
    if (existing.isNotEmpty) return song;
    final resolved =
        (_useEmbed(source) ? await embed.previewTrack(config, id) : null) ??
        await gd.resolveSongUrl(source: source, trackId: id);
    return song.copyWith(
      isPreview: true,
      previewStreamUrl: resolved.url,
      previewCoverUrl: await _cover(song),
      previewQualityLabel: resolved.qualityLabel,
      previewRequestHeaders: resolved.requiredHeaders,
      bitRate: resolved.bitRateKbps,
      suffix: resolved.suffix ?? song.suffix,
    );
  }

  Future<GdLyricResult?> lyrics(
    String source,
    String id,
    String? lyricId,
  ) async {
    if (_useEmbed(source)) {
      final result = await embed.trackLyrics(config, id, lyricId);
      if (result != null) return result;
    }
    return gd.fetchLyrics(
      source: source,
      lyricId: lyricId == null || lyricId.isEmpty ? id : lyricId,
    );
  }

  Future<List<Song>> searchMetadataCandidates({
    required String source,
    required String keyword,
    required int limit,
  }) async {
    if (limit <= 0) return const [];
    if (_useEmbed(source)) {
      final page = await embed.searchExternalTracks(
        config: config,
        source: source,
        query: keyword,
        page: 1,
        limit: limit < 10 ? 10 : limit,
      );
      if (page != null) {
        return Future.wait(
          page.songs.where((s) => s.title != '未知歌曲').take(limit).map((
            song,
          ) async {
            // Detail supplies track numbers, release dates and album art. Keep
            // the search match if optional detail is unavailable.
            try {
              final detail = await embed.trackDetail(
                config,
                song.previewTrackId!,
              );
              if (detail != null) {
                final cover = (detail.previewCoverUrl ?? '').trim();
                return detail.copyWith(
                  previewCoverUrl: cover.isNotEmpty
                      ? cover
                      : await _cover(
                          song.copyWith(previewPicId: detail.previewPicId),
                        ),
                );
              }
            } catch (error) {
              Logger.warn('External track detail unavailable', error);
            }
            return song.copyWith(previewCoverUrl: await _cover(song));
          }),
        );
      }
    }
    return gd.searchMetadataCandidates(
      keyword: keyword,
      source: source,
      limit: limit,
    );
  }
}
