import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../providers/explore_charts_provider.dart';
import 'explore_widgets.dart';

class ExploreChartsSliver extends ConsumerWidget {
  const ExploreChartsSliver({
    super.key,
    required this.onSongSelected,
    required this.onArtistLongPress,
  });

  final void Function(String title, String artist) onSongSelected;
  final ValueChanged<String> onArtistLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chart = ref.watch(selectedExploreChartProvider);
    final chartProvider = exploreChartSongsProvider(chart);
    final songs = ref.watch(chartProvider);
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: context.echoSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const EchoSectionHeader(
                  title: '热门歌曲榜',
                  description: 'iTunes Store · 点按歌曲搜索',
                ),
                SizedBox(height: context.echoSpacing.sm),
                Wrap(
                  spacing: context.echoSpacing.xs,
                  runSpacing: context.echoSpacing.xs,
                  children: [
                    for (final option in ExploreChart.values)
                      ExploreFilterOption(
                        value: option,
                        label: option.label,
                        selected: chart == option,
                        onSelected: (value) =>
                            ref
                                    .read(selectedExploreChartProvider.notifier)
                                    .state =
                                value,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        songs.when(
          skipLoadingOnReload: true,
          loading: () =>
              const SliverToBoxAdapter(child: ExploreResultsLoading(count: 4)),
          error: (_, _) => SliverToBoxAdapter(
            child: EchoErrorState(
              title: '榜单加载失败',
              description: '请重试，或切换到其他地区榜单。',
              actionLabel: '重试',
              onAction: () => ref.invalidate(chartProvider),
            ),
          ),
          data: (entries) => entries.isEmpty
              ? const SliverToBoxAdapter(
                  child: EchoEmptyState(
                    title: '榜单暂无歌曲',
                    description: '可以切换地区查看其他榜单。',
                    icon: AppIcons.music,
                  ),
                )
              : SliverList.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final song = entries[index];
                    return _ChartSongRow(
                      song: song,
                      onSearch: () => onSongSelected(song.title, song.artist),
                      onArtistLongPress: () => onArtistLongPress(song.artist),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _ChartSongRow extends StatelessWidget {
  const _ChartSongRow({
    required this.song,
    required this.onSearch,
    required this.onArtistLongPress,
  });

  final ExploreChartSong song;
  final VoidCallback onSearch;
  final VoidCallback onArtistLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final typography = context.echoTypography;
    final spacing = context.echoSpacing;
    return EchoPressable(
      semanticLabel: '第 ${song.rank} 名，搜索 ${song.title}，${song.artist}',
      semanticsMode: EchoPressableSemanticsMode.explicitChildren,
      onPressed: onSearch,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: spacing.xs,
          vertical: spacing.xs,
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: SizedBox(
                width: 40,
                child: Text(
                  song.rank.toString().padLeft(2, '0'),
                  textAlign: TextAlign.center,
                  style: typography.metadata.copyWith(
                    color: song.rank <= 3 ? colors.accent : colors.muted,
                  ),
                ),
              ),
            ),
            SizedBox(width: spacing.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Text(
                      song.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: typography.title,
                    ),
                  ),
                  EchoPressable(
                    semanticLabel: '${song.artist}，长按可复制或搜索歌手',
                    onPressed: onSearch,
                    onLongPress: onArtistLongPress,
                    feedbackAlignment: AlignmentDirectional.centerStart,
                    minimumSize: const Size(48, 30),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        song.artist,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: typography.body.copyWith(color: colors.muted),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: spacing.sm),
            ExcludeSemantics(
              child: Icon(AppIcons.search, size: 18, color: colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
