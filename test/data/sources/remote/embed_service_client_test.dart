import 'package:dio/dio.dart';
import 'package:echoes/data/models/embed_service_config.dart';
import 'package:echoes/data/models/song.dart';
import 'package:echoes/data/sources/remote/embed_service_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const config = EmbedServiceConfig(
    enabled: true,
    baseUrl: 'https://embed.test',
    apiKey: 'test-key',
    libraryId: 'second',
  );
  final song = Song(
    id: '42',
    title: 'Library title',
    artist: 'Singer',
    path: 'Music/42.mp3',
    track: 3,
  );
  late EmbedServiceClient client;
  late RequestOptions request;
  late Object body;

  setUp(() {
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          request = options;
          handler.resolve(
            Response(requestOptions: options, statusCode: 200, data: body),
          );
        },
      ),
    );
    client = EmbedServiceClient(dio);
  });

  test(
    'reads file tags without sending library tags or running a search',
    () async {
      body = {
        'current': {
          'artist': 'Singer',
          'albumArtist': 'Various Artists',
          'composer': 'Composer',
          'trackNumber': 3,
          'lyrics': '[00:01]one\n[00:02]two',
        },
      };
      final tags = await client.readCurrentMetadata(config: config, song: song);
      expect(request.uri.path, '/v1/metadata/candidates');
      expect(request.headers['X-API-Key'], config.apiKey);
      expect(request.data, {
        'song': {
          'id': song.id,
          'path': song.path,
          'libraryId': config.libraryId,
        },
        'search': {'dimensions': []},
      });
      expect(tags!.albumArtist, 'Various Artists');
      expect(tags.composer, 'Composer');
      expect(tags.trackNumber, 3);
      expect(tags.lyrics, '[00:01]one\n[00:02]two');
      expect(tags.title, isEmpty);
    },
  );

  test(
    'missing or malformed tags allow the editor to use library values',
    () async {
      for (final current in [
        null,
        {'title': '', 'year': 0},
        {'trackNumber': 'bad'},
      ]) {
        body = {'current': current};
        expect(
          await client.readCurrentMetadata(config: config, song: song),
          isNull,
        );
      }
      body = {
        'current': {'lyrics': 'sidecar only'},
      };
      final tags = await client.readCurrentMetadata(config: config, song: song);
      expect(tags!.lyrics, 'sidecar only');
      expect(tags.albumArtist, isEmpty);
    },
  );

  test('applies only supplied tags and explicit edit instructions', () async {
    body = {'job_id': 'job'};
    const metadata = EditableSongMetadata(
      title: 'Title',
      artist: 'Singer',
      albumArtist: 'Singer',
      setAlbumArtist: true,
      clearFields: ['genre', 'year'],
      label: ' ',
    );
    final id = await client.applyMetadata(
      config: config,
      song: song,
      metadata: metadata,
    );
    expect(id, 'job');
    expect(request.uri.path, '/v1/metadata/apply');
    expect(request.data['metadata'], {
      'title': 'Title',
      'artist': 'Singer',
      'albumArtist': 'Singer',
      'setAlbumArtist': true,
      'clearFields': ['genre', 'year'],
    });
    expect(const EditableSongMetadata().toJson(), {'title': '', 'artist': ''});
  });
}
