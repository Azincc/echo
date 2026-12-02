class SleepTimerState {
  const SleepTimerState({this.deadlineAt, this.endOfTrack = false});

  final DateTime? deadlineAt;
  final bool endOfTrack;

  bool get isActive => endOfTrack || deadlineAt != null;
}
