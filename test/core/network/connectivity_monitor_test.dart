import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:flutter_test/flutter_test.dart';

const _route = ServerAddress(
  id: 'primary',
  libraryId: 'home',
  label: 'Primary',
  url: 'https://primary.test',
  priority: 0,
  status: ServerAddressStatus.ok,
);

class _AddressPool extends Fake implements AddressPool {
  final probes = <bool>[];
  @override
  ServerAddress? activeAddress = _route;
  @override
  List<ServerAddress> get addresses => [_route];
  @override
  bool isProbingAll = false;

  @override
  Future<ServerAddress?> probeAll({bool networkChanged = false}) async {
    probes.add(networkChanged);
    return null;
  }
}

class _Connectivity extends Fake implements Connectivity {
  final events = StreamController<List<ConnectivityResult>>.broadcast(
    sync: true,
  );
  final initial = Completer<List<ConnectivityResult>>();

  @override
  Future<List<ConnectivityResult>> checkConnectivity() => initial.future;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => events.stream;
}

void main() {
  testWidgets('only confirmed offline or a new bearer changes connectivity', (
    tester,
  ) async {
    final platform = _Connectivity();
    final pool = _AddressPool();
    final monitor = ConnectivityMonitor(pool, connectivity: platform);
    final types = <NetworkType>[];
    final subscription = monitor.networkTypeStream.listen(types.add);
    addTearDown(() async {
      await subscription.cancel();
      await platform.events.close();
    });
    monitor.start();
    platform.events.add([ConnectivityResult.wifi]);
    platform.initial.complete([ConnectivityResult.mobile]);
    platform.events.add([ConnectivityResult.wifi, ConnectivityResult.vpn]);
    platform.events.add([ConnectivityResult.vpn]);
    platform.events.add([ConnectivityResult.none]);
    await tester.pump(const Duration(seconds: 1));
    platform.events.add([ConnectivityResult.wifi]);
    await tester.pump(const Duration(seconds: 1));
    expect(types, [NetworkType.wifi]);
    expect(pool.probes, isEmpty);

    platform.events.add([ConnectivityResult.none]);
    await tester.pump(const Duration(milliseconds: 1499));
    expect(monitor.observedNetworkType, NetworkType.wifi);
    await tester.pump(const Duration(milliseconds: 1));
    expect(monitor.observedNetworkType, NetworkType.none);
    platform.events.add([ConnectivityResult.mobile]);
    platform.events.add([ConnectivityResult.vpn]);
    platform.events.add([ConnectivityResult.wifi]);
    await tester.pump();
    expect(types, [
      NetworkType.wifi,
      NetworkType.none,
      NetworkType.mobile,
      NetworkType.wifi,
    ]);
    expect(pool.probes, [true, true]);
    monitor.stop();
  });

  testWidgets('a transient offline startup invalidates its failed probe', (
    tester,
  ) async {
    final platform = _Connectivity();
    final pool = _AddressPool()
      ..activeAddress = _route.copyWith(status: ServerAddressStatus.failed);
    final monitor = ConnectivityMonitor(pool, connectivity: platform)..start();
    platform.initial.complete([ConnectivityResult.none]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(monitor.observedNetworkType, isNull);
    platform.events.add([ConnectivityResult.wifi]);
    expect(monitor.observedNetworkType, NetworkType.wifi);
    expect(pool.probes, [true]);
    monitor.stop();
    await platform.events.close();
  });

  testWidgets('same-bearer recovery hints retry failed routes and coalesce', (
    tester,
  ) async {
    final platform = _Connectivity();
    final pool = _AddressPool();
    final monitor = ConnectivityMonitor(pool, connectivity: platform)..start();
    platform.initial.complete([ConnectivityResult.wifi]);
    await tester.pump();
    pool.activeAddress = _route.copyWith(status: ServerAddressStatus.failed);
    platform.events.add([ConnectivityResult.wifi, ConnectivityResult.vpn]);
    platform.events.add([ConnectivityResult.vpn, ConnectivityResult.wifi]);
    platform.events.add([ConnectivityResult.wifi]);
    platform.events.add([ConnectivityResult.wifi, ConnectivityResult.vpn]);
    expect(pool.probes, [true]);
    await tester.pump(const Duration(seconds: 5));
    expect(pool.probes, [true, true]);
    pool.activeAddress = _route;
    platform.events.add([ConnectivityResult.wifi]);
    await tester.pump(const Duration(seconds: 5));
    expect(pool.probes, [true, true]);

    pool.activeAddress = null;
    platform.events.add([ConnectivityResult.none]);
    await tester.pump(const Duration(milliseconds: 400));
    platform.events.add([ConnectivityResult.wifi]);
    expect(monitor.observedNetworkType, NetworkType.wifi);
    expect(pool.probes, [true, true, true]);
    monitor.stop();
    await platform.events.close();
  });
}
