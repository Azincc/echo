import 'dart:async';

/// All output changes pass through the same gain and fade factors. A sleep
/// fade can continue across a track change or a ReplayGain settings change.
class PlaybackVolume {
  PlaybackVolume(this._write);

  final void Function(double) _write;
  late final _gain = _VolumeRamp(_apply);
  late final _transition = _VolumeRamp(_apply);
  double _sleepLevel = 1;
  double _target = 1;

  void _apply() => _write(_gain.value * _transition.value * _sleepLevel);

  void setTarget(double target, {required bool smooth}) {
    if (_target == target && (smooth || _gain.value == target)) return;
    _target = target;
    unawaited(
      _gain.moveTo(
        target,
        smooth ? const Duration(milliseconds: 180) : Duration.zero,
      ),
    );
  }

  Future<void> fadeOut(Duration duration) => _transition.moveTo(0, duration);

  void fadeIn(Duration duration) {
    if (duration > Duration.zero) {
      unawaited(_transition.moveTo(0, Duration.zero));
    }
    unawaited(_transition.moveTo(1, duration));
  }

  void restore() => fadeIn(Duration.zero);

  void setSleepLevel(double level) {
    if (_sleepLevel == level) return;
    _sleepLevel = level;
    _apply();
  }

  void dispose() {
    _gain.cancel();
    _transition.cancel();
  }
}

class _VolumeRamp {
  _VolumeRamp(this._apply);
  final void Function() _apply;
  double value = 1;
  Timer? _timer;
  Completer<void>? _done;

  Future<void> moveTo(double end, Duration duration) {
    cancel();
    final start = value;
    if (duration <= Duration.zero || start == end) {
      value = end;
      _apply();
      return Future.value();
    }
    const interval = Duration(milliseconds: 20);
    final done = _done = Completer<void>();
    _timer = Timer.periodic(interval, (timer) {
      // tick includes intervals missed while the OS throttled callbacks.
      final progress =
          (timer.tick * interval.inMicroseconds / duration.inMicroseconds)
              .clamp(0.0, 1.0);
      value = progress == 1 ? end : start + (end - start) * progress;
      _apply();
      if (progress == 1) cancel();
    });
    return done.future;
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _done?.complete();
    _done = null;
  }
}
