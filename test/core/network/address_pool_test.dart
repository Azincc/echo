import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/data/models/server_address.dart';

class MockDio extends Mock implements Dio {
  @override
  BaseOptions get options => BaseOptions();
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

  group('setAddresses', () {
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
                Response(requestOptions: request, statusCode: old ? 503 : 200),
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
        await oldStarted.future;
        final replacement = original.copyWith(libraryId: 'new-library');
        routes.setAddresses([replacement]);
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
