import 'package:flutter/widgets.dart';

import '../../../data/models/song.dart';
import '../../../providers/player_provider.dart';

/// One set of thresholds for both ends of the player transition.
abstract final class PlayerMotion {
  static const double detent = 56;
  static const double fling = 650;

  static bool acceptPull(double distance, double velocity) =>
      velocity.abs() >= fling
      ? velocity > 0 && distance > 12
      : distance >= detent;

  /// A deliberate flick back towards the origin cancels even a long swipe.
  static int skipDirection(double dx, double velocity, double width) {
    if (width <= 0 || dx == 0) return 0;
    if (velocity.abs() >= fling) {
      if (dx * velocity <= 0 || dx.abs() < 12) return 0;
    } else if (dx.abs() < (width * .22).clamp(32.0, 72.0)) {
      return 0;
    }
    return dx < 0 ? 1 : -1;
  }

  /// Use the established queue order in both sequential and shuffled playback,
  /// only withholding preview at a shuffled round boundary before reshuffle.
  static Song? neighbor(PlayerState state, int direction) {
    final queue = state.queue;
    if (direction == 0 ||
        state.isPreviewSession ||
        queue.length < 2 ||
        state.currentIndex < 0 ||
        state.currentIndex >= queue.length) {
      return null;
    }
    final path = direction < 0 ? state.order.history : state.order.forward;
    if (path.isNotEmpty) {
      final index = path.last;
      return index < 0 || index >= queue.length ? null : queue[index];
    }
    final nextIndex = state.currentIndex + direction;
    if (state.shuffleEnabled && direction > 0 && nextIndex >= queue.length) {
      return null;
    }
    final index = nextIndex % queue.length;
    return index < 0 || index >= queue.length ? null : queue[index];
  }
}

/// The dock preview and the route write to the same depth. Only the latest
/// owner can move the shell, including when an older route disposes late.
class PlayerDepthController extends ValueNotifier<double> {
  PlayerDepthController() : super(0);

  Object? _owner;

  void claim(Object owner) => _owner = owner;

  void update(Object owner, double progress) {
    if (identical(_owner, owner)) {
      value = Curves.easeOutSine.transform(progress);
    }
  }

  void release(Object owner) {
    if (!identical(_owner, owner)) return;
    if (value == 0) {
      _owner = null;
      return;
    }
    // A route removed without a reverse animation may dispose during build.
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (!identical(_owner, owner)) return;
      _owner = null;
      value = 0;
    });
    // A route removed between frames may have stopped its last ticker.
    binding.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _owner = null;
    super.dispose();
  }
}

class PlayerDepthScope extends InheritedWidget {
  const PlayerDepthScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final PlayerDepthController controller;

  static PlayerDepthController? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlayerDepthScope>()?.controller;

  @override
  bool updateShouldNotify(PlayerDepthScope oldWidget) =>
      oldWidget.controller != controller;
}
