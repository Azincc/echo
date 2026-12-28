import 'package:dio/dio.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/repositories/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AuthRepository.detectServerCapabilities', () {
    test(
      'extracts OpenSubsonic metadata even when unauthenticated ping returns code 10',
      () async {
        BaseOptions? capturedBaseOptions;
        RequestOptions? capturedRequest;

        final repository = AuthRepository(
          dioFactory: (options) {
            capturedBaseOptions = options;
            final dio = Dio(options);
            dio.interceptors.add(
              InterceptorsWrapper(
                onRequest: (request, handler) {
                  capturedRequest = request;
                  handler.resolve(
                    Response<Map<String, dynamic>>(
                      requestOptions: request,
                      statusCode: 200,
                      data: <String, dynamic>{
                        'subsonic-response': <String, dynamic>{
                          'status': 'failed',
                          'version': '1.16.1',
                          'type': 'navidrome',
                          'serverVersion': '0.53.3',
                          'openSubsonic': true,
                          'error': <String, dynamic>{
                            'code': 10,
                            'message': "Required param 'u' is missing",
                          },
                        },
                      },
                    ),
                  );
                },
              ),
            );
            return dio;
          },
        );

        final capabilities = await repository.detectServerCapabilities(
          'https://music.example.com///',
        );

        expect(capturedBaseOptions?.baseUrl, 'https://music.example.com');
        expect(capturedRequest?.path, '/rest/ping');
        expect(capturedRequest?.queryParameters['f'], 'json');
        expect(capabilities.isOpenSubsonic, isTrue);
        expect(capabilities.supportsApiKey, isTrue);
        expect(capabilities.serverType, 'navidrome');
        expect(capabilities.serverVersion, '0.53.3');
        expect(capabilities.latencyMs, isNotNull);
      },
    );

    test('parses string JSON payloads from reverse proxies', () async {
      final repository = AuthRepository(
        dioFactory: (options) {
          final dio = Dio(options);
          dio.interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) {
                handler.resolve(
                  Response<String>(
                    requestOptions: request,
                    statusCode: 200,
                    data:
                        '{"subsonic-response":{"status":"ok","type":"gonic","openSubsonic":true}}',
                  ),
                );
              },
            ),
          );
          return dio;
        },
      );

      final capabilities = await repository.detectServerCapabilities(
        'https://gonic.example.com',
      );
      expect(capabilities.isOpenSubsonic, isTrue);
      expect(capabilities.serverType, 'gonic');
    });

    test('throws FormatException for non-Subsonic HTML endpoints', () async {
      final repository = AuthRepository(
        dioFactory: (options) {
          final dio = Dio(options);
          dio.interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) {
                handler.resolve(
                  Response<String>(
                    requestOptions: request,
                    statusCode: 200,
                    data: '<!doctype html><html><body>Hello</body></html>',
                  ),
                );
              },
            ),
          );
          return dio;
        },
      );

      await expectLater(
        repository.detectServerCapabilities('https://example.com'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('AuthRepository login URL normalization', () {
    test('strips trailing slashes when saving library address', () async {
      final repository = AuthRepository(
        dioFactory: (options) {
          final dio = Dio(options);
          dio.interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) {
                if (request.path == '/rest/ping') {
                  handler.resolve(
                    Response<Map<String, dynamic>>(
                      requestOptions: request,
                      data: <String, dynamic>{
                        'subsonic-response': <String, dynamic>{
                          'status': 'ok',
                          'type': 'navidrome',
                          'serverVersion': '0.53.3',
                          'openSubsonic': true,
                        },
                      },
                    ),
                  );
                  return;
                }
                handler.resolve(
                  Response<Map<String, dynamic>>(
                    requestOptions: request,
                    data: <String, dynamic>{
                      'subsonic-response': <String, dynamic>{'status': 'ok'},
                    },
                  ),
                );
              },
            ),
          );
          return dio;
        },
      );

      final result = await repository.loginWithApiKey(
        serverUrl: 'https://music.example.com/',
        username: 'alice',
        apiKey: 'secret-key',
      );

      expect(result.success, isTrue);
      expect(result.library?.authType, MusicLibraryAuthType.apiKey);
      expect(result.library?.addresses.single.url, 'https://music.example.com');
      expect(result.library?.addresses.single.lastLatencyMs, isNotNull);
    });
  });
}
