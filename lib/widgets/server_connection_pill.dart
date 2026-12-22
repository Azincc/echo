import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/design/echo_design.dart';
import '../core/network/server_route_scope.dart';
import '../data/models/music_library.dart';
import '../data/models/server_address.dart';
import '../features/settings/widgets/echo_settings_components.dart';
import '../providers/api_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/library_provider.dart';
import '../providers/server_availability_provider.dart';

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
    final library = ref.watch(
      activeLibraryProvider.select((lib) => (id: lib?.id, name: lib?.name)),
    );
    final route = ref.watch(
      activeAddressProvider.select((a) {
        if (a == null || a.libraryId != library.id) return null;
        final scope = serverRouteScope(a.url);
        return scope == '网络类型未知' && a.label.trim().isNotEmpty
            ? a.label.trim()
            : scope;
      }),
    );
    final colors = context.echoColors;
    final solid = EchoGlass.qualityOf(context) == null;
    final name = library.name ?? '未选择音乐库';
    final label = route == null ? name : '$name · $route';
    final content = Padding(
      key: const ValueKey('connection-pill-content'),
      padding: EdgeInsets.symmetric(
        horizontal: context.echoSpacing.sm,
        vertical: context.echoSpacing.xs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.signalTower, size: 14, color: colors.accent),
          SizedBox(width: context.echoSpacing.xxs),
          Flexible(child: _ConnectionLabel(label)),
          SizedBox(width: context.echoSpacing.xxs),
          AnimatedRotation(
            turns: _expanded ? 0.5 : 0,
            duration: context.echoMotion.resolve(
              context,
              context.echoMotion.state,
            ),
            child: Icon(AppIcons.chevronDown, size: 14, color: colors.muted),
          ),
        ],
      ),
    );
    // Only the solid fallback needs its own press tint and shrink. Its
    // compact face still has a full-height accessible target.
    final action = EchoPressable(
      borderRadius: context.echoRadii.pill,
      decoration: solid ? BoxDecoration(color: colors.surface) : null,
      feedbackAlignment: solid ? AlignmentDirectional.centerStart : null,
      scaleOnPress: solid,
      enableHaptics: true,
      semanticLabel: '$label，管理服务器连接',
      onPressed: _openMenu,
      child: solid ? KeyedSubtree(key: _capsuleKey, child: content) : content,
    );
    return Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      child: solid
          ? action
          : EchoGlassSurface(
              key: _capsuleKey,
              color: colors.surface,
              radius: context.echoInteraction.minimumTouchTarget / 2,
              interactive: true,
              child: action,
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
    final notice = switch (ref.watch(serverAvailabilityProvider).status) {
      ServerAvailability.offline => '当前离线',
      ServerAvailability.reconnecting => '正在重连服务器',
      ServerAvailability.unreachable => '无法连接服务器',
      _ => null,
    };
    final manual = routes.any((a) => a.isLocked);
    final fallback = ref.watch(autoFallbackProvider);
    final spacing = context.echoSpacing;
    return EchoGlassSurface(
      key: const ValueKey('server-connection-menu'),
      color: context.echoColors.surface,
      radius: context.echoRadii.scene.topLeft.x,
      kind: EchoGlassKind.sheet,
      clip: true,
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
                if (notice != null)
                  Padding(
                    padding: EdgeInsets.all(spacing.xs),
                    child: Text(notice, style: context.echoTypography.metadata),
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
                SizedBox(height: spacing.sm),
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
                      color: colors.selectionFill,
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
