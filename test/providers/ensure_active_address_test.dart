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

      final ensureAddress = container.read(ensureActiveAddressProvider);
      await expectLater(ensureAddress(), throwsStateError);

      final healthy = _route.copyWith(status: ServerAddressStatus.ok);
      pool.activeAddress = healthy;
      expect(await ensureAddress(), healthy);
    },
  );
}
