import 'dart:math' as math;

import 'song.dart';

enum ReplayGainMode { off, smart, track, album }

class ReplayGainSettings {
  const ReplayGainSettings({
    this.mode = ReplayGainMode.off,
    this.preAmpDb = 0,
    this.untaggedGainDb = 0,
    this.peakProtection = true,
  });

  static const int minPreAmpDb = -6;
  static const int maxPreAmpDb = 6;
  static const int minUntaggedGainDb = -12;
  static const int maxUntaggedGainDb = 6;

  final ReplayGainMode mode;
  final int preAmpDb;
  final int untaggedGainDb;
  final bool peakProtection;

  double targetVolume(Song song, {required bool preferAlbum}) {
    if (mode == ReplayGainMode.off) return 1;
    final tags = song.replayGain;
    final albumFirst =
        mode == ReplayGainMode.album ||
        (mode == ReplayGainMode.smart && preferAlbum);
    final useAlbum =
        tags?.albumGain != null && (albumFirst || tags?.trackGain == null);
    final gain =
        (useAlbum ? tags?.albumGain : tags?.trackGain) ?? untaggedGainDb;
    var volume = math.pow(10, (gain + preAmpDb) / 20).toDouble();
    if (peakProtection) {
      final primary = useAlbum ? tags?.albumPeak : tags?.trackPeak;
      final secondary = useAlbum ? tags?.trackPeak : tags?.albumPeak;
      final peak = primary != null && primary > 0 ? primary : secondary;
      if (peak != null && peak > 0) volume = math.min(volume, 1 / peak);
    }
    return volume.clamp(0.0, 1.0).toDouble();
  }

  ReplayGainSettings copyWith({
    ReplayGainMode? mode,
    int? preAmpDb,
    int? untaggedGainDb,
    bool? peakProtection,
  }) => ReplayGainSettings(
    mode: mode ?? this.mode,
    preAmpDb: (preAmpDb ?? this.preAmpDb).clamp(minPreAmpDb, maxPreAmpDb),
    untaggedGainDb: (untaggedGainDb ?? this.untaggedGainDb).clamp(
      minUntaggedGainDb,
      maxUntaggedGainDb,
    ),
    peakProtection: peakProtection ?? this.peakProtection,
  );

  factory ReplayGainSettings.fromJson(Map<String, dynamic> json) {
    int? decibels(String key) {
      final value = json[key];
      return value is num && value.isFinite ? value.round() : null;
    }

    return const ReplayGainSettings().copyWith(
      mode: ReplayGainMode.values
          .where((mode) => mode.name == json['mode'])
          .firstOrNull,
      preAmpDb: decibels('preAmpDb'),
      untaggedGainDb: decibels('untaggedGainDb'),
      peakProtection: json['peakProtection'] is bool
          ? json['peakProtection'] as bool
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'preAmpDb': preAmpDb,
    'untaggedGainDb': untaggedGainDb,
    'peakProtection': peakProtection,
  };
}
