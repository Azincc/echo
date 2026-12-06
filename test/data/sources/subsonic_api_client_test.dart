import 'package:dio/dio.dart';
import 'package:echoes/core/network/fallback_interceptor.dart';
import 'package:echoes/data/sources/subsonic_api_client.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/core/utils/logger.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('media URLs use only an address configured for the bound library', () {
    const route = ServerAddress(
      id: 'current',
      libraryId: 'music',
      label: 'Music',
      url: 'https://music.test/server',
      priority: 0,
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://previous.test'));
    final client = SubsonicApiClient(dio: dio)
      ..setLibrary(
        MusicLibrary(
          id: 'music',
          name: 'Music',
          addresses: [route],
          createdAt: DateTime(2025),
          updatedAt: DateTime(2025),
          authType: MusicLibraryAuthType.apiKey,
          apiKey: 'fixture-key',
        ),
      );
    expect(client.getCoverArtUrl('cover'), isEmpty);
    expect(
      client.getStreamUrl('song', baseUrl: 'https://music.test/other'),
      isEmpty,
    );
    expect(client.getDownloadUrl('song'), isEmpty);
    dio.options.baseUrl = route.url;
    expect(
      Uri.parse(client.getCoverArtUrl('cover')).queryParameters['apiKey'],
      'fixture-key',
    );
    final stream = client.getStreamUrl('song');
    Logger.clearBuffer();
    addTearDown(Logger.clearBuffer);
    Logger.warn('Unable to load stream', StateError(stream));
    expect(Logger.exportLogs(), isNot(contains('fixture-key')));
    expect(Logger.exportLogs(), contains('/rest/stream'));
  });

  test('non-idempotent request marker reaches Dio request options', () async {
    final dio = Dio();
    RequestOptions? capturedOptions;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          capturedOptions = options;
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              data: <String, dynamic>{
                'subsonic-response': <String, dynamic>{'status': 'ok'},
              },
            ),
          );
        },
      ),
    );
    final client = SubsonicApiClient(dio: dio);

    await client.get('/rest/updatePlaylist', allowFallbackRetry: false);

    expect(
      capturedOptions?.extra[FallbackInterceptor.allowRetryExtraKey],
      isFalse,
    );
  });
}
