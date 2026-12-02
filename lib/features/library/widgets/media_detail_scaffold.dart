import 'package:flutter/material.dart';

import '../../../core/design/echo_design.dart';

/// Keeps the toolbar in sync with the actual title position across layouts,
/// including long names, larger text and restored scroll offsets.
class MediaDetailScaffold extends StatefulWidget {
  const MediaDetailScaffold({
    super.key,
    required this.category,
    required this.name,
    required this.actions,
    required this.bodyBuilder,
    this.loadingView,
    this.selectionBar,
    this.bottomBar,
  });

  final String category;
  final String? name;
  final List<Widget> actions;
  final Widget Function(Key titleKey) bodyBuilder;
  final Widget? loadingView;
  final Widget? selectionBar;
  final Widget? bottomBar;

  @override
  State<MediaDetailScaffold> createState() => _MediaDetailScaffoldState();
}

class _MediaDetailScaffoldState extends State<MediaDetailScaffold> {
  final _titleKey = GlobalKey();
  final _viewportKey = GlobalKey();
  final _collapsed = ValueNotifier(false);
  bool _measurementScheduled = false;

  void _measureAfterLayout() {
    if (_measurementScheduled) return;
    _measurementScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurementScheduled = false;
      if (!mounted) return;
      final title = _titleKey.currentContext?.findRenderObject();
      final viewport = _viewportKey.currentContext?.findRenderObject();
      if (title is! RenderBox || !title.hasSize || viewport == null) {
        _collapsed.value = false;
        return;
      }
      final titleBottom = title.localToGlobal(
        title.size.bottomLeft(Offset.zero),
        ancestor: viewport,
      );
      _collapsed.value = titleBottom.dy <= 0;
    });
  }

  @override
  void dispose() {
    _collapsed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _measureAfterLayout();
    return EchoScaffold(
      topBar:
          widget.selectionBar ??
          ValueListenableBuilder<bool>(
            valueListenable: _collapsed,
            builder: (context, collapsed, _) {
              final reveal = collapsed && widget.name?.isNotEmpty == true;
              final title = reveal ? widget.name! : widget.category;
              final motion = context.echoMotion;
              final duration = motion.resolve(context, motion.feedback);
              return Stack(
                children: [
                  EchoTopBar.back(
                    context: context,
                    title: title,
                    titleWidget: Semantics(
                      label: title,
                      excludeSemantics: true,
                      child: AnimatedSwitcher(
                        duration: duration,
                        layoutBuilder: (current, previous) => Stack(
                          alignment: AlignmentDirectional.centerStart,
                          children: [...previous, ?current],
                        ),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween(
                              begin: const Offset(0, 0.12),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: Text(
                          title,
                          key: ValueKey(title),
                          style: context.echoTypography.headline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    actions: widget.actions,
                  ),
                  PositionedDirectional(
                    start: 0,
                    end: 0,
                    bottom: 0,
                    child: AnimatedOpacity(
                      opacity: reveal ? 1 : 0,
                      duration: duration,
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: context.echoColors.divider,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
      bottomBar: widget.bottomBar,
      body: NotificationListener<Notification>(
        key: _viewportKey,
        onNotification: (event) {
          if (event is ScrollUpdateNotification && event.depth == 0 ||
              event is ScrollMetricsNotification && event.depth == 0) {
            _measureAfterLayout();
          }
          return false;
        },
        child: EchoContentReveal(
          loading: widget.loadingView != null,
          skeleton: widget.loadingView ?? const SizedBox.shrink(),
          child: widget.loadingView == null
              ? widget.bodyBuilder(_titleKey)
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}
