import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/listening_time_provider.dart';
import '../../../providers/offline_download_provider.dart';
import '../../../providers/song_history_provider.dart';
import '../../download/pages/download_manager_page.dart';
import '../../offline/pages/offline_download_status_page.dart';
import '../../settings/pages/playback_stats_page.dart';

Future<void> refreshLibraryListeningStats(WidgetRef ref) async {
  final libraryId = ref.read(activeLibraryProvider)?.id;
  if (libraryId == null) return;
  await Future.wait([
    ref.refresh(weeklyListeningTimeProvider(libraryId).future),
    ref.refresh(songHistoryProvider(libraryId).future),
  ]);
}

class LibraryListeningStatsBar extends ConsumerWidget {
  const LibraryListeningStatsBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraryId = ref.watch(
      activeLibraryProvider.select((library) => library?.id),
    );
    final weeklyTime = libraryId == null
        ? null
        : ref.watch(weeklyListeningTimeProvider(libraryId)).valueOrNull;
    final recentCount = libraryId == null
        ? null
        : ref.watch(
            songHistoryProvider(
              libraryId,
            ).select((history) => history.valueOrNull?.length),
          );
    final time = _formatListeningTime(weeklyTime);
    final recent = recentCount == null ? '—' : '$recentCount 首';
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    return EchoCanvasGroup(
      child: EchoPressable(
        borderRadius: context.echoRadii.scene,
        semanticLabel:
            '听歌统计，本周聆听 ${weeklyTime == null ? '暂无数据' : time}，本机最近听过 ${recentCount == null ? '暂无数据' : recent}',
        onPressed: () => _open(context, const PlaybackStatsPage()),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.echoSpacing.md,
            vertical: spacing.lg,
          ),
          child: Row(
            children: [
              if (MediaQuery.sizeOf(context).width >= 370 &&
                  MediaQuery.textScalerOf(context).scale(1) <= 1.2) ...[
                Icon(
                  AppIcons.headphones,
                  size: 30,
                  color: context.echoColors.ink,
                ),
                SizedBox(width: spacing.sm),
              ],
              Expanded(
                child: _Metric(label: '本周聆听', value: time),
              ),
              SizedBox(width: context.echoSpacing.sm),
              Expanded(
                child: _Metric(label: '最近听过', value: recent),
              ),
              Icon(AppIcons.chevronRight, color: colors.muted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

String _formatListeningTime(Duration? time) {
  if (time == null) return '—';
  if (time > Duration.zero && time.inMinutes == 0) return '不足 1 分钟';
  if (time.inHours == 0) return '${time.inMinutes} 分钟';
  final minutes = time.inMinutes.remainder(60);
  return minutes == 0 ? '${time.inHours} 小时' : '${time.inHours} 小时 $minutes 分';
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: context.echoTypography.metadata.copyWith(
          color: context.echoColors.muted,
        ),
      ),
      SizedBox(height: context.echoSpacing.xxs),
      Text(
        value,
        style: context.echoTypography.title.copyWith(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

class LibraryDownloadsSection extends ConsumerWidget {
  const LibraryDownloadsSection({super.key, this.showHeading = true});

  final bool showHeading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(activeDownloadCountProvider).valueOrNull ?? 0;
    final offline = ref.watch(
      offlineDownloadSummaryProvider.select((summary) => summary.active),
    );
    final entries = [
      _DownloadRow(
        title: '本机下载',
        subtitle: '离线收听本机已保存的歌曲',
        icon: AppIcons.downloadOutline,
        count: downloads,
        onPressed: () => _open(context, const DownloadManagerPage()),
      ),
      _DownloadRow(
        title: '曲库导入',
        subtitle: '查看导入服务器曲库的进度与结果',
        icon: AppIcons.downloadCloud,
        count: offline,
        onPressed: () => _open(context, const OfflineDownloadStatusPage()),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeading) ...[
          const EchoSectionHeader(title: '下载与导入'),
          SizedBox(height: context.echoSpacing.sm),
        ],
        EchoCanvasGroup(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 315 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.15) {
                return Column(children: EchoCanvasGroup.wrapChildren(entries));
              }
              final corner = context.echoRadii.scene.topLeft;
              final direction = Directionality.of(context);
              return Row(
                children: [
                  for (var i = 0; i < entries.length; i++) ...[
                    if (i > 0)
                      SizedBox(
                        height: 24,
                        child: VerticalDivider(
                          width: 1,
                          color: context.echoColors.divider,
                        ),
                      ),
                    Expanded(
                      child: EchoCanvasGroupSlot(
                        borderRadius: BorderRadiusDirectional.horizontal(
                          start: i == 0 ? corner : Radius.zero,
                          end: i == entries.length - 1 ? corner : Radius.zero,
                        ).resolve(direction),
                        child: entries[i],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DownloadRow extends StatelessWidget {
  const _DownloadRow({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.count,
    required this.onPressed,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final colors = context.echoColors;
      final spacing = context.echoSpacing;
      final label = [title, subtitle, if (count > 0) '$count 项进行中'].join('，');
      if (constraints.maxWidth < 280 &&
          MediaQuery.textScalerOf(context).scale(1) <= 1.15) {
        return EchoPressable(
          semanticLabel: label,
          onPressed: onPressed,
          borderRadius:
              EchoCanvasGroupSlot.borderRadiusOf(context) ??
              context.echoRadii.surface,
          child: Padding(
            padding: EdgeInsets.all(spacing.sm),
            child: Row(
              children: [
                Icon(icon, color: colors.ink, size: 22),
                SizedBox(width: spacing.xs),
                Expanded(
                  child: Text(
                    title,
                    style: context.echoTypography.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (count > 0)
                  Badge(
                    backgroundColor: colors.primaryFill,
                    textColor: colors.onPrimaryFill,
                    label: Text(count > 99 ? '99+' : '$count'),
                  )
                else
                  Icon(AppIcons.chevronRight, size: 18, color: colors.muted),
              ],
            ),
          ),
        );
      }
      return EchoActionRow(
        icon: icon,
        title: title,
        subtitle: subtitle,
        semanticLabel: label,
        onPressed: onPressed,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (count > 0) ...[
              Container(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * 0.34,
                ),
                decoration: BoxDecoration(
                  color: context.echoColors.ink.withValues(alpha: 0.08),
                  borderRadius: context.echoRadii.pill,
                  border: Border.all(color: context.echoColors.divider),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.echoSpacing.xs,
                    vertical: context.echoSpacing.xxs,
                  ),
                  child: Text(
                    '$count 项进行中',
                    textAlign: TextAlign.center,
                    style: context.echoTypography.label.copyWith(
                      color: context.echoColors.ink,
                    ),
                  ),
                ),
              ),
              SizedBox(width: context.echoSpacing.xs),
            ],
            Icon(
              AppIcons.chevronRight,
              color: context.echoColors.muted,
              size: 20,
            ),
          ],
        ),
      );
    },
  );
}

void _open(BuildContext context, Widget page) {
  Navigator.of(
    context,
  ).push<void>(EchoPageRoute<void>(context: context, builder: (_) => page));
}
