import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design/echo_design.dart';
import '../core/network/connectivity_monitor.dart';
import '../core/network/server_route_scope.dart';
import '../data/models/music_library.dart';
import '../data/models/server_address.dart';
import '../features/settings/widgets/echo_settings_components.dart';
import '../providers/api_provider.dart';
import '../providers/audio_quality_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/library_provider.dart';

class ServerConnectionPill extends ConsumerStatefulWidget {
  const ServerConnectionPill({super.key});

  @override
  ConsumerState<ServerConnectionPill> createState() =>
      _ServerConnectionPillState();
}

class _ServerConnectionPillState extends ConsumerState<ServerConnectionPill> {
  final _capsuleKey = GlobalKey();
  bool _expanded = false;

  Future<void> _openMenu() async {
    if (_expanded) return;
    final overlay = Navigator.of(context, rootNavigator: true).overlay!;
    final motion = context.echoMotion;
    setState(() => _expanded = true);
    final route = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      requestFocus: true,
      transitionDuration: motion.resolve(context, motion.state),
      pageBuilder: (context, animation, _) {
        final media = MediaQuery.of(context);
        return LayoutBuilder(
          builder: (context, constraints) {
            final anchor =
                _capsuleKey.currentContext?.findRenderObject() as RenderBox?;
            if (anchor == null || !anchor.hasSize) {
              return const SizedBox.shrink();
            }
            final bounds = MatrixUtils.transformRect(
              anchor.getTransformTo(overlay.context.findRenderObject()),
              Offset.zero & anchor.size,
            );
            final spacing = context.echoSpacing;
            final leftEdge = media.padding.left + spacing.xs;
            final rightEdge =
                constraints.maxWidth - media.padding.right - spacing.xs;
            final rtl = Directionality.of(context) == TextDirection.rtl;
            final safeWidth = math.max(0.0, rightEdge - leftEdge);
            final leadingSpace = rtl
                ? bounds.right - leftEdge
                : rightEdge - bounds.left;
            final width = leadingSpace
                .clamp(math.min(280.0, safeWidth), math.min(400.0, safeWidth))
                .toDouble();
            final x = (rtl ? bounds.right - width : bounds.left)
                .clamp(leftEdge, math.max(leftEdge, rightEdge - width))
                .toDouble();
            final top = bounds.bottom + spacing.xxs;
            final bottomInset = math.max(
              media.padding.bottom,
              media.viewInsets.bottom,
            );
            return Stack(
              children: [
                Positioned(
                  left: x,
                  top: top,
                  width: width,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: math.max(
                        0.0,
                        constraints.maxHeight - top - bottomInset - spacing.xs,
                      ),
                    ),
                    child: ScaleTransition(
                      alignment: rtl ? Alignment.topRight : Alignment.topLeft,
                      scale: animation.drive(
                        Tween(
                          begin: 0.96,
                          end: 1.0,
                        ).chain(CurveTween(curve: motion.easeOut)),
                      ),
                      child: const _ConnectionMenu(),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
    if (!mounted) return;
    setState(() => _expanded = false);
    if (route != null) context.push(route);
  }

  @override
  Widget build(BuildContext context) {
    // The home layout can contain only local sections.
    ref.watch(activeLibrarySynchronizerProvider);
    ref.watch(networkManagerProvider);
    final library = ref.watch(activeLibraryProvider);
    final active = ref.watch(activeAddressProvider);
    final address = active?.libraryId == library?.id ? active : null;
    final network = ref.watch(currentNetworkTypeProvider).valueOrNull;
    final probes = ref.watch(probingAddressIdsProvider);
    final poolRoutes = ref
        .watch(addressPoolProvider)
        .addresses
        .where((a) => a.libraryId == library?.id);
    final allFailed =
        poolRoutes.isNotEmpty &&
        poolRoutes.every((a) => a.status == ServerAddressStatus.failed);
    final testing =
        library?.addresses.any((a) => probes.contains(a.id)) == true;
    final alternative =
        library?.addresses.any(
          (a) => a.id != address?.id && probes.contains(a.id),
        ) ==
        true;
    final colors = context.echoColors;
    final name = library?.name ?? '音乐库';
    final healthy = address?.status == ServerAddressStatus.ok;
    final scope = address == null ? null : serverRouteScope(address.url);
    final hasRouteLabel = address?.label.trim().isNotEmpty == true;
    final reconnecting =
        address?.status == ServerAddressStatus.failed && alternative;
    final failed = address?.status == ServerAddressStatus.failed || allFailed;
    final (detail, dotColor, busy) = switch ((library, network)) {
      (null, _) => ('未选择音乐库', colors.muted, false),
      (_, NetworkType.none) => ('当前离线', colors.muted, false),
      _ when reconnecting => ('正在重连备用线路…', colors.warning, true),
      _ when failed => ('连接失败', colors.error, false),
      _ when healthy => (
        [
          if (scope == '网络类型未知' && hasRouteLabel)
            address!.label.trim()
          else
            scope!,
          if (address!.lastLatencyMs != null) '${address.lastLatencyMs}ms',
        ].join(' '),
        colors.accent,
        false,
      ),
      _ when testing => ('正在探测线路…', colors.warning, true),
      _ => ('未连接', colors.muted, false),
    };
    final connected =
        healthy && !failed && network != NetworkType.none && library != null;
    final label = library != null && !busy ? '$name · $detail' : detail;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      child: EchoPressable(
        borderRadius: context.echoRadii.pill,
        feedbackAlignment: AlignmentDirectional.topStart,
        scaleOnPress: true,
        enableHaptics: true,
        semanticLabel: '$name，${connected ? '已连接，' : ''}$detail，管理服务器连接',
        onPressed: _openMenu,
        child: DecoratedBox(
          key: _capsuleKey,
          decoration: BoxDecoration(
            color: colors.raised,
            borderRadius: context.echoRadii.pill,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.echoSpacing.sm,
              vertical: context.echoSpacing.xxs,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ConnectionDot(color: dotColor, pulse: busy),
                SizedBox(width: context.echoSpacing.xs),
                Flexible(child: _ConnectionLabel(label)),
                SizedBox(width: context.echoSpacing.xxs),
                AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: context.echoMotion.resolve(
                    context,
                    context.echoMotion.state,
                  ),
                  child: Icon(
                    AppIcons.chevronDown,
                    size: 14,
                    color: colors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionLabel extends StatelessWidget {
  const _ConnectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final motion = context.echoMotion;
    final duration = motion.resolve(context, motion.state);
    final text = Text(
      label,
      key: ValueKey(label),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.echoTypography.metadata.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    if (duration == Duration.zero) return text;
    return AnimatedSize(
      alignment: AlignmentDirectional.centerStart,
      duration: duration,
      curve: motion.easeOut,
      child: AnimatedSwitcher(
        duration: duration,
        switchInCurve: motion.easeOut,
        // Only the incoming label determines the new width, even while a
        // longer outgoing label is fading away.
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            for (final old in previous)
              Positioned.fill(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: old,
                ),
              ),
            ?current,
          ],
        ),
        child: text,
      ),
    );
  }
}

class _ConnectionDot extends StatefulWidget {
  const _ConnectionDot({required this.color, required this.pulse});
  final Color color;
  final bool pulse;

  @override
  State<_ConnectionDot> createState() => _ConnectionDotState();
}

class _ConnectionDotState extends State<_ConnectionDot>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    lowerBound: 0.4,
    value: 1,
    duration: const Duration(milliseconds: 850),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _ConnectionDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    if (widget.pulse && !MediaQuery.disableAnimationsOf(context)) {
      if (!_animation.isAnimating) _animation.repeat(reverse: true);
    } else {
      _animation.stop();
      _animation.value = 1;
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _animation,
    child: DecoratedBox(
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      child: const SizedBox.square(dimension: 7),
    ),
  );
}

class _ConnectionMenu extends ConsumerStatefulWidget {
  const _ConnectionMenu();

  @override
  ConsumerState<_ConnectionMenu> createState() => _ConnectionMenuState();
}

class _ConnectionMenuState extends ConsumerState<_ConnectionMenu> {
  bool _working = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await action();
    } catch (_) {
      if (mounted) {
        showEchoMessage(context, '操作失败，请重试', kind: EchoMessageKind.error);
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _switchLibrary(MusicLibrary library) async {
    final auth = ref.read(authStateProvider.notifier);
    await ref.read(libraryRepositoryProvider).setActiveLibrary(library.id);
    auth.switchLibrary(library);
    if (!mounted) return;
    showEchoMessage(
      context,
      '已切换到“${library.name}”',
      kind: EchoMessageKind.success,
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(activeLibraryProvider);
    final libraries = ref.watch(librariesProvider);
    final pool = ref.watch(addressPoolProvider);
    final active = ref.watch(activeAddressProvider);
    final probes = ref.watch(probingAddressIdsProvider);
    final poolRoutes = pool.addresses
        .where((a) => a.libraryId == library?.id)
        .toList();
    final routes = poolRoutes.isEmpty
        ? library?.addresses ?? const <ServerAddress>[]
        : poolRoutes;
    final testing = routes.any((a) => probes.contains(a.id));
    final manual = routes.any((a) => a.isLocked);
    final fallback = ref.watch(autoFallbackProvider);
    final spacing = context.echoSpacing;
    return EchoSurface(
      key: const ValueKey('server-connection-menu'),
      level: EchoSurfaceLevel.floating,
      borderColor: context.echoColors.divider,
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          explicitChildNodes: true,
          label: '服务器连接',
          child: SingleChildScrollView(
            padding: EdgeInsets.all(spacing.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _MenuHeading(
                  title: '连接线路',
                  action: EchoButton.ghost(
                    label: testing ? '探测中…' : '测延迟',
                    leadingIcon: AppIcons.refresh,
                    onPressed: _working || testing || poolRoutes.isEmpty
                        ? null
                        : () => _run(() async => pool.probeAll()),
                  ),
                ),
                if (routes.isEmpty)
                  Padding(
                    padding: EdgeInsets.all(spacing.sm),
                    child: Text(
                      '暂无服务器线路',
                      style: context.echoTypography.metadata,
                    ),
                  )
                else ...[
                  _MenuRow(
                    icon: AppIcons.route,
                    title: '自动选择',
                    selected: !manual,
                    onPressed: _working || poolRoutes.isEmpty
                        ? null
                        : () => _run(pool.setAutoMode),
                  ),
                  for (final address in routes)
                    _MenuRow(
                      icon: AppIcons.signalTower,
                      iconColor: active?.id == address.id
                          ? context.echoColors.accent
                          : context.echoColors.muted,
                      title: address.label.trim().isEmpty
                          ? address.url
                          : address.label,
                      subtitle: [
                        serverRouteScope(address.url),
                        if (active?.id == address.id) '当前线路',
                      ].join(' · '),
                      selected: address.isLocked,
                      detail: probes.contains(address.id)
                          ? '探测中'
                          : _routeStatus(address),
                      detailColor:
                          !probes.contains(address.id) &&
                              address.status == ServerAddressStatus.failed
                          ? context.echoColors.error
                          : null,
                      onPressed: _working || poolRoutes.isEmpty
                          ? null
                          : () => _run(() => pool.setManualMode(address)),
                    ),
                ],
                if (manual)
                  _MenuRow(
                    icon: AppIcons.shield,
                    title: '线路自动回退',
                    subtitle: '手动线路不可用时切换至备用线路',
                    toggled: fallback,
                    trailing: EchoToggleIndicator(value: fallback),
                    onPressed: () => ref
                        .read(autoFallbackProvider.notifier)
                        .setEnabled(!fallback),
                  ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: spacing.xs,
                    vertical: spacing.xxs,
                  ),
                  child: const EchoDivider(),
                ),
                _MenuHeading(
                  title: '音乐库',
                  action: EchoButton.ghost(
                    label: '添加',
                    semanticLabel: '添加音乐库',
                    leadingIcon: AppIcons.add,
                    onPressed: _working
                        ? null
                        : () => Navigator.pop(context, '/login?add=true'),
                  ),
                ),
                if (libraries.isLoading && !libraries.hasValue)
                  const EchoSkeleton.line(height: 32)
                else if (libraries.hasError && !libraries.hasValue)
                  _MenuRow(
                    icon: AppIcons.refresh,
                    title: '重新读取音乐库',
                    onPressed: () => ref.invalidate(librariesProvider),
                  )
                else
                  for (final item
                      in libraries.valueOrNull ?? const <MusicLibrary>[])
                    Row(
                      children: [
                        Expanded(
                          child: _MenuRow(
                            icon: AppIcons.library,
                            title: item.name,
                            subtitle: item.username,
                            selected: item.id == library?.id,
                            onPressed: _working
                                ? null
                                : () {
                                    if (item.id == library?.id) {
                                      Navigator.pop(context);
                                    } else {
                                      _run(() => _switchLibrary(item));
                                    }
                                  },
                          ),
                        ),
                        EchoIconButton(
                          icon: AppIcons.edit,
                          iconSize: 18,
                          foregroundColor: context.echoColors.muted,
                          label: '编辑 ${item.name}',
                          onPressed: _working
                              ? null
                              : () => Navigator.pop(
                                  context,
                                  '/library/edit/${item.id}',
                                ),
                        ),
                      ],
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _routeStatus(ServerAddress address) => switch (address.status) {
    ServerAddressStatus.ok when address.lastLatencyMs != null =>
      '${address.lastLatencyMs} ms',
    ServerAddressStatus.ok => '连接正常',
    ServerAddressStatus.failed => '连接失败',
    ServerAddressStatus.unknown => '待检测',
  };
}

class _MenuHeading extends StatelessWidget {
  const _MenuHeading({required this.title, required this.action});

  final String title;
  final Widget action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(start: context.echoSpacing.xs),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Semantics(
            header: true,
            child: Text(title, style: context.echoTypography.title),
          ),
        ),
        Flexible(child: action),
      ],
    ),
  );
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.title,
    required this.onPressed,
    this.subtitle,
    this.iconColor,
    this.selected,
    this.toggled,
    this.detail,
    this.detailColor,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onPressed;
  final String? subtitle;
  final Color? iconColor;
  final bool? selected;
  final bool? toggled;
  final String? detail;
  final Color? detailColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final type = context.echoTypography;
    final checked = selected == true;
    return EchoPressable(
      selected: selected,
      toggled: toggled,
      semanticLabel: [
        title,
        if (toggled != null) toggled! ? '已开启' : '已关闭',
        if (subtitle?.isNotEmpty == true) subtitle!,
        if (detail != null) detail!,
      ].join('，'),
      onPressed: onPressed,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: spacing.xs,
          vertical: spacing.xs,
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: checked
                  ? BoxDecoration(
                      color: colors.accent.withValues(alpha: 0.10),
                      borderRadius: context.echoRadii.control,
                    )
                  : null,
              child: Icon(
                icon,
                size: 20,
                color: iconColor ?? (checked ? colors.accent : colors.muted),
              ),
            ),
            SizedBox(width: spacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: type.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (checked) ...[
                        SizedBox(width: spacing.xxs),
                        Icon(AppIcons.check, size: 16, color: colors.accent),
                      ],
                    ],
                  ),
                  if (subtitle?.isNotEmpty == true) ...[
                    SizedBox(height: spacing.xxs),
                    Text(subtitle!, style: type.metadata),
                  ],
                ],
              ),
            ),
            if (detail != null || trailing != null) ...[
              SizedBox(width: spacing.xs),
              trailing ??
                  Text(
                    detail!,
                    style: type.metadata.copyWith(color: detailColor),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}
