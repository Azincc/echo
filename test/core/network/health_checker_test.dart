import 'package:dio/dio.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/health_checker.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:flutter_test/flutter_test.dart';

class _PingClient extends Fake implements Dio {
  final failures = <String>{};
  final probes = <String>[];

  @override
  Future<Response<T>> get<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
  }) async {
    final host = Uri.parse(path).host;
    probes.add(host);
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      statusCode: failures.contains(host) ? 503 : 200,
      data: '{"subsonic-response":{"status":"ok","version":"1.16.1"}}' as T,
    );
  }
}

const _primary = ServerAddress(
  id: 'primary',
  libraryId: 'music',
  label: 'Primary',
  url: 'https://primary.test',
  priority: 0,
);

void main() {
  test('a network change restarts the backoff for failed routes', () async {
    var now = DateTime.utc(2026);
    final dio = _PingClient()..failures.add('primary.test');
    final pool = AddressPool(dio, now: () => now)..setAddresses([_primary]);
    await pool.probeAll();
    for (final delay in [1, 5]) {
      now = now.add(Duration(minutes: delay));
      await pool.probeAll();
    }
    now = now.add(const Duration(minutes: 7));
    expect(pool.isProbeDue(_primary), isFalse);

    await pool.probeAll(networkChanged: true);
    now = now.add(const Duration(seconds: 59));
    expect(pool.isProbeDue(_primary), isFalse);
    now = now.add(const Duration(seconds: 1));
    expect(pool.isProbeDue(_primary), isTrue);
  });

  testWidgets('traffic defers idle probes and interrupts consecutive misses', (
    tester,
  ) async {
    final dio = _PingClient();
    final pool = AddressPool(dio, now: tester.binding.clock.now)
      ..setAddresses([_primary]);
    await pool.probeAll();
    final checker = HealthChecker(pool, now: tester.binding.clock.now)..start();
    try {
      dio.probes.clear();
      dio.failures.add('primary.test');
      await tester.pump(const Duration(seconds: 50));
      checker.recordRequestSuccess();
      await tester.pump(const Duration(seconds: 50));
      expect(dio.probes, isEmpty);
      await tester.pump(const Duration(seconds: 10));
      expect(dio.probes, hasLength(1));
      expect(pool.activeAddress?.status, ServerAddressStatus.ok);
      checker.recordRequestSuccess();
      await tester.pump(const Duration(minutes: 1));
      expect(pool.activeAddress?.status, ServerAddressStatus.ok);
      await tester.pump(const Duration(minutes: 1));
      expect(pool.activeAddress?.status, ServerAddressStatus.failed);
      checker.stop();
      dio.failures.clear();
      await tester.pump(const Duration(minutes: 10));
      expect(dio.probes, hasLength(3));
      checker.start();
      await tester.pump(Duration.zero);
      expect(pool.activeAddress?.status, ServerAddressStatus.ok);
    } finally {
      checker.stop();
    }
  });

  testWidgets(
    'startup backoff lets the next preferred route recover on the first tick',
    (tester) async {
      final dio = _PingClient()..failures.addAll(['primary.test', 'lan.test']);
      final lan = _primary.copyWith(
        id: 'lan',
        url: 'https://lan.test',
        priority: 1,
      );
      final backup = _primary.copyWith(
        id: 'backup',
        url: 'https://backup.test',
        priority: 2,
      );
      final pool = AddressPool(dio, now: tester.binding.clock.now)
        ..setAddresses([_primary, lan, backup]);
      await pool.probeAll();
      expect(pool.activeAddress?.id, 'backup');
      final checker = HealthChecker(pool, now: tester.binding.clock.now)
        ..start();
      try {
        dio.probes.clear();
        dio.failures.remove('lan.test');
        await tester.pump(const Duration(minutes: 1));
        expect(dio.probes, ['backup.test', 'primary.test', 'lan.test']);
        expect(pool.activeAddress?.id, 'lan');

        // The full startup scan is the first miss, so the next attempts
        // are due at minutes 1, 6 and 21.
        await tester.pump(const Duration(minutes: 4));
        expect(
          dio.probes.where((host) => host == 'primary.test'),
          hasLength(1),
        );
        await tester.pump(const Duration(minutes: 1));
        expect(
          dio.probes.where((host) => host == 'primary.test'),
          hasLength(2),
        );
        dio.failures.clear();
        await tester.pump(const Duration(minutes: 14));
        expect(pool.activeAddress?.id, 'lan');
        expect(
          dio.probes.where((host) => host == 'primary.test'),
          hasLength(2),
        );
        await tester.pump(const Duration(minutes: 1));
        expect(pool.activeAddress?.id, 'primary');
        expect(
          dio.probes.where((host) => host == 'primary.test'),
          hasLength(3),
        );
      } finally {
        checker.stop();
      }
    },
  );

  testWidgets('loss of the last route retries earlier failed candidates', (
    tester,
  ) async {
    final dio = _PingClient()..failures.addAll(['primary.test', 'lan.test']);
    final lan = _primary.copyWith(
      id: 'lan',
      url: 'https://lan.test',
      priority: 1,
    );
    final public = _primary.copyWith(
      id: 'public',
      url: 'https://public.test',
      priority: 2,
    );
    final pool = AddressPool(dio, now: tester.binding.clock.now)
      ..setAddresses([_primary, lan, public]);
    await pool.probeAll();
    final checker = HealthChecker(pool, now: tester.binding.clock.now)..start();
    try {
      await tester.pump(const Duration(minutes: 2));
      expect(pool.activeAddress?.id, 'public');
      dio.failures
        ..add('public.test')
        ..remove('lan.test');
      dio.probes.clear();
      await tester.pump(const Duration(minutes: 1));
      expect(pool.activeAddress?.id, 'public');
      await tester.pump(const Duration(minutes: 1));
      expect(pool.activeAddress?.id, 'lan');
      expect(dio.probes, [
        'public.test',
        'public.test',
        'primary.test',
        'lan.test',
      ]);
    } finally {
      checker.stop();
    }
  });
}
