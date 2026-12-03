import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/fallback_interceptor.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.fetchResponse);

  final Future<ResponseBody> Function(RequestOptions) fetchResponse;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => fetchResponse(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'a locked route requires consecutive failures from the current library',
    () async {
      final probe = Dio()
        ..httpClientAdapter = _Adapter(
          (_) async => ResponseBody.fromString('', 200),
        );
      addTearDown(probe.close);
      final pool = AddressPool(probe)..autoFallback = false;
      const first = ServerAddress(
        id: 'shared',
        libraryId: 'one',
        label: 'Server',
        url: 'https://route.test',
        priority: 0,
        isLocked: true,
      );
      pool.setAddresses([first]);
      await pool.probeAll();

      final delayedStarted = Completer<void>();
      final releaseDelayed = Completer<void>();
      final requests = Dio()
        ..httpClientAdapter = _Adapter((options) async {
          if (options.path == '/delayed') {
            delayedStarted.complete();
            await releaseDelayed.future;
          }
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          );
        });
      addTearDown(requests.close);
      requests.interceptors.add(FallbackInterceptor(pool, requests));
      Future<void> fail(String path) =>
          expectLater(requests.get<void>(path), throwsA(isA<DioException>()));

      await fail('/first');
      expect(pool.activeAddress?.status, ServerAddressStatus.ok);
      final delayed = fail('/delayed');
      await delayedStarted.future;
      final second = first.copyWith(libraryId: 'two');
      pool.setAddresses([second]);
      await pool.probeAll();
      await fail('/first-in-new-library');
      releaseDelayed.complete();
      await delayed;
      expect(pool.activeAddress?.status, ServerAddressStatus.ok);

      await fail('/second-in-new-library');
      expect(pool.activeAddress?.libraryId, 'two');
      expect(pool.activeAddress?.status, ServerAddressStatus.failed);
      expect(pool.isManualMode, isTrue);
    },
  );
}
