import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/network_error_notifier.dart';
import '../../providers/server_availability_provider.dart';
import 'echo_network_status_bar.dart';

final networkBannerProvider =
    StateNotifierProvider.autoDispose<
      NetworkBannerController,
      EchoNetworkStatus
    >((ref) {
      final banner = NetworkBannerController();
      ref.listen(serverAvailabilityProvider, (previous, next) {
        if (previous != null &&
            (previous.libraryId != next.libraryId ||
                (previous.status != next.status &&
                    next.status == ServerAvailability.healthy))) {
          NetworkErrorNotifier.clearPassive();
        }
        banner.update(next);
      }, fireImmediately: true);
      return banner;
    });

class NetworkBannerController extends StateNotifier<EchoNetworkStatus> {
  NetworkBannerController() : super(EchoNetworkStatus.online);

  Timer? _enterFault;
  Timer? _hideRecovery;
  String? _libraryId;
  bool _presentedFault = false;
  ServerAvailability? _dismissedFault;
  EchoNetworkStatus _pendingFault = EchoNetworkStatus.unreachable;

  void update(LibraryAvailability availability) {
    if (availability.libraryId != _libraryId) {
      _libraryId = availability.libraryId;
      _cancelTimers();
      _presentedFault = false;
      _dismissedFault = null;
      state = EchoNetworkStatus.online;
    }
    final status = availability.status;
    switch (status) {
      case ServerAvailability.initial:
        _cancelTimers();
        state = EchoNetworkStatus.online;
      case ServerAvailability.healthy:
        _enterFault?.cancel();
        _enterFault = null;
        _dismissedFault = null;
        if (_presentedFault) {
          _presentedFault = false;
          state = EchoNetworkStatus.restored;
          _hideRecovery = Timer(const Duration(seconds: 2), () {
            state = EchoNetworkStatus.online;
          });
        }
      case ServerAvailability.offline:
        _cancelTimers();
        if (_dismissedFault == ServerAvailability.offline) return;
        _dismissedFault = null;
        _presentedFault = true;
        state = EchoNetworkStatus.offline;
      case ServerAvailability.reconnecting:
      case ServerAvailability.unreachable:
        _hideRecovery?.cancel();
        if (state == EchoNetworkStatus.restored) {
          state = EchoNetworkStatus.online;
        }
        // Polling a failed server is still the same dismissed outage.
        if (_dismissedFault == ServerAvailability.unreachable) return;
        _dismissedFault = null;
        _pendingFault = status == ServerAvailability.reconnecting
            ? EchoNetworkStatus.reconnecting
            : EchoNetworkStatus.unreachable;
        if (_presentedFault) {
          state = _pendingFault;
        } else {
          _enterFault ??= Timer(const Duration(milliseconds: 1200), () {
            _enterFault = null;
            _presentedFault = true;
            state = _pendingFault;
          });
        }
    }
  }

  void dismiss() {
    if (state == EchoNetworkStatus.online) return;
    _dismissedFault = switch (state) {
      EchoNetworkStatus.offline => ServerAvailability.offline,
      EchoNetworkStatus.unreachable ||
      EchoNetworkStatus.reconnecting => ServerAvailability.unreachable,
      _ => null,
    };
    _cancelTimers();
    _presentedFault = false;
    state = EchoNetworkStatus.online;
  }

  void _cancelTimers() {
    _enterFault?.cancel();
    _enterFault = null;
    _hideRecovery?.cancel();
    _hideRecovery = null;
  }

  @override
  void dispose() {
    _cancelTimers();
    super.dispose();
  }
}
