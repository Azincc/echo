import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/providers/api_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _route = ServerAddress(
  id: 'lan',
  libraryId: 'home',
  label: 'Home',
  url: 'https://home.test',
  priority: 0,
);

class _Pool extends Fake implements AddressPool {
  @override
  ServerAddress? activeAddress;

  @override
  List<ServerAddress> get addresses => [activeAddress ?? _route];

  @override
  Future<ServerAddress?> waitForReadyAddress({
    bool refresh = false,
    ServerAddress? failedAddress,
  }) async => activeAddress;
}

void main() {
  test(
    'a failed startup lookup can resolve after the library route recovers',
    () async {
      final pool = _Pool();
      final container = ProviderContainer(
        overrides: [
          addressPoolProvider.overrideWithValue(pool),
          activeLibrarySynchronizerProvider.overrideWith((_) {}),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(ensureActiveAddressProvider.future),
        throwsStateError,
      );
      expect(container.read(ensureActiveAddressProvider).hasError, isTrue);

      final healthy = _route.copyWith(status: ServerAddressStatus.ok);
      pool.activeAddress = healthy;
      // A user retries on a later frame while connectivity stays unchanged.
      await container.pump();
      expect(await container.read(ensureActiveAddressProvider.future), healthy);
    },
  );
}
