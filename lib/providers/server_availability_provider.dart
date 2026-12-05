import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/network/connectivity_monitor.dart';
import '../data/models/server_address.dart';
import 'api_provider.dart';
import 'audio_quality_provider.dart';
import 'library_provider.dart';

enum ServerAvailability { initial, offline, reconnecting, unreachable, healthy }

typedef LibraryAvailability = ({String? libraryId, ServerAvailability status});

final serverAvailabilityProvider =
    NotifierProvider<ServerAvailabilityNotifier, LibraryAvailability>(
      ServerAvailabilityNotifier.new,
    );

class ServerAvailabilityNotifier extends Notifier<LibraryAvailability> {
  String? _libraryId;
  NetworkType? _previousNetwork;
  int? _previousRound;
  bool _needsNetworkProbe = false;
  int? _roundBeforeNetworkChange;

  @override
  bool updateShouldNotify(
    LibraryAvailability previous,
    LibraryAvailability next,
  ) => previous != next;

  @override
  LibraryAvailability build() {
    ref.watch(activeLibrarySynchronizerProvider);
    ref.watch(networkManagerProvider);
    final library = ref.watch(activeLibraryProvider);
    final network = ref.watch(currentNetworkTypeProvider).valueOrNull;
    final completed = ref.watch(completedAddressProbeProvider);
    final round = completed?.libraryId == library?.id ? completed?.round : null;

    if (library?.id != _libraryId) {
      _libraryId = library?.id;
      _previousNetwork = null;
      _needsNetworkProbe = false;
    }
    if (network == NetworkType.none) {
      _needsNetworkProbe = true;
      _roundBeforeNetworkChange = round;
    } else if (_previousNetwork != null &&
        _previousNetwork != NetworkType.none &&
        network != null &&
        _previousNetwork != network) {
      _needsNetworkProbe = true;
      _roundBeforeNetworkChange = _previousRound;
    }
    _previousNetwork = network;
    _previousRound = round;

    LibraryAvailability result(ServerAvailability status) =>
        (libraryId: library?.id, status: status);
    if (library == null || network == null) {
      return result(ServerAvailability.initial);
    }
    if (network == NetworkType.none) return result(ServerAvailability.offline);
    if (library.addresses.isEmpty) {
      return result(ServerAvailability.unreachable);
    }
    // A saved route (including a manually locked one) is not a startup probe.
    if (round == null) return result(ServerAvailability.initial);

    final active = ref.watch(activeAddressProvider);
    final validActive =
        active != null &&
        active.libraryId == library.id &&
        library.addresses.any((a) => a.id == active.id && a.url == active.url);
    // A cached OK route is insufficient after a network change. The pool
    // publishes the new round as soon as it verifies the active route.
    final awaitingNetworkProbe =
        _needsNetworkProbe && _roundBeforeNetworkChange == round;
    if (!awaitingNetworkProbe) {
      _needsNetworkProbe = false;
      if (validActive && active.status == ServerAddressStatus.ok) {
        return result(ServerAvailability.healthy);
      }
    }
    final probes = ref.watch(probingAddressIdsProvider);
    final allowFallback = ref.watch(autoFallbackProvider);
    final probing = validActive && active.isLocked && !allowFallback
        ? probes.contains(active.id)
        : library.addresses.any((a) => probes.contains(a.id));

    if (probing) return result(ServerAvailability.reconnecting);
    return result(
      awaitingNetworkProbe
          ? ServerAvailability.initial
          : ServerAvailability.unreachable,
    );
  }
}
