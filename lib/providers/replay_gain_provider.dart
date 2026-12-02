import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/logger.dart';
import '../data/models/replay_gain_settings.dart';
import '../data/sources/local_storage.dart';

export '../data/models/replay_gain_settings.dart';

final replayGainSettingsProvider =
    StateNotifierProvider<ReplayGainSettingsNotifier, ReplayGainSettings>(
      (ref) => ReplayGainSettingsNotifier(),
    );

class ReplayGainSettingsNotifier extends StateNotifier<ReplayGainSettings> {
  ReplayGainSettingsNotifier() : super(const ReplayGainSettings()) {
    ready = _load();
  }

  late final Future<void> ready;
  Future<void> _pendingWrite = Future<void>.value();

  Future<void> _load() async {
    final saved = await LocalStorage.getReplayGainSettings();
    if (mounted) state = saved;
  }

  Future<void> update({
    ReplayGainMode? mode,
    int? preAmpDb,
    int? untaggedGainDb,
    bool? peakProtection,
  }) async {
    await ready;
    if (!mounted) return;
    final next = state.copyWith(
      mode: mode,
      preAmpDb: preAmpDb,
      untaggedGainDb: untaggedGainDb,
      peakProtection: peakProtection,
    );
    if (state.mode == next.mode &&
        state.preAmpDb == next.preAmpDb &&
        state.untaggedGainDb == next.untaggedGainDb &&
        state.peakProtection == next.peakProtection) {
      return;
    }
    state = next;
    _pendingWrite = _pendingWrite
        .then((_) => LocalStorage.setReplayGainSettings(next))
        .catchError((Object error) {
          Logger.warn('Failed to save ReplayGain settings', error);
        });
    await _pendingWrite;
  }
}
