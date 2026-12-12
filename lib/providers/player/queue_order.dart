import 'dart:math';

import '../../data/models/song.dart';

/// The displayed queue is the running order. The inverse permutation restores
/// album/playlist order even when the same song occurs more than once.
typedef QueueArrangement = ({
  List<Song> songs,
  int index,
  QueueOrder order,
  List<int> oldToNew,
});

class QueueOrder {
  const QueueOrder({
    this.original = const [],
    this.history = const [],
    this.forward = const [],
    this.upNext = 0,
  });

  /// Original position of each row in the displayed (shuffled) queue.
  final List<int> original;
  final List<int> history;
  final List<int> forward;
  final int upNext;

  static const _maxHistory = 200;

  static List<int> _push(List<int> stack, int index) => [
    ...stack.skip(max(0, stack.length - _maxHistory + 1)),
    index,
  ];

  QueueOrder select(int from, int to, {bool back = false}) {
    if (from == to) return this;
    final retrace = back && history.isNotEmpty && history.last == to;
    return QueueOrder(
      original: original,
      upNext: to == from + 1 ? max(0, upNext - 1) : 0,
      history: original.isEmpty
          ? const []
          : retrace
          ? history.sublist(0, history.length - 1)
          : back
          ? history
          : _push(history, from),
      forward: original.isEmpty
          ? const []
          : back
          ? _push(forward, from)
          : forward.isNotEmpty && forward.last == to
          ? forward.sublist(0, forward.length - 1)
          : const [],
    );
  }

  /// Start a round with the selected row (or a different song at a boundary).
  /// Carry history across rounds and keep explicitly queued rows in FIFO order.
  QueueArrangement shuffle(
    List<Song> songs,
    int current,
    Random random, {
    bool nextRound = false,
  }) {
    final priority = nextRound ? 0 : min(upNext, songs.length - current - 1);
    final rows = [
      for (var i = 0; i < songs.length; i++)
        if (nextRound || i < current || i > current + priority) i,
    ]..shuffle(random);
    if (!nextRound) {
      rows.insertAll(0, [for (var i = 0; i <= priority; i++) current + i]);
    } else if (rows.length > 1 && songs[rows.first].id == songs[current].id) {
      var different = rows.indexWhere((i) => songs[i].id != songs[current].id);
      if (different == -1) different = rows.indexWhere((i) => i != current);
      rows.insert(0, rows.removeAt(different));
    }
    final oldToNew = List<int>.filled(rows.length, 0);
    for (var i = 0; i < rows.length; i++) {
      oldToNew[rows[i]] = i;
    }
    return (
      songs: [for (final i in rows) songs[i]],
      index: 0,
      oldToNew: oldToNew,
      order: QueueOrder(
        original: [for (final i in rows) original.isEmpty ? i : original[i]],
        history: [
          for (final i in nextRound ? _push(history, current) : history)
            oldToNew[i],
        ],
        upNext: priority,
      ),
    );
  }

  QueueArrangement unshuffle(List<Song> songs, int current) {
    final restored = List<Song>.of(songs);
    for (var i = 0; i < original.length; i++) {
      restored[original[i]] = songs[i];
    }
    final index = original[current];
    var priority = 0;
    while (priority < upNext &&
        current + priority + 1 < original.length &&
        original[current + priority + 1] == index + priority + 1) {
      priority++;
    }
    return (
      songs: restored,
      index: index,
      oldToNew: original,
      order: QueueOrder(upNext: priority),
    );
  }

  QueueOrder _remap(
    List<int> positions,
    int? Function(int) map,
    int priority, {
    bool clearForward = false,
  }) {
    List<int> remapped(List<int> stack) =>
        stack.map(map).whereType<int>().toList();
    return QueueOrder(
      original: positions,
      history: remapped(history),
      forward: clearForward ? const [] : remapped(forward),
      upNext: priority,
    );
  }

  QueueOrder move(int from, int to, int Function(int) map) {
    final positions = [...original];
    if (positions.isNotEmpty) positions.insert(to, positions.removeAt(from));
    return _remap(positions, map, 0, clearForward: true);
  }

  QueueOrder append(int count) {
    if (original.isEmpty) return this;
    return QueueOrder(
      original: [
        ...original,
        for (var i = 0; i < count; i++) original.length + i,
      ],
      history: history,
      forward: forward,
      upNext: upNext,
    );
  }

  QueueOrder insertNext(int at) {
    final positions = [...original];
    if (positions.isNotEmpty) {
      final rank = positions[at - 1] + 1;
      for (var i = 0; i < positions.length; i++) {
        if (positions[i] >= rank) positions[i]++;
      }
      positions.insert(at, rank);
    }
    return _remap(
      positions,
      (i) => i >= at ? i + 1 : i,
      upNext + 1,
      clearForward: true,
    );
  }

  QueueOrder remove(int at, int current) {
    final positions = [...original];
    if (positions.isNotEmpty) {
      final rank = positions.removeAt(at);
      for (var i = 0; i < positions.length; i++) {
        if (positions[i] > rank) positions[i]--;
      }
    }
    final priority = upNext > 0 && at >= current && at <= current + upNext
        ? upNext - 1
        : upNext;
    return _remap(
      positions,
      (i) => i == at
          ? null
          : i > at
          ? i - 1
          : i,
      priority,
    );
  }

  QueueOrder truncate(int length) {
    final kept = original.take(length).toList();
    final sorted = [...kept]..sort();
    final ranks = {for (var i = 0; i < sorted.length; i++) sorted[i]: i};
    return _remap(
      [for (final i in kept) ranks[i]!],
      (i) => i < length ? i : null,
      0,
      clearForward: true,
    );
  }

  Map<String, dynamic> toJson() => {
    if (original.isNotEmpty) 'original': original,
    if (history.isNotEmpty) 'history': history,
    if (forward.isNotEmpty) 'forward': forward,
    if (upNext > 0) 'upNext': upNext,
  };

  factory QueueOrder.restore(
    Object? raw,
    int length,
    int current,
    bool shuffled,
  ) {
    final data = raw is Map ? raw : const {};
    List<int> indices(String key) {
      final list = data[key];
      if (list is! List) return const [];
      return list.whereType<int>().where((i) => i >= 0 && i < length).toList();
    }

    final positions = indices('original');
    final priority = data['upNext'];
    return QueueOrder(
      original: !shuffled
          ? const []
          : positions.length == length && positions.toSet().length == length
          ? positions
          : List.generate(length, (i) => i),
      history: shuffled ? indices('history') : const [],
      forward: shuffled ? indices('forward') : const [],
      upNext: priority is int ? priority.clamp(0, length - current - 1) : 0,
    );
  }
}
