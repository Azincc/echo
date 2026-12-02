/// OpenSubsonic ReplayGain metadata. Gains are in dB and peaks are linear.
class ReplayGain {
  const ReplayGain({
    this.trackGain,
    this.albumGain,
    this.trackPeak,
    this.albumPeak,
    this.baseGain,
    this.fallbackGain,
  });

  final double? trackGain;
  final double? albumGain;
  final double? trackPeak;
  final double? albumPeak;
  final double? baseGain;
  final double? fallbackGain;

  static ReplayGain? fromJson(Object? json) {
    if (json is! Map) return null;
    double? read(String key) {
      final value = json[key];
      final number = switch (value) {
        num n => n.toDouble(),
        String text => double.tryParse(text.trim()),
        _ => null,
      };
      return number != null && number.isFinite ? number : null;
    }

    return ReplayGain(
      trackGain: read('trackGain'),
      albumGain: read('albumGain'),
      trackPeak: read('trackPeak'),
      albumPeak: read('albumPeak'),
      baseGain: read('baseGain'),
      fallbackGain: read('fallbackGain'),
    );
  }

  Map<String, double> toJson() => {
    if (trackGain != null) 'trackGain': trackGain!,
    if (albumGain != null) 'albumGain': albumGain!,
    if (trackPeak != null) 'trackPeak': trackPeak!,
    if (albumPeak != null) 'albumPeak': albumPeak!,
    if (baseGain != null) 'baseGain': baseGain!,
    if (fallbackGain != null) 'fallbackGain': fallbackGain!,
  };

  /// A list response can omit fields that getSong supplies later.
  static ReplayGain? merge(ReplayGain? current, ReplayGain? detail) {
    if (current == null) return detail;
    if (detail == null) return current;
    final fields = current.toJson();
    final missing = detail.toJson()
      ..removeWhere((key, _) => fields.containsKey(key));
    return missing.isEmpty ? current : fromJson({...fields, ...missing});
  }
}
