import 'dart:async';

import 'package:dio/dio.dart';
import 'package:echoes/core/constants/api_constants.dart';
import 'package:echoes/core/network/address_pool.dart';
import 'package:echoes/core/network/connectivity_monitor.dart';
import 'package:echoes/core/network/fallback_interceptor.dart';
import 'package:echoes/core/network/health_checker.dart';
import 'package:echoes/core/utils/logger.dart';

import 'package:echoes/data/models/server_address.dart';
import 'package:echoes/data/sources/local_storage.dart';
import 'package:echoes/data/sources/subsonic_api_client.dart';
import 'package:echoes/providers/library_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// 1. Basic Dio Provider
final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: ApiConstants.connectTimeout,
      receiveTimeout: ApiConstants.receiveTimeout,
      responseType: ResponseType.json,
    ),
  );

  dio.interceptors.add(_ApiLogInterceptor());

  return dio;
});

class _ApiLogInterceptor extends LogInterceptor {
  _ApiLogInterceptor()
    : super(
        requestBody: true,
        responseBody: true,
        logPrint: (obj) => Logger.debug(obj.toString()),
      );

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final request = response.requestOptions;
    final params = request.queryParameters;
    if (request.path == ApiConstants.search3 &&
        params['query'] == '' &&
        params.containsKey('songOffset')) {
      Logger.debugWithTag(
        'API',
        'song catalog offset=${params['songOffset']} status=${response.statusCode}',
      );
      handler.next(response);
      return;
    }
    super.onResponse(response, handler);
  }
}

// State provider for UI to listen to active address changes
final activeAddressProvider = StateProvider<ServerAddress?>((ref) => null);
final probingAddressIdsProvider = StateProvider<Set<String>>((ref) => const {});
final completedAddressProbeProvider =
    StateProvider<({String libraryId, int round})?>((ref) => null);

/// Ensure an active address is ready before making network requests.
/// Waits briefly for startup synchronization to avoid transient false negatives.
final ensureActiveAddressProvider = FutureProvider<ServerAddress>((ref) async {
  // A failed startup lookup must be recomputed when a route becomes usable.
  final active = ref.watch(activeAddressProvider);
  if (active != null) return active;

  Logger.warnWithTag('API', 'no active address, probing before request');
  final pool = ref.read(addressPoolProvider);
  unawaited(pool.probeAll());

  final start = DateTime.now();
  var ticks = 0;
  while (DateTime.now().difference(start) < const Duration(seconds: 6)) {
    final current = pool.activeAddress;
    if (current != null) return current;

    if (ticks % 5 == 0 && pool.addresses.isNotEmpty) {
      unawaited(pool.probeAll());
    }
    ticks++;

    await Future.delayed(const Duration(milliseconds: 200));
  }

  final probed = await pool.probeAll();
  if (probed != null) return probed;

  Logger.errorWithTag('API', 'failed to acquire active server address');
  throw StateError('No active server address available');
});

final autoFallbackProvider = StateNotifierProvider<AutoFallbackNotifier, bool>(
  (ref) => AutoFallbackNotifier(),
);

class AutoFallbackNotifier extends StateNotifier<bool> {
  AutoFallbackNotifier() : super(true) {
    unawaited(_restore());
  }

  bool _changed = false;
  Future<void> _pendingSave = Future.value();

  Future<void> _restore() async {
    try {
      final saved = await LocalStorage.getAutoFallback();
      if (mounted && !_changed) state = saved;
    } catch (error) {
      Logger.warnWithTag(
        'API',
        'failed to load automatic route fallback',
        error,
      );
    }
  }

  void setEnabled(bool enabled) {
    _changed = true;
    state = enabled;
    _pendingSave = _pendingSave
        .then((_) => LocalStorage.setAutoFallback(enabled))
        .catchError((Object error) {
          Logger.warnWithTag(
            'API',
            'failed to save automatic route fallback',
            error,
          );
        });
  }
}

// 2. AddressPool Provider
// It listens to activeLibrary and updates addresses
final addressPoolProvider = Provider<AddressPool>((ref) {
  // final dio = ref.watch(dioProvider); // Use same dio or separate?
  // AddressPool needs to probe. It can use the same dio instance,
  // but we must be careful not to trigger FallbackInterceptor RECURSIVELY if we attach it to this dio.
  // Ideally AddressPool uses a clean Dio or a separate one for probing.

  // Let's create a separate simple dio for probing to avoid interference
  final probeDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
    ),
  );

  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    probeDio.close(force: true);
  });
  var probeRound = 0;
  final pool = AddressPool(
    probeDio,
    onProbeRoundChanged: (libraryId) {
      final result = libraryId == null
          ? null
          : (libraryId: libraryId, round: ++probeRound);
      scheduleMicrotask(() {
        if (!disposed) {
          ref.read(completedAddressProbeProvider.notifier).state = result;
        }
      });
    },
    onProbesChanged: (ids) {
      scheduleMicrotask(() {
        if (!disposed) ref.read(probingAddressIdsProvider.notifier).state = ids;
      });
    },
    onAddressUpdated: (addr) {
      if (disposed) return;
      unawaited(
        ref.read(libraryRepositoryProvider).updateAddress(addr).catchError((e) {
          Logger.warnWithTag(
            'API',
            'failed to persist address update: ${addr.label}',
            e,
          );
        }),
      );
    },
    onActiveAddressChanged: (addr) {
      if (disposed) return;
      // Update UI state
      Future.microtask(() {
        if (!disposed) ref.read(activeAddressProvider.notifier).state = addr;
      });

      if (addr != null) {
        // Update MAIN dio base URL
        // We can't access 'dioProvider' value inside this callback easily if not captured.
        // But we can use 'ref.read(dioProvider)'.
        // However, 'dioProvider' returns a Dio.
        final mainDio = ref.read(dioProvider);
        if (mainDio.options.baseUrl != addr.url) {
          mainDio.options.baseUrl = addr.url;
          Logger.infoWithTag('API', 'switched base URL to: ${addr.url}');
        }
      }
    },
  );

  ref.listen(autoFallbackProvider, (_, enabled) {
    pool.autoFallback = enabled;
  }, fireImmediately: true);
  return pool;
});

// 3. FallbackInterceptor Logic
// We need to attach the interceptor to the MAIN Dio.
// But Providers are lazy. modifying the provided object instance (Dio) inside another provider is tricky
// if dio is reused.
// A better way is to create a "configuredDioProvider".

final configuredDioProvider = Provider<Dio>((ref) {
  final dio = ref.watch(dioProvider);
  final addressPool = ref.watch(addressPoolProvider);

  // Avoid adding interceptor multiple times
  if (!dio.interceptors.any((i) => i is FallbackInterceptor)) {
    dio.interceptors.add(FallbackInterceptor(addressPool, dio));
    Logger.infoWithTag('API', 'fallback interceptor attached');
  }

  return dio;
});

// 4. Connectivity & Health Monitors
// These should be alive as long as the app is running or we are in a session.
// We can make a "NetworkManager" class or just effect providers.

final connectivityMonitorProvider = Provider<ConnectivityMonitor>((ref) {
  final pool = ref.watch(addressPoolProvider);
  final monitor = ConnectivityMonitor(pool);
  monitor.start();
  ref.onDispose(() => monitor.stop());
  return monitor;
});

final networkManagerProvider = Provider<void>((ref) {
  // 使用共享的 ConnectivityMonitor
  ref.watch(connectivityMonitorProvider);

  final pool = ref.watch(addressPoolProvider);
  final healthChecker = HealthChecker(pool);
  healthChecker.start();
  Logger.infoWithTag('API', 'network manager started');

  ref.onDispose(() {
    healthChecker.stop();
    Logger.infoWithTag('API', 'network manager disposed');
  });
});

// 5. Wire Active Library to AddressPool
// This is an effect. When active library changes, we update the pool.
final activeLibrarySynchronizerProvider = Provider<void>((ref) {
  final activeLib = ref.watch(activeLibraryProvider);
  final pool = ref.watch(addressPoolProvider);

  if (activeLib != null) {
    Logger.infoWithTag(
      'API',
      'sync active library: ${activeLib.name} addresses=${activeLib.addresses.length}',
    );
    pool.setAddresses(activeLib.addresses);
  } else {
    Logger.warnWithTag('API', 'no active library, clear address pool');
    pool.setAddresses([]);
  }
});

// 6. SubsonicApiClient Provider
final subsonicApiClientProvider = Provider<SubsonicApiClient>((ref) {
  final dio = ref.watch(configuredDioProvider);

  // Ensure monitors are running
  ref.watch(networkManagerProvider);
  ref.watch(activeLibrarySynchronizerProvider);

  final client = SubsonicApiClient(dio: dio);

  // Set config from active library
  final activeLib = ref.watch(activeLibraryProvider);
  client.setLibrary(activeLib);
  Logger.debugWithTag(
    'API',
    'client bound to library=${activeLib?.id ?? 'none'}',
  );

  return client;
});
