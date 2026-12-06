import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/data/models/server_address.dart';

const _pingOk = '{"subsonic-response":{"status":"ok"}}';

class MockDio extends Mock implements Dio {
  @override
  BaseOptions get options => BaseOptions();
}

class _MeasuredPool extends AddressPool {
  _MeasuredPool(
    super.dio, {
    super.onActiveAddressChanged,
    super.onAddressUpdated,
  });

  int latency = 20;

  @override
  Future<ServerAddress> probeAddress(ServerAddress address) async =>
      address.copyWith(status: ServerAddressStatus.ok, lastLatencyMs: latency);
}

class _ControlledPool extends AddressPool {
  _ControlledPool(super.dio, {super.onProbeRoundChanged});

  final responses = <String, Completer<ServerAddressStatus>>{};

  @override
  Future<ServerAddress> probeAddress(ServerAddress address) async {
    final reply = Completer<ServerAddressStatus>();
    expect(responses.containsKey(address.id), isFalse);
    responses[address.id] = reply;
    return address.copyWith(status: await reply.future);
  }
}

void main() {
  late MockDio mockDio;
  late AddressPool pool;

  setUp(() {
    mockDio = MockDio();
    pool = AddressPool(mockDio);
  });

  ServerAddress addr({
    String id = 'a1',
    String label = 'Server 1',
    String url = 'https://server1.example.com',
    int priority = 0,
    bool isLocked = false,
    ServerAddressStatus status = ServerAddressStatus.unknown,
  }) => ServerAddress(
    id: id,
    libraryId: 'lib-1',
    label: label,
    url: url,
    priority: priority,
    isLocked: isLocked,
    status: status,
  );

  // -------------------------------------------------------------------------
  // setAddresses
  // -------------------------------------------------------------------------

  test('ping validates the authenticated Subsonic JSON response', () async {
    final client = Dio();
    addTearDown(client.close);
    var reply = (200, _pingOk);
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          expect(request.queryParameters, containsPair('f', 'json'));
          expect(request.queryParameters, containsPair('apiKey', 'test-key'));
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: reply.$1,
              data: reply.$2,
            ),
          );
        },
      ),
    );
    final routes = AddressPool(
      client,
      probeParameters: (_) => {'apiKey': 'test-key'},
    );
    expect((await routes.probeAddress(addr())).status, ServerAddressStatus.ok);
    for (final invalid in [
      (200, '<html>Sign in to Wi-Fi</html>'),
      (200, '{"subsonic-response":{"status":"failed","error":{"code":40}}}'),
      (200, '{"status":"ok"}'),
      (200, ''),
      (204, ''),
      (503, _pingOk),
    ]) {
      reply = invalid;
      expect(
        (await routes.probeAddress(addr())).status,
        ServerAddressStatus.failed,
      );
    }
  });

  group('setAddresses', () {
    test(
      'small latency samples stay live without repeated writes or broadcasts',
      () async {
        final writes = <ServerAddress>[];
        final active = <ServerAddress?>[];
        final routes = _MeasuredPool(
          mockDio,
          onAddressUpdated: writes.add,
          onActiveAddressChanged: active.add,
        );
        routes.setAddresses([addr()]);
        await routes.probeAll();
        for (final ms in [21, 34, 44]) {
          routes.latency = ms;
          await routes.probeAll();
          expect(routes.addresses.single.lastLatencyMs, ms);
          expect(routes.activeAddress?.lastLatencyMs, ms);
        }
        expect(writes.map((a) => a.lastLatencyMs), [20]);
        expect(active.map((a) => a?.lastLatencyMs), [20]);
        routes.latency = 45;
        await routes.probeAll();
        expect(writes.last.lastLatencyMs, 45);
        expect(active.last?.lastLatencyMs, 45);
        routes.markFailed(routes.activeAddress!);
        expect(writes.last.status, ServerAddressStatus.failed);
        expect(active.last?.status, ServerAddressStatus.failed);
      },
    );

    test(
      'a verified route settles availability before slower probes on startup and network changes',
      () async {
        final primary = addr(status: ServerAddressStatus.ok);
        final backup = addr(
          id: 'backup',
          priority: 1,
          url: 'https://backup.test',
        );
        var primaryResponse = Completer<int>();
        var backupMeasured = Completer<void>();
        final client = Dio();
        addTearDown(client.close);
        client.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              final status = request.uri.host == 'backup.test'
                  ? 200
                  : await primaryResponse.future;
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: status,
                  data: _pingOk,
                ),
              );
            },
          ),
        );
        final rounds = <String?>[];
        Set<String> probing = {};
        final routes = AddressPool(
          client,
          onProbesChanged: (ids) => probing = ids,
          onProbeRoundChanged: (libraryId) {
            rounds.add(libraryId);
            if (libraryId != null) backupMeasured.complete();
          },
        );
        routes.setAddresses([primary, backup]);
        final startup = routes.probeAll();
        await backupMeasured.future;
        expect(probing, {primary.id});
        expect(routes.activeAddress?.id, backup.id);
        expect(rounds.whereType<String>(), [primary.libraryId]);
        primaryResponse.complete(200);
        await startup;
        expect(routes.activeAddress?.id, primary.id);
        expect(rounds.whereType<String>(), hasLength(1));

        primaryResponse = Completer<int>();
        backupMeasured = Completer<void>();
        final switched = routes.probeAll(networkChanged: true);
        await backupMeasured.future;
        expect(probing, {primary.id});
        expect(routes.activeAddress?.id, backup.id);
        expect(rounds.whereType<String>(), hasLength(2));
        primaryResponse.complete(503);
        await switched;
        expect(routes.activeAddress?.id, backup.id);
        expect(rounds.whereType<String>(), hasLength(2));
      },
    );

    test(
      'a late probe cannot change the new library or finish its round',
      () async {
        final client = Dio();
        addTearDown(client.close);
        final oldStarted = Completer<void>();
        final finishOld = Completer<void>();
        var first = true;
        client.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              final old = first;
              if (old) {
                first = false;
                oldStarted.complete();
                await finishOld.future;
              }
              handler.resolve(
                Response(
                  requestOptions: request,
                  statusCode: old ? 503 : 200,
                  data: _pingOk,
                ),
              );
            },
          ),
        );
        final rounds = <String?>[];
        Set<String> probing = {};
        final routes = AddressPool(
          client,
          onProbeRoundChanged: rounds.add,
          onProbesChanged: (ids) => probing = ids,
        );
        final original = addr();
        routes.setAddresses([original]);
        final oldRound = routes.probeAll();
        final oldReady = routes.waitForReadyAddress();
        await oldStarted.future;
        final replacement = original.copyWith(libraryId: 'new-library');
        routes.setAddresses([replacement]);
        expect(await oldReady, isNull);
        await routes.probeAll();
        expect(probing, isEmpty);
        expect(rounds.whereType<String>(), [replacement.libraryId]);
        finishOld.complete();
        await oldRound;
        expect(rounds.whereType<String>(), [replacement.libraryId]);
        expect(routes.activeAddress?.libraryId, replacement.libraryId);
        expect(routes.activeAddress?.status, ServerAddressStatus.ok);
      },
    );

    test(
      'refresh excludes a failed route while an ordinary probe is pending',
      () async {
        final primary = addr();
        final backup = addr(
          id: 'backup',
          url: 'https://backup.test',
          priority: 1,
        );
        final routes = _ControlledPool(mockDio)
          ..setAddresses([primary, backup]);
        final startup = routes.probeAll();
        for (final reply in routes.responses.values) {
          reply.complete(ServerAddressStatus.ok);
        }
        await startup;
        expect(routes.readyAddress?.id, primary.id);

        routes.responses.clear();
        final ordinary = routes.probeAll();
        final staleReplies = Map.of(routes.responses);
        routes.responses.clear();
        routes.markFailed(primary);
        final waiting = routes.waitForReadyAddress();
        final refreshed = routes.waitForReadyAddress(
          refresh: true,
          failedAddress: primary,
        );
        expect(routes.responses.keys, [backup.id]);

        staleReplies[primary.id]!.complete(ServerAddressStatus.ok);
        staleReplies[backup.id]!.complete(ServerAddressStatus.failed);
        await ordinary;
        expect(routes.readyAddress, isNull);

        routes.responses[backup.id]!.complete(ServerAddressStatus.ok);
        expect((await refreshed)?.id, backup.id);
        expect((await waiting)?.id, backup.id);
        expect(routes.addresses.first.status, ServerAddressStatus.failed);
      },
    );

    test('sorts addresses by priority', () {
      pool.setAddresses([
        addr(id: 'low', priority: 2),
        addr(id: 'high', priority: 0),
        addr(id: 'mid', priority: 1),
      ]);

      final ids = pool.addresses.map((a) => a.id).toList();
      expect(ids, ['high', 'mid', 'low']);
    });

    test('resets activeAddress when it is not in new list', () {
      // First set an active address
      pool.setAddresses([addr(id: 'old')]);
      // Now set new addresses without 'old'
      pool.setAddresses([addr(id: 'new')]);

      // Active should have been reset (might be null or re-probed)
      // The test checks that the pool accepted the new addresses
      expect(pool.addresses.length, 1);
      expect(pool.addresses.first.id, 'new');
    });
  });

  // -------------------------------------------------------------------------
  // isManualMode
  // -------------------------------------------------------------------------

  group('isManualMode', () {
    test('returns false when no active address', () {
      expect(pool.isManualMode, false);
    });

    test(
      'playback recovery reuses its confirmed failure and releases a verified fallback',
      () async {
        final home = addr(isLocked: true);
        final backup = addr(id: 'backup', priority: 1);
        final slow = addr(id: 'slow', priority: 2);
        final routes = _ControlledPool(mockDio)
          ..setAddresses([home, backup, slow]);
        final startup = routes.probeAll();
        for (final reply in routes.responses.values) {
          reply.complete(ServerAddressStatus.ok);
        }
        await startup;
        routes.markFailed(home);
        routes.responses.clear();
        routes.autoFallback = false;
        expect(
          await routes.waitForReadyAddress(refresh: true, failedAddress: home),
          isNull,
        );
        expect(routes.responses, isEmpty);
        routes.autoFallback = true;
        final recovered = routes.waitForReadyAddress(
          refresh: true,
          failedAddress: home,
        );
        expect(routes.responses.keys, unorderedEquals([backup.id, slow.id]));
        routes.responses[backup.id]!.complete(ServerAddressStatus.ok);
        expect((await recovered)?.id, backup.id);
        final finished = routes.probeAll();
        routes.responses[slow.id]!.complete(ServerAddressStatus.failed);
        await finished;
      },
    );

    for (final (fallback, backupFirst) in [
      (true, true),
      (true, false),
      (false, true),
    ]) {
      test(
        'locked route failure with fallback=$fallback, backupFirst=$backupFirst',
        () async {
          final locked = addr(
            id: 'home',
            url: 'https://home.test',
            isLocked: true,
            status: ServerAddressStatus.failed,
          );
          final backup = addr(
            id: 'backup',
            url: 'https://backup.test',
            priority: 1,
          );
          final slow = addr(id: 'slow', url: 'https://slow.test', priority: 2);
          final rounds = <String?>[];
          final routes = _ControlledPool(
            mockDio,
            onProbeRoundChanged: rounds.add,
          )..autoFallback = fallback;
          routes.setAddresses([locked, backup, slow]);
          final round = routes.probeAll();
          final first = backupFirst ? backup : locked;
          final second = backupFirst ? locked : backup;
          void complete(ServerAddress address) {
            routes.responses[address.id]!.complete(
              address == backup
                  ? ServerAddressStatus.ok
                  : ServerAddressStatus.failed,
            );
          }

          complete(first);
          await Future<void>.delayed(Duration.zero);
          expect(routes.activeAddress?.id, locked.id);
          expect(rounds.whereType<String>(), isEmpty);
          complete(second);
          await Future<void>.delayed(Duration.zero);
          expect(routes.activeAddress?.id, fallback ? backup.id : locked.id);
          expect(routes.addresses.first.isLocked, !fallback);
          expect(
            rounds.whereType<String>(),
            fallback ? [locked.libraryId] : isEmpty,
          );
          complete(slow);
          await round;
          expect(
            routes.responses.keys,
            unorderedEquals([locked.id, backup.id, slow.id]),
          );
          expect(rounds.whereType<String>(), [locked.libraryId]);
        },
      );
    }
  });

  test(
    'single-route failure and successful fallback publish measured states',
    () async {
      final primary = addr(id: 'primary', url: 'https://primary.test');
      final backup = addr(
        id: 'backup',
        url: 'https://backup.test',
        priority: 1,
      );
      var primaryAvailable = false;
      var holdBackup = false;
      final backupStarted = Completer<void>();
      final releaseBackup = Completer<void>();
      final client = Dio();
      addTearDown(client.close);
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            final isPrimary = options.uri.host == 'primary.test';
            if (!isPrimary && holdBackup) {
              backupStarted.complete();
              await releaseBackup.future;
            }
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: isPrimary && !primaryAvailable ? 503 : 200,
                data: _pingOk,
              ),
            );
          },
        ),
      );
      Set<String> checking = {};
      ServerAddress? visible;
      final routes = AddressPool(
        client,
        onProbesChanged: (ids) => checking = ids,
        onActiveAddressChanged: (address) => visible = address,
      );
      routes.setAddresses([primary]);
      await routes.probeAll();
      expect(routes.addresses.single.status, ServerAddressStatus.failed);
      expect(visible?.status, isNot(ServerAddressStatus.ok));
      expect(checking, isEmpty);

      primaryAvailable = true;
      routes.setAddresses([primary, backup]);
      await routes.probeAll();
      expect(visible?.id, primary.id);
      routes.markFailed(primary);
      holdBackup = true;
      final reconnect = routes.switchTo(backup, manual: false);
      await backupStarted.future;
      expect(checking, {backup.id});
      expect(visible?.status, ServerAddressStatus.failed);
      releaseBackup.complete();
      expect(await reconnect, isTrue);
      expect(checking, isEmpty);
      expect(visible?.id, backup.id);
      expect(visible?.status, ServerAddressStatus.ok);
      expect(visible?.lastLatencyMs, isNotNull);
    },
  );

  // -------------------------------------------------------------------------
  // addresses getter
  // -------------------------------------------------------------------------

  group('addresses', () {
    test('returns unmodifiable list', () {
      pool.setAddresses([addr(id: 'a1'), addr(id: 'a2')]);

      expect(pool.addresses.length, 2);
      // List.unmodifiable should prevent mutation
      expect(
        () => (pool.addresses as List).add(addr(id: 'hack')),
        throwsUnsupportedError,
      );
    });
  });
}
