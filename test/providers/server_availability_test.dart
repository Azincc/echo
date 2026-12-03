import 'dart:async';

import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/data/models/music_library.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:echoes/providers/audio_quality_provider.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:echoes/providers/server_availability_provider.dart';
import 'package:echoes/widgets/echo_app_shell/echo_network_status_bar.dart';
import 'package:echoes/widgets/echo_app_shell/network_banner_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _primary = ServerAddress(
  id: 'primary',
  libraryId: 'home',
  label: 'Primary',
  url: 'https://primary.test',
  priority: 0,
);
final _backup = _primary.copyWith(
  id: 'backup',
  url: 'https://backup.test',
  priority: 1,
);
const _debounce = Duration(milliseconds: 1200);

void main() {
  final selected = StateProvider<MusicLibrary?>((_) => null);
  late ProviderContainer container;
  late StreamController<NetworkType> network;
  late List<EchoNetworkStatus> notices;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    network = StreamController<NetworkType>.broadcast(sync: true);
    notices = [];
    container = ProviderContainer(
      overrides: [
        networkManagerProvider.overrideWith((_) {}),
        activeLibrarySynchronizerProvider.overrideWith((_) {}),
        currentNetworkTypeProvider.overrideWith((_) => network.stream),
        activeLibraryProvider.overrideWith((ref) => ref.watch(selected)),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await network.close();
  });

  void observe() {
    container.listen(currentNetworkTypeProvider, (_, _) {});
    container.listen(
      networkBannerProvider,
      (_, next) => notices.add(next),
      fireImmediately: true,
    );
  }

  void select(String id, {bool locked = false}) {
    container.read(selected.notifier).state = MusicLibrary(
      id: id,
      name: id,
      addresses: [
        _primary.copyWith(libraryId: id, isLocked: locked),
        _backup.copyWith(libraryId: id),
      ],
      createdAt: DateTime(2025),
      updatedAt: DateTime(2025),
    );
  }

  void active(ServerAddress? address) =>
      container.read(activeAddressProvider.notifier).state = address;
  void probing(Set<String> ids) =>
      container.read(probingAddressIdsProvider.notifier).state = ids;
  void complete(String libraryId, int round) =>
      container.read(completedAddressProbeProvider.notifier).state = (
        libraryId: libraryId,
        round: round,
      );
  ServerAvailability availability() =>
      container.read(serverAvailabilityProvider).status;
  EchoNetworkStatus banner() => container.read(networkBannerProvider);
  Future<void> startHealthy(WidgetTester tester, {bool locked = false}) async {
    observe();
    select('home', locked: locked);
    network.add(NetworkType.wifi);
    active(_primary.copyWith(isLocked: locked, status: ServerAddressStatus.ok));
    complete('home', 1);
    await tester.pump();
    expect(availability(), ServerAvailability.healthy);
  }

  testWidgets(
    'no library, initial probes and stale results after a library switch stay quiet',
    (tester) async {
      observe();
      expect(availability(), ServerAvailability.initial);
      network.add(NetworkType.none);
      await tester.pump();
      expect(availability(), ServerAvailability.initial);
      network.add(NetworkType.wifi);
      await tester.pump(_debounce);
      expect(availability(), ServerAvailability.initial);
      select('home');
      active(_primary.copyWith(status: ServerAddressStatus.ok));
      probing({_primary.id});
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(availability(), ServerAvailability.initial);
      expect(notices, [EchoNetworkStatus.online]);

      probing({});
      complete('home', 1);
      await tester.pump();
      expect(availability(), ServerAvailability.healthy);
      active(_primary.copyWith(status: ServerAddressStatus.failed));
      await tester.pump();
      await tester.pump(_debounce);
      expect(banner(), EchoNetworkStatus.unreachable);

      select('office');
      complete('home', 2);
      await tester.pump();
      await tester.pump(_debounce);
      expect(container.read(serverAvailabilityProvider).libraryId, 'office');
      expect(availability(), ServerAvailability.initial);
      expect(banner(), EchoNetworkStatus.online);
      expect(notices, isNot(contains(EchoNetworkStatus.restored)));
    },
  );

  testWidgets(
    'a locked route ignores probes for other routes when fallback is disabled',
    (tester) async {
      await startHealthy(tester, locked: true);
      container.read(autoFallbackProvider.notifier).setEnabled(false);
      active(
        _primary.copyWith(isLocked: true, status: ServerAddressStatus.failed),
      );
      probing({_backup.id});
      await tester.pump();
      expect(availability(), ServerAvailability.unreachable);
      await tester.pump(_debounce);
      expect(banner(), EchoNetworkStatus.unreachable);
      expect(notices, isNot(contains(EchoNetworkStatus.reconnecting)));
      probing({_primary.id});
      await tester.pump(Duration.zero);
      expect(availability(), ServerAvailability.reconnecting);
    },
  );

  testWidgets(
    'brief switching stays silent and sustained faults report two seconds of recovery',
    (tester) async {
      await startHealthy(tester);
      final failed = _primary.copyWith(status: ServerAddressStatus.failed);
      active(failed);
      probing({_backup.id});
      await tester.pump();
      expect(availability(), ServerAvailability.reconnecting);
      await tester.pump(const Duration(milliseconds: 1199));
      active(_backup.copyWith(status: ServerAddressStatus.ok));
      probing({});
      complete('home', 2);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(notices, [EchoNetworkStatus.online]);

      active(_backup.copyWith(status: ServerAddressStatus.failed));
      probing({_primary.id});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1199));
      expect(banner(), EchoNetworkStatus.online);
      await tester.pump(const Duration(milliseconds: 1));
      expect(banner(), EchoNetworkStatus.reconnecting);
      probing({});
      complete('home', 3);
      await tester.pump();
      expect(banner(), EchoNetworkStatus.unreachable);

      active(_primary.copyWith(status: ServerAddressStatus.ok));
      complete('home', 4);
      await tester.pump();
      expect(banner(), EchoNetworkStatus.restored);
      await tester.pump(const Duration(milliseconds: 1999));
      expect(banner(), EchoNetworkStatus.restored);
      await tester.pump(const Duration(milliseconds: 1));
      expect(banner(), EchoNetworkStatus.online);
    },
  );

  testWidgets(
    'dismissed offline notice re-arms only after a new successful probe round',
    (tester) async {
      await startHealthy(tester);
      network.add(NetworkType.none);
      await tester.pump();
      expect(availability(), ServerAvailability.offline);
      await tester.pump(_debounce);
      expect(banner(), EchoNetworkStatus.offline);
      container.read(networkBannerProvider.notifier).dismiss();
      expect(banner(), EchoNetworkStatus.online);
      network.add(NetworkType.wifi);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(availability(), isNot(ServerAvailability.healthy));
      expect(banner(), EchoNetworkStatus.online);
      network.add(NetworkType.none);
      await tester.pump();
      await tester.pump(_debounce);
      expect(banner(), EchoNetworkStatus.online);

      network.add(NetworkType.wifi);
      await tester.pump();
      complete('home', 2);
      await tester.pump();
      expect(availability(), ServerAvailability.healthy);
      network.add(NetworkType.none);
      await tester.pump();
      await tester.pump(_debounce);
      expect(banner(), EchoNetworkStatus.offline);
    },
  );
}
