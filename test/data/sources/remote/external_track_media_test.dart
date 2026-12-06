import 'package:dio/dio.dart';
import 'package:echoes/data/models/embed_service_config.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:echoes/data/sources/remote/external_track_media.dart';
import 'package:echoes/data/sources/remote/gd_music_api_client.dart';
import 'package:flutter_test/flutter_test.dart';

const config = EmbedServiceConfig(
  enabled: true,
  baseUrl: 'https://embed.test',
  apiKey: 'test-key',
);

Dio transport(
  List<RequestOptions> calls,
  (int, Object) Function(RequestOptions) respond,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://gd.test'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        calls.add(request);
        final (status, data) = respond(request);
        final response = Response(
          requestOptions: request,
          statusCode: status,
          data: data,
        );
        if (status == 200) {
          handler.resolve(response);
        } else {
          handler.reject(
            DioException.badResponse(
              statusCode: status,
              requestOptions: request,
              response: response,
            ),
          );
        }
      },
    ),
  );
  return dio;
}

void main() {
  const art = 'https://cdn.test/art.jpg';
  const audio = 'https://cdn.test/song.mp3';
  late List<RequestOptions> embedCalls;
  late List<RequestOptions> gdCalls;
  late GdMusicApiClient gd;
  setUp(() {
    embedCalls = [];
    gdCalls = [];
    gd = GdMusicApiClient(transport(gdCalls, (r) => (200, {'url': audio})));
  });

  test(
    'playlist preview and lyrics resolve by track ID on the configured Embed',
    () async {
      final embed = EmbedServiceClient(
        transport(embedCalls, (r) {
          return switch (r.uri.pathSegments.last) {
            'list1' => (
              200,
              {
                'id': 'list1',
                'name': 'Playlist',
                'tracks': [
                  {'id': '42', 'title': 'Song'},
                ],
              },
            ),
            'preview' => (200, {'url': audio, 'br': 320, 'suffix': 'mp3'}),
            'cover' => (200, {'url': art}),
            'lyrics' => (200, {'lyric': 'line', 'tlyric': 'translation'}),
            _ => (400, {}),
          };
        }),
      );
      final song = (await embed.getExternalPlaylist(
        config: config,
        id: 'list1',
      )).songs.single;
      expect(song.previewPicId, isNull);
      final media = ExternalTrackMedia(config, embed, gd);
      final played = await media.resolvePreview(song);
      final lyric = await media.lyrics('netease', song.previewTrackId!, 'alt');
      expect(played.previewCoverUrl, art);
      expect(played.previewStreamUrl, audio);
      expect(played.bitRate, 320);
      expect(played.previewRequestHeaders.containsKey('X-API-Key'), isFalse);
      expect(lyric?.translation, 'translation');
      expect(embedCalls.map((r) => r.uri.path), [
        '/v1/external-playlists/list1',
        '/v1/external-tracks/42/preview',
        '/v1/external-tracks/42/cover',
        '/v1/external-tracks/42/lyrics',
      ]);
      expect(embedCalls.last.queryParameters['lyric_id'], 'alt');
      expect(
        embedCalls.every((r) => r.headers['X-API-Key'] == config.apiKey),
        isTrue,
      );
      expect(gdCalls, isEmpty);
    },
  );

  test(
    'metadata uses details and carries album image and track IDs to the download',
    () async {
      final embed = EmbedServiceClient(
        transport(embedCalls, (r) {
          final track = {
            'id': '42',
            'name': 'Song',
            'pic_id': '91',
            'lyric_id': '92',
          };
          return switch (r.uri.pathSegments.last) {
            'external-tracks' => (
              200,
              {
                'tracks': [track],
              },
            ),
            '42' => (
              200,
              {...track, 'track_number': 8, 'year': 2024, 'cover_url': ''},
            ),
            'cover' => (200, {'url': art}),
            'jobs' => (200, {'job_id': 'new'}),
            _ => (400, {}),
          };
        }),
      );
      final media = ExternalTrackMedia(config, embed, gd);
      final song = (await media.searchMetadataCandidates(
        source: 'netease',
        keyword: 'Song',
        limit: 3,
      )).single;
      expect(song.previewCoverUrl, art);
      expect(song.track, 8);
      expect(song.year, 2024);
      expect(embedCalls.last.uri.path, '/v1/external-tracks/42/cover');
      expect(embedCalls.last.queryParameters['pic_id'], '91');
      await embed.submitJob(
        config: config,
        libraryId: config.libraryId,
        trackId: song.previewTrackId!,
        source: 'netease',
        picId: song.previewPicId,
        lyricId: song.previewLyricId,
      );
      expect(embedCalls.last.data, containsPair('pic_id', '91'));
      expect(embedCalls.last.data, containsPair('lyric_id', '92'));
      expect(gdCalls, isEmpty);
    },
  );

  test(
    'server exhaustion propagates while legacy routes and other sources still play',
    () async {
      final song = Song(
        id: 'netease_42',
        title: 'Song',
        isPreview: true,
        previewTrackId: '42',
        previewSource: 'netease',
      );
      var status = 502;
      final embed = EmbedServiceClient(
        transport(
          embedCalls,
          (r) => (
            status,
            status == 502 ? {'error': 'upstream'} : '404 page not found',
          ),
        ),
      );
      final media = ExternalTrackMedia(config, embed, gd);
      await expectLater(media.resolvePreview(song), throwsA(isA<Exception>()));
      expect(gdCalls, isEmpty);
      status = 404;
      expect((await media.resolvePreview(song)).previewStreamUrl, audio);
      final count = embedCalls.length;
      expect(
        (await media.resolvePreview(
          song.copyWith(previewSource: 'kuwo'),
        )).previewStreamUrl,
        audio,
      );
      expect(embedCalls, hasLength(count));
      expect(gdCalls.map((r) => r.queryParameters['source']), [
        'netease',
        'kuwo',
      ]);
    },
  );
}
