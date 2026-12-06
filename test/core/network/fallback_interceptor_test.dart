import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/fallback_interceptor.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:flutter_test/flutter_test.dart';

const _pingOk = '{"subsonic-response":{"status":"ok"}}';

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
    'cold startup requests share the verified fallback before slower probes finish',
    () async {
      final homeReply = Completer<ResponseBody>();
      final slowReply = Completer<ResponseBody>();
      final probes = <String>[];
      final probe = Dio()
        ..httpClientAdapter = _Adapter((options) async {
          final host = options.uri.host;
          probes.add(host);
          if (host == 'home.test') return homeReply.future;
          if (host == 'slow.test') return slowReply.future;
          return ResponseBody.fromString(_pingOk, 200);
        });
      addTearDown(probe.close);
      const home = ServerAddress(
        id: 'home',
        libraryId: 'music',
        label: 'Home',
        url: 'https://home.test',
        priority: 0,
        isLocked: true,
        status: ServerAddressStatus.ok,
      );
      final pool = AddressPool(probe)
        ..setAddresses([
          home,
          home.copyWith(
            id: 'public',
            url: 'https://public.test',
            priority: 1,
            isLocked: false,
          ),
          home.copyWith(
            id: 'slow',
            url: 'https://slow.test',
            priority: 2,
            isLocked: false,
          ),
        ]);
      final completedRound = pool.probeAll();
      final sent = <String>[];
      final requests = Dio()
        ..httpClientAdapter = _Adapter((options) async {
          sent.add(options.uri.host);
          return ResponseBody.fromString('music', 200);
        });
      addTearDown(requests.close);
      requests.interceptors.add(FallbackInterceptor(pool, requests));
      final pending = Future.wait(
        List.generate(6, (i) => requests.get('/page/$i')),
      );
      await Future<void>.delayed(Duration.zero);
      expect(sent, isEmpty);
      expect(pool.readyAddress, isNull);
      homeReply.complete(ResponseBody.fromString('offline', 503));
      await pending;
      expect(sent, List.filled(6, 'public.test'));
      expect(
        probes,
        unorderedEquals(['home.test', 'public.test', 'slow.test']),
      );
      expect(pool.isProbingAll, isTrue);
      slowReply.complete(ResponseBody.fromString('offline', 503));
      await completedRound;
    },
  );

  test(
    'a late connection error retries on the fallback selected by a concurrent request',
    () async {
      final probe = Dio()
        ..httpClientAdapter = _Adapter(
          (_) async => ResponseBody.fromString(_pingOk, 200),
        );
      addTearDown(probe.close);
      const primary = ServerAddress(
        id: 'primary',
        libraryId: 'music',
        label: 'Primary',
        url: 'https://primary.test',
        priority: 0,
      );
      final backup = primary.copyWith(
        id: 'backup',
        url: 'https://backup.test',
        priority: 1,
      );
      final pool = AddressPool(probe)..setAddresses([primary, backup]);
      await pool.probeAll();
      final lateStarted = Completer<void>();
      final releaseLate = Completer<void>();
      final hosts = <String, List<String>>{};
      final requests = Dio()
        ..httpClientAdapter = _Adapter((options) async {
          (hosts[options.path] ??= []).add(options.uri.host);
          if (options.uri.host == 'backup.test') {
            return ResponseBody.fromString('ok', 200);
          }
          if (options.path == '/late') {
            lateStarted.complete();
            await releaseLate.future;
          }
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'offline',
          );
        });
      addTearDown(requests.close);
      requests.interceptors.add(FallbackInterceptor(pool, requests));

      await expectLater(requests.get('/first'), throwsA(isA<DioException>()));
      final late = requests.get('/late');
      await lateStarted.future;
      expect((await requests.get('/switch')).data, 'ok');
      expect(pool.readyAddress?.id, backup.id);
      releaseLate.complete();
      expect((await late).data, 'ok');
      expect(hosts['/late'], ['primary.test', 'backup.test']);
      expect(hosts['/switch'], ['primary.test', 'backup.test']);
    },
  );

  test(
    'a locked route requires consecutive failures from the current library',
    () async {
      final probe = Dio()
        ..httpClientAdapter = _Adapter(
          (_) async => ResponseBody.fromString(_pingOk, 200),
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
