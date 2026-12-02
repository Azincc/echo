import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../providers/audio_cache_provider.dart';
import '../../../providers/download_provider.dart';
import '../../download/pages/download_manager_page.dart';
import '../widgets/echo_settings_components.dart';

class CacheManagementPage extends StatelessWidget {
  const CacheManagementPage({super.key});

  @override
  Widget build(BuildContext context) {
    return EchoScaffold(
      topBar: EchoTopBar.back(context: context, title: '缓存管理'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              context.echoPageHorizontalPadding,
              context.echoSpacing.sm,
              context.echoPageHorizontalPadding,
              context.echoSpacing.xxl + context.echoShellBottomObstruction,
            ),
            children: <Widget>[
              const _AudioCacheSection(),
              SizedBox(height: context.echoSpacing.xl),
              const _SupportingCacheSection(),
              SizedBox(height: context.echoSpacing.xl),
              const _DownloadDirectorySection(),
            ],
          ),
        ),
      ),
    );
  }
}

class _AudioCacheSection extends ConsumerWidget {
  const _AudioCacheSection();

  static const _limits = <(String, int)>[
    ('512 MB', 512 * 1024 * 1024),
    ('1 GB', 1 * 1024 * 1024 * 1024),
    ('2 GB', 2 * 1024 * 1024 * 1024),
    ('4 GB', 4 * 1024 * 1024 * 1024),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sizeAsync = ref.watch(audioCacheSizeProvider);
    final maxCacheSize = ref.watch(maxCacheSizeProvider);
    final currentBytes = sizeAsync.valueOrNull ?? 0;

    return EchoSettingsSection(
      title: '音频缓存',
      description: '临时保存播放过的音频以减少重复缓冲，不会影响已下载歌曲。',
      children: <Widget>[
        EchoSurface(
          level: EchoSurfaceLevel.raised,
          borderColor: context.echoColors.controlBoundary,
          padding: EdgeInsets.all(context.echoSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              sizeAsync.whenEchoContent(
                data: (size) {
                  final progress = maxCacheSize <= 0
                      ? 0.0
                      : (size / maxCacheSize).clamp(0.0, 1.0);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: context.echoColors.accent.withValues(
                                alpha: 0.12,
                              ),
                              borderRadius: context.echoRadii.control,
                            ),
                            child: SizedBox.square(
                              dimension: 40,
                              child: Center(
                                child: Icon(
                                  AppIcons.music,
                                  size: 20,
                                  color: context.echoColors.accent,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: context.echoSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  _formatBytes(size),
                                  style: context.echoTypography.headline
                                      .copyWith(
                                        fontFeatures: const <FontFeature>[
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                ),
                                SizedBox(height: context.echoSpacing.xxs),
                                Text(
                                  '上限 ${_formatBytes(maxCacheSize)}',
                                  style: context.echoTypography.metadata
                                      .copyWith(
                                        color: context.echoColors.muted,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          EchoButton.secondary(
                            label: '清理',
                            onPressed: currentBytes <= 0
                                ? null
                                : () => _confirmClear(
                                    context: context,
                                    title: '清除音频缓存',
                                    message: '确定要清除所有临时音频缓存吗？这不会删除已经下载的歌曲。',
                                    onConfirm: () async {
                                      await ref
                                          .read(audioCacheServiceProvider)
                                          .clearAllAudioCache();
                                      ref.invalidate(audioCacheSizeProvider);
                                    },
                                  ),
                          ),
                        ],
                      ),
                      SizedBox(height: context.echoSpacing.md),
                      EchoProgressBar(
                        value: progress,
                        height: 6,
                        semanticLabel: '音频缓存占用',
                      ),
                    ],
                  );
                },
                loading: () => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const EchoSkeleton.line(width: 160, height: 26),
                    SizedBox(height: context.echoSpacing.xs),
                    const EchoSkeleton.line(width: 112),
                    SizedBox(height: context.echoSpacing.md),
                    const EchoSkeleton(height: 6),
                  ],
                ),
                error: (error, stackTrace) => Row(
                  children: <Widget>[
                    Icon(AppIcons.error, color: context.echoColors.error),
                    SizedBox(width: context.echoSpacing.sm),
                    Expanded(
                      child: Text(
                        '无法计算音频缓存大小',
                        style: context.echoTypography.body,
                      ),
                    ),
                    EchoButton.ghost(
                      label: '重试',
                      onPressed: () => ref.invalidate(audioCacheSizeProvider),
                    ),
                  ],
                ),
              ),
              SizedBox(height: context.echoSpacing.md),
              const EchoDivider(),
              SizedBox(height: context.echoSpacing.sm),
              Text(
                '缓存空间上限',
                style: context.echoTypography.label.copyWith(
                  color: context.echoColors.muted,
                ),
              ),
              SizedBox(height: context.echoSpacing.xs),
              _CacheLimitBar(
                limits: _limits,
                selectedBytes: maxCacheSize,
                onSelected: (bytes) {
                  ref.read(maxCacheSizeProvider.notifier).set(bytes);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CacheLimitBar extends StatelessWidget {
  const _CacheLimitBar({
    required this.limits,
    required this.selectedBytes,
    required this.onSelected,
  });

  final List<(String, int)> limits;
  final int selectedBytes;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final motion = context.echoMotion;
    final duration = motion.resolve(context, motion.state);
    final selectedIndex = limits.indexWhere(
      (entry) => entry.$2 == selectedBytes,
    );
    final textScale = MediaQuery.textScalerOf(context).scale(1);

    if (textScale >= 1.45) {
      return Wrap(
        spacing: context.echoSpacing.xs,
        runSpacing: context.echoSpacing.xs,
        children: <Widget>[
          for (final limit in limits)
            EchoButton(
              label: limit.$1,
              variant: limit.$2 == selectedBytes
                  ? EchoButtonVariant.primary
                  : EchoButtonVariant.secondary,
              semanticLabel:
                  '缓存上限 ${limit.$1}${limit.$2 == selectedBytes ? '，已选择' : ''}',
              onPressed: () => onSelected(limit.$2),
            ),
        ],
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: context.echoRadii.pill,
        border: Border.all(color: colors.controlBoundary),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = constraints.maxWidth / limits.length;
            return SizedBox(
              height: 42,
              child: Stack(
                children: <Widget>[
                  if (selectedIndex >= 0)
                    AnimatedPositionedDirectional(
                      duration: duration,
                      curve: motion.easeOut,
                      start: selectedIndex * itemWidth,
                      top: 0,
                      bottom: 0,
                      width: itemWidth,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.accent.withValues(alpha: 0.16),
                          borderRadius: context.echoRadii.pill,
                          border: Border.all(
                            color: colors.accent.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                    ),
                  Row(
                    children: <Widget>[
                      for (var index = 0; index < limits.length; index++)
                        Expanded(
                          child: EchoPressable(
                            semanticLabel:
                                '缓存上限 ${limits[index].$1}${index == selectedIndex ? '，已选择' : ''}',
                            selected: index == selectedIndex,
                            enableHaptics: true,
                            minimumSize: const Size(0, 42),
                            borderRadius: context.echoRadii.pill,
                            onPressed: () => onSelected(limits[index].$2),
                            child: Center(
                              child: Text(
                                limits[index].$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.echoTypography.label.copyWith(
                                  color: index == selectedIndex
                                      ? colors.accent
                                      : colors.muted,
                                  fontWeight: index == selectedIndex
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SupportingCacheSection extends ConsumerWidget {
  const _SupportingCacheSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final imageSizeAsync = ref.watch(imageCacheSizeProvider);
    final lyricsCountAsync = ref.watch(lyricsCacheCountProvider);

    final imageBytes = imageSizeAsync.valueOrNull;
    final lyricsCount = lyricsCountAsync.valueOrNull;

    return EchoSettingsSection(
      title: '图片与歌词缓存',
      description: '清理后会在下次浏览或播放时按需重新获取。',
      children: <Widget>[
        _CacheResourceRow(
          icon: AppIcons.image,
          title: '封面与图片资源',
          statusText: imageSizeAsync.when(
            data: _formatBytes,
            loading: () => '正在统计…',
            error: (_, _) => '统计失败',
          ),
          hasError: imageSizeAsync.hasError,
          canClear: imageBytes != null && imageBytes > 0,
          onRetry: () => ref.invalidate(imageCacheSizeProvider),
          onClear: () => _confirmClear(
            context: context,
            title: '清除图片缓存',
            message: '确定要清除所有封面与图片缓存吗？下次浏览时会自动重新加载。',
            onConfirm: () async {
              await ref.read(audioCacheServiceProvider).clearImageCache();
              ref.invalidate(imageCacheSizeProvider);
            },
          ),
        ),
        SizedBox(height: context.echoSpacing.xs),
        _CacheResourceRow(
          icon: AppIcons.lyrics,
          title: '同步歌词缓存',
          statusText: lyricsCountAsync.when(
            data: (count) => '$count 条歌词',
            loading: () => '正在统计…',
            error: (_, _) => '统计失败',
          ),
          hasError: lyricsCountAsync.hasError,
          canClear: lyricsCount != null && lyricsCount > 0,
          onRetry: () => ref.invalidate(lyricsCacheCountProvider),
          onClear: () => _confirmClear(
            context: context,
            title: '清除歌词缓存',
            message: '确定要清除所有已缓存的歌词吗？下次播放歌曲时会重新获取。',
            onConfirm: () async {
              await ref.read(audioCacheServiceProvider).clearLyricsCache();
              ref.invalidate(lyricsCacheCountProvider);
            },
          ),
        ),
      ],
    );
  }
}

class _CacheResourceRow extends StatelessWidget {
  const _CacheResourceRow({
    required this.icon,
    required this.title,
    required this.statusText,
    required this.hasError,
    required this.canClear,
    required this.onRetry,
    required this.onClear,
  });

  final IconData icon;
  final String title;
  final String statusText;
  final bool hasError;
  final bool canClear;
  final VoidCallback onRetry;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;

    return EchoSurface(
      level: EchoSurfaceLevel.surface,
      borderColor: colors.divider,
      borderRadius: context.echoRadii.control,
      padding: EdgeInsets.symmetric(
        horizontal: spacing.sm,
        vertical: spacing.xs,
      ),
      child: Row(
        children: <Widget>[
          SizedBox.square(
            dimension: 40,
            child: Center(child: Icon(icon, size: 22, color: colors.accent)),
          ),
          SizedBox(width: spacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: context.echoTypography.title),
                SizedBox(height: spacing.xxs),
                Text(
                  statusText,
                  style: context.echoTypography.metadata.copyWith(
                    color: hasError ? colors.error : colors.muted,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: spacing.sm),
          if (hasError)
            EchoButton.ghost(label: '重试', onPressed: onRetry)
          else
            EchoButton.secondary(
              label: '清理',
              semanticLabel: '清理$title',
              onPressed: canClear ? onClear : null,
            ),
        ],
      ),
    );
  }
}

class _DownloadDirectorySection extends ConsumerWidget {
  const _DownloadDirectorySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloadedAsync = ref.watch(downloadedSongsProvider);
    final value = downloadedAsync.when(
      data: (songs) => '${songs.length} 首',
      loading: () => null,
      error: (error, stackTrace) => '读取失败',
    );

    return EchoSettingsSection(
      title: '本地离线歌曲',
      description: '主动下载的歌曲独立保存，不受临时缓存淘汰与清理影响。',
      children: <Widget>[
        EchoSettingRow(
          icon: AppIcons.folderOpen,
          title: '管理下载与保存目录',
          value: value,
          description: '查看已下载歌曲、传输队列与本地存储位置',
          onPressed: () => Navigator.of(context).push<void>(
            EchoPageRoute<void>(
              context: context,
              builder: (context) => const DownloadManagerPage(),
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> _confirmClear({
  required BuildContext context,
  required String title,
  required String message,
  required Future<void> Function() onConfirm,
}) async {
  final confirmed = await showEchoBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheetContext) => EchoBottomSheet(
      title: title,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(message, style: sheetContext.echoTypography.body),
            SizedBox(height: sheetContext.echoSpacing.lg),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: sheetContext.echoSpacing.xs,
              runSpacing: sheetContext.echoSpacing.xs,
              children: <Widget>[
                EchoButton.secondary(
                  label: '取消',
                  onPressed: () => Navigator.of(sheetContext).pop(false),
                ),
                EchoButton.destructive(
                  label: '清除',
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (confirmed != true) return;

  await onConfirm();
  if (context.mounted) {
    ToastNotifier.show('$title 完成', kind: EchoMessageKind.success);
  }
}

String _formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = <String>['B', 'KB', 'MB', 'GB'];
  var unitIndex = 0;
  var size = bytes.toDouble();
  while (size >= 1024 && unitIndex < units.length - 1) {
    size /= 1024;
    unitIndex++;
  }
  return '${size.toStringAsFixed(unitIndex == 0 ? 0 : 1)} ${units[unitIndex]}';
}
