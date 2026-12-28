import 'dart:async';

import 'package:dio/dio.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/providers/player/playback_connection_error.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';

const _primary = ServerAddress(
  id: 'home',
  libraryId: 'music',
  label: 'Home',
  url: 'https://home.test',
  priority: 0,
);
final _backup = _primary.copyWith(
  id: 'away',
  url: 'https://away.test',
  priority: 1,
);

class _Pool extends AddressPool {
  _Pool() : super(Dio());

  final probes = <String>[];
  final down = <String>{};

  @override
  Future<ServerAddress> probeAddress(ServerAddress address) async {
    probes.add(address.id);
    return address.copyWith(
      status: down.contains(address.id)
          ? ServerAddressStatus.failed
          : ServerAddressStatus.ok,
    );
  }
}

void main() {
  test('only transport errors trigger music-server route checks', () {
    final request = RequestOptions(path: '/rest/stream');
    final missingSong = DioException.badResponse(
      statusCode: 404,
      requestOptions: request,
      response: Response(requestOptions: request, statusCode: 404),
    );
    expect(isPlaybackConnectionError(missingSong), isFalse);
    expect(
      isPlaybackConnectionError(PlayerException(0, 'Source error')),
      isFalse,
    );
    expect(
      isPlaybackConnectionError(PlayerException(1, 'Decoder error')),
      isFalse,
    );
    expect(
      isPlaybackConnectionError(PlayerInterruptedException('Replaced')),
      isFalse,
    );
    expect(
      isPlaybackConnectionError(PlayerException(-1009, 'Offline')),
      isTrue,
    );
    expect(
      isPlaybackConnectionError(PlatformException(code: 'networkError')),
      isTrue,
    );
    expect(isPlaybackConnectionError(PlayerException(9999999, '网络错误')), isTrue);
    expect(
      isPlaybackConnectionError(
        PlayerException(1, 'Failed to resolve hostname'),
      ),
      isTrue,
    );
    expect(
      isPlaybackConnectionError(
        DioException.connectionError(
          requestOptions: request,
          reason: 'Connection refused',
        ),
      ),
      isTrue,
    );
  });

  group('same source route recovery', () {
    late _Pool pool;
    late bool current;
    late bool offline;

    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      pool = _Pool();
      current = true;
      offline = false;
    });
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<void> configure(List<ServerAddress> addresses) async {
      pool.setAddresses(addresses);
      await pool.probeAll();
      pool.probes.clear();
    }

    Future<bool> load(Future<bool> Function(ServerAddress) source) =>
        loadWithPlaybackRouteRecovery(
          pool: pool,
          route: pool.readyAddress!,
          isCurrent: () => current,
          isOffline: () => offline,
          load: source,
        );
    final sourceError = PlayerException(0, 'Source error');

    test(
      'Android tests the failing route once, then reloads the same source on backup',
      () async {
        await configure([_primary, _backup]);
        pool.down.add(_primary.id);
        final loaded = <String>[];
        expect(
          await load((address) async {
            loaded.add(address.id);
            if (address.id == _primary.id) throw sourceError;
            return true;
          }),
          isTrue,
        );
        expect(loaded, [_primary.id, _backup.id]);
        expect(pool.probes, [_primary.id, _backup.id]);
      },
    );

    test(
      'a reachable route preserves the Android media error without checking backups',
      () async {
        await configure([_primary, _backup]);
        await expectLater(
          load((_) async => throw sourceError),
          throwsA(same(sourceError)),
        );
        expect(pool.probes, [_primary.id]);
      },
    );

    test(
      'failed locked route honors manual mode, offline skips probes',
      () async {
        pool.autoFallback = false;
        await configure([_primary.copyWith(isLocked: true), _backup]);
        offline = true;
        await expectLater(
          load((_) async => throw sourceError),
          throwsA(isA<PlaybackRouteUnavailable>()),
        );
        expect(pool.probes, isEmpty);
        offline = false;
        pool.down.add(_primary.id);
        await expectLater(
          load((_) async => throw sourceError),
          throwsA(isA<PlaybackRouteUnavailable>()),
        );
        expect(pool.probes, [_primary.id]);
      },
    );

    test(
      'only a direct load timeout switches away from a healthy ping',
      () async {
        await configure([_primary, _backup]);
        const timeout = Duration(seconds: 12);
        final stalledProxy = PlaybackLoadTimeout(timeout, canBypassProxy: true);
        await expectLater(
          load((_) async => throw stalledProxy),
          throwsA(same(stalledProxy)),
        );
        expect(pool.probes, isEmpty);

        final loaded = <String>[];
        expect(
          await load((address) async {
            loaded.add(address.id);
            if (address.id == _primary.id) {
              throw PlaybackLoadTimeout(timeout, canBypassProxy: false);
            }
            return true;
          }),
          isTrue,
        );
        expect(loaded, [_primary.id, _backup.id]);
        expect(pool.probes, [_backup.id]);
        expect(pool.readyAddress?.id, _backup.id);
      },
    );

    test(
      'a transport timeout on a healthy single route retries once',
      () async {
        await configure([_primary]);
        var attempts = 0;
        expect(
          await load((_) async {
            if (++attempts == 1) throw TimeoutException('network');
            return true;
          }),
          isTrue,
        );
        expect(attempts, 2);
        attempts = 0;
        await expectLater(
          load((_) async {
            attempts++;
            throw TimeoutException('network');
          }),
          throwsA(isA<PlaybackRouteUnavailable>()),
        );
        expect(attempts, 2);
      },
    );

    test(
      'an already switched route is reused; its own decode failure survives',
      () async {
        await configure([_primary, _backup]);
        final decodeError = PlayerException(1, 'Decoder error');
        final loaded = <String>[];
        await expectLater(
          load((address) async {
            loaded.add(address.id);
            if (address.id == _primary.id) {
              await pool.setManualMode(_backup);
              pool.probes.clear();
              throw sourceError;
            }
            throw decodeError;
          }),
          throwsA(same(decodeError)),
        );
        expect(loaded, [_primary.id, _backup.id]);
        expect(pool.probes, isEmpty);
      },
    );

    test(
      'late stream failures from a replaced song or library do not trigger recovery',
      () async {
        await configure([_primary]);
        expect(
          await load((_) async {
            current = false;
            throw sourceError;
          }),
          isFalse,
        );
        expect(pool.probes, isEmpty);
        current = true;
        expect(
          await load((_) async {
            await configure([_primary.copyWith(libraryId: 'next')]);
            throw sourceError;
          }),
          isFalse,
        );
        expect(pool.probes, isEmpty);
      },
    );
  });
}
