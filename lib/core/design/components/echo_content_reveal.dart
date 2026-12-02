import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../echo_context.dart';

/// Fades and expands newly loaded content in place of its placeholder.
/// Loading and ready widgets never coexist, so only the visible one can take
/// focus, expose semantics or register artwork Hero tags.
class EchoContentReveal extends StatefulWidget {
  const EchoContentReveal({
    super.key,
    required this.loading,
    required this.skeleton,
    required this.child,
    this.fadeOnly = false,
  });

  final bool loading;
  final Widget skeleton;
  final Widget child;

  /// Fixed-size artwork needs only a short fade when its first frame arrives.
  final bool fadeOnly;

  @override
  State<EchoContentReveal> createState() => _EchoContentRevealState();
}

class _EchoContentRevealState extends State<EchoContentReveal>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, value: 1);
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final _scale = Tween<double>(begin: 0.94, end: 1).animate(_curve);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateDuration();
  }

  void _updateDuration() {
    final motion = context.echoMotion;
    _controller.duration = motion.resolve(
      context,
      widget.fadeOnly ? const Duration(milliseconds: 180) : motion.scene,
    );
    if (_controller.duration == Duration.zero) _controller.value = 1;
  }

  @override
  void didUpdateWidget(EchoContentReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.fadeOnly != oldWidget.fadeOnly) _updateDuration();
    if (widget.loading || _controller.duration == Duration.zero) {
      _controller.value = 1;
    } else if (oldWidget.loading) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_controller.duration == Duration.zero) {
      return widget.loading ? widget.skeleton : widget.child;
    }
    final content = widget.loading
        ? widget.skeleton
        : FadeTransition(
            opacity: _curve,
            alwaysIncludeSemantics: true,
            child: widget.fadeOnly
                ? widget.child
                : ScaleTransition(
                    alignment: Alignment.topCenter,
                    scale: _scale,
                    child: widget.child,
                  ),
          );
    if (widget.fadeOnly) return content;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: _controller.duration!,
      curve: context.echoMotion.sceneCurve,
      child: content,
    );
  }
}

extension EchoAsyncContent<T> on AsyncValue<T> {
  Widget whenEchoContent({
    required Widget Function(T) data,
    required Widget Function() loading,
    required Widget Function(Object, StackTrace) error,
    bool skipLoadingOnRefresh = true,
    bool skipLoadingOnReload = false,
    bool skipError = false,
  }) {
    var showingSkeleton = false;
    final content = when(
      skipLoadingOnRefresh: skipLoadingOnRefresh,
      skipLoadingOnReload: skipLoadingOnReload,
      skipError: skipError,
      data: data,
      error: error,
      loading: () {
        showingSkeleton = true;
        return loading();
      },
    );
    return EchoContentReveal(
      loading: showingSkeleton,
      skeleton: showingSkeleton ? content : const SizedBox.shrink(),
      child: showingSkeleton ? const SizedBox.shrink() : content,
    );
  }
}
