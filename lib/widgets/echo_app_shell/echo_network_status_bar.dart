import 'package:flutter/material.dart';

import '../../core/design/echo_design.dart';

enum EchoNetworkStatus { online, offline, reconnecting, unreachable, restored }

/// The shell owns connection state, retry, and the lifetime of each notice.
class EchoNetworkStatusBar extends StatelessWidget {
  const EchoNetworkStatusBar({
    super.key,
    required this.status,
    this.includeBottomSafeArea = false,
    this.addressLabel,
    this.latencyMs,
    this.actionLabel = '重试',
    this.onRetry,
    this.onDismiss,
  });

  final EchoNetworkStatus status;
  final bool includeBottomSafeArea;
  final String? addressLabel;
  final int? latencyMs;
  final String actionLabel;
  final VoidCallback? onRetry;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final hidden = status == EchoNetworkStatus.online;
    final motion = context.echoMotion;
    final duration = motion.resolve(context, motion.state);
    return SizedBox(
      key: const ValueKey<String>('echo-network-status-slot'),
      width: double.infinity,
      child: IgnorePointer(
        ignoring: hidden,
        child: ExcludeSemantics(
          excluding: hidden,
          child: AnimatedSwitcher(
            duration: duration,
            switchInCurve: motion.easeOut,
            switchOutCurve: motion.easeOut,
            transitionBuilder: _reveal,
            child: hidden
                ? const SizedBox.shrink()
                : SafeArea(
                    top: false,
                    bottom: includeBottomSafeArea,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.echoSpacing.sm,
                      ),
                      child: AnimatedSwitcher(
                        duration: duration,
                        layoutBuilder: _stackNotices,
                        child: KeyedSubtree(
                          key: ValueKey(status),
                          child: _notice(context, duration),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  static Widget _reveal(Widget child, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (_, notice) => Align(
        alignment: Alignment.bottomCenter,
        heightFactor: animation.value,
        child: notice,
      ),
      child: FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: animation.drive(
            Tween<Offset>(begin: const Offset(0, 0.14), end: Offset.zero),
          ),
          child: child,
        ),
      ),
    );
  }

  static Widget _stackNotices(Widget? current, List<Widget> previous) {
    return Stack(
      alignment: Alignment.center,
      children: [
        for (final old in previous)
          ExcludeSemantics(child: IgnorePointer(child: old)),
        ?current,
      ],
    );
  }

  String get _restoredMessage {
    final route = addressLabel?.trim();
    final line = route != null && route.isNotEmpty ? ' · $route' : '';
    final latency = latencyMs == null ? '' : ' (${latencyMs}ms)';
    return '已恢复连接$line$latency';
  }

  Widget _notice(BuildContext context, Duration duration) {
    final colors = context.echoColors;
    final (label, icon, tone) = switch (status) {
      EchoNetworkStatus.offline => (
        '当前离线 · 可播放已下载歌曲',
        AppIcons.wifiOff,
        colors.warning,
      ),
      EchoNetworkStatus.reconnecting => (
        '正在重连服务器 · 已加载内容仍可用',
        AppIcons.refresh,
        colors.warning,
      ),
      EchoNetworkStatus.unreachable => (
        '无法连接音乐服务器',
        AppIcons.cloudOff,
        colors.error,
      ),
      EchoNetworkStatus.restored => (
        _restoredMessage,
        AppIcons.checkCircle,
        colors.accent,
      ),
      EchoNetworkStatus.online => throw StateError('Online has no notice.'),
    };
    final background = Color.alphaBlend(
      tone.withValues(
        alpha: Theme.of(context).brightness == Brightness.dark ? 0.13 : 0.07,
      ),
      colors.surface,
    );
    final foreground = EchoColors.ensureColorContrast(
      tone,
      background: background,
    );
    final reconnecting = status == EchoNetworkStatus.reconnecting;
    final allowRetry = status == EchoNetworkStatus.unreachable;
    final spacing = context.echoSpacing;
    final notice = EchoSurface(
      key: const ValueKey<String>('echo-network-status-surface'),
      level: EchoSurfaceLevel.floating,
      color: background,
      borderRadius: context.echoRadii.pill,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: spacing.sm,
          end: onDismiss == null ? spacing.sm : 0,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              SizedBox.square(
                dimension: 18,
                child: reconnecting && duration != Duration.zero
                    ? CircularProgressIndicator(
                        strokeWidth: 2,
                        color: foreground,
                      )
                    : Icon(icon, size: 18, color: foreground),
              ),
              SizedBox(width: spacing.xs),
              Expanded(
                child: Semantics(
                  key: ValueKey<String>('echo-network-status-${status.name}'),
                  liveRegion: true,
                  label: label,
                  excludeSemantics: true,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.echoTypography.label.copyWith(
                      color: colors.ink,
                    ),
                  ),
                ),
              ),
              if (allowRetry && onRetry != null)
                EchoPressable(
                  minimumSize: const Size(48, 44),
                  semanticLabel: actionLabel,
                  onPressed: onRetry,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: spacing.xs),
                    child: Center(
                      widthFactor: 1,
                      child: Text(
                        actionLabel,
                        style: context.echoTypography.label.copyWith(
                          color: foreground,
                        ),
                      ),
                    ),
                  ),
                ),
              if (onDismiss != null)
                EchoPressable(
                  minimumSize: const Size(48, 44),
                  semanticLabel: '关闭网络提示',
                  onPressed: onDismiss,
                  child: Icon(AppIcons.close, size: 16, color: colors.muted),
                ),
            ],
          ),
        ),
      ),
    );

    if (onDismiss == null) return notice;
    return Dismissible(
      key: ValueKey(status),
      direction: Directionality.of(context) == TextDirection.ltr
          ? DismissDirection.startToEnd
          : DismissDirection.endToStart,
      movementDuration: duration,
      resizeDuration: null,
      onDismissed: (_) => onDismiss!(),
      child: notice,
    );
  }
}
