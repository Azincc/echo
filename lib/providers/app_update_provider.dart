import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/services/update_checker.dart';
import '../core/utils/logger.dart';

final availableUpdateProvider =
    StateNotifierProvider<AppUpdateNotifier, UpdateCheckResult?>(
      (ref) => AppUpdateNotifier(),
    );

/// Run once after the first frame, then on the first foreground visit of a new
/// local day. The application root never watches individual release results.
final updateLifecycleProvider = Provider<void>((ref) {
  if (!UpdateChecker.supportsChannels) return;
  final updates = ref.watch(availableUpdateProvider.notifier);
  void check() => unawaited(updates.checkDaily());
  final listener = AppLifecycleListener(onResume: check);
  var disposed = false;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!disposed) check();
  });
  ref.onDispose(() {
    disposed = true;
    listener.dispose();
  });
});

class AppUpdateNotifier extends StateNotifier<UpdateCheckResult?> {
  AppUpdateNotifier({this.fetch = UpdateChecker.check, this.now = DateTime.now})
    : super(null);

  final Future<UpdateCheckResult> Function({required bool development}) fetch;
  final DateTime Function() now;
  static const _lastCheck = 'app_update_day_v1';
  static String _cacheKey(bool dev) =>
      'app_release_${dev ? 'dev' : 'stable'}_v1';
  static String _ignoreKey(bool dev) =>
      'app_ignored_${dev ? 'dev' : 'stable'}_v1';

  final _releases = <bool, UpdateCheckResult>{};
  final _requests = <bool, Future<UpdateCheckResult>>{};
  Future<void>? _daily;
  String? _day;
  late final Future<void> _ready = _restore();
  SharedPreferences? _prefs;
  bool _development = false;

  Future<void> _restore() async {
    final current = await UpdateChecker.installedVersion();
    _development = UpdateChecker.isDevelopment(current);
    try {
      final prefs = _prefs = await SharedPreferences.getInstance();
      _day = prefs.getString(_lastCheck);
      for (final dev in [false, if (_development) true]) {
        try {
          final raw = prefs.getString(_cacheKey(dev));
          if (raw != null) {
            _releases[dev] = UpdateChecker.fromCache(
              raw,
              current,
              development: dev,
            );
          }
        } catch (error) {
          Logger.warnWithTag('UPDATE', 'Invalid cached release: $error');
        }
      }
      _select();
    } catch (error) {
      Logger.warnWithTag('UPDATE', 'Release preferences unavailable: $error');
    }
  }

  void _select() {
    if (!mounted) return;
    UpdateCheckResult? best;
    for (final result in _releases.values) {
      if (!result.hasUpdate || (result.isDevelopment && !_development)) {
        continue;
      }
      if (best == null ||
          UpdateChecker.compareVersions(
                result.latestVersion,
                best.latestVersion,
              ) >
              0) {
        best = result;
      }
    }
    // Ignoring the newest build should not immediately highlight an older one.
    final ignored =
        best != null &&
        _prefs?.get(_ignoreKey(best.isDevelopment)) == best.latestVersion;
    state = ignored ? null : best;
  }

  Future<void> checkDaily() =>
      _daily ??= _checkDaily().whenComplete(() => _daily = null);

  Future<void> _checkDaily() async {
    try {
      await _ready;
      final today = now().toLocal().toIso8601String().split('T').first;
      if (!mounted || today == _day) return;
      _day = today;
      // Record attempts before I/O: resuming an offline app must not keep retrying.
      await _prefs?.setString(_lastCheck, today);
      if (!mounted) return;
      await Future.wait([
        check(development: false),
        if (_development) check(development: true),
      ]);
    } catch (error) {
      // Successful channels update independently. Keep the last known result
      // for an unreachable channel and never interrupt playback with a message.
      Logger.warnWithTag('UPDATE', 'Background update check failed: $error');
    }
  }

  /// Manual requests bypass the daily limit and ignore list, but share any
  /// in-flight lookup. Checking a different channel never subscribes to it.
  Future<UpdateCheckResult> check({required bool development}) =>
      _requests[development] ??= _check(development).whenComplete(() {
        _requests.remove(development);
      });

  Future<UpdateCheckResult> _check(bool development) async {
    await _ready;
    final result = await fetch(development: development);
    if (!mounted ||
        !UpdateChecker.supportsChannels ||
        (development && !_development)) {
      return result;
    }
    _releases[development] = result;
    _select();
    try {
      if (result.hasUpdate) {
        await _prefs?.setString(_cacheKey(development), result.toCache());
      } else {
        await _prefs?.remove(_cacheKey(development));
      }
    } catch (error) {
      Logger.warnWithTag('UPDATE', 'Could not cache release: $error');
    }
    return result;
  }

  Future<bool> ignore(UpdateCheckResult release) async {
    await _ready;
    try {
      final saved = await _prefs?.setString(
        _ignoreKey(release.isDevelopment),
        release.latestVersion,
      );
      if (saved == true) _select();
      return saved == true;
    } catch (error) {
      Logger.warnWithTag('UPDATE', 'Could not ignore release: $error');
      return false;
    }
  }
}
