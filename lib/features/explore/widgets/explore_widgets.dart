import 'package:flutter/material.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../providers/explore_provider.dart';
import '../../../widgets/cover_art_image.dart';
import 'explore_metadata_actions.dart';

class ExploreFilterOption<T> extends StatelessWidget {
  const ExploreFilterOption({
    super.key,
    required this.value,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final T value;
  final String label;
  final bool selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    return EchoPressable(
      semanticLabel: label,
      selected: selected,
      onPressed: () => onSelected(value),
      minimumSize: Size(
        context.echoInteraction.minimumTouchTarget,
        context.echoInteraction.minimumTouchTarget,
      ),
      borderRadius: context.echoRadii.control,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected
              ? colors.accent.withValues(alpha: 0.12)
              : colors.raised,
          borderRadius: context.echoRadii.control,
          border: Border.all(
            color: selected ? colors.accent : colors.controlBoundary,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.echoSpacing.sm,
            vertical: context.echoSpacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (selected) ...<Widget>[
                Icon(AppIcons.check, size: 18, color: colors.accent),
                SizedBox(width: context.echoSpacing.xxs),
              ],
              Text(
                label,
                style: context.echoTypography.label.copyWith(
                  color: selected ? colors.accent : colors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum ExploreRemoteDownloadState { idle, submitting, queued }

class ExploreRemoteSongRow extends StatelessWidget {
  const ExploreRemoteSongRow({
    super.key,
    required this.song,
    required this.selected,
    required this.selectionMode,
    required this.resolving,
    required this.downloadState,
    required this.onPressed,
    required this.onLongPress,
    required this.onToggleSelected,
    required this.onMorePressed,
    required this.onDownload,
    this.onMetadataLongPress,
    this.onPlayLocal,
  });

  final Song song;
  final bool selected;
  final bool selectionMode;
  final bool resolving;
  final ExploreRemoteDownloadState downloadState;
  final VoidCallback onPressed;
  final VoidCallback onLongPress;
  final VoidCallback onToggleSelected;
  final VoidCallback onMorePressed;
  final VoidCallback onDownload;
  final ExploreMetadataSearch? onMetadataLongPress;
  final VoidCallback? onPlayLocal;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final metadata = _songArtistAndAlbum(song);
    final background = selected
        ? colors.accent.withValues(alpha: 0.1)
        : Colors.transparent;

    return EchoPressable(
      semanticLabel: <String>[
        song.title,
        metadata,
        '远程试听',
        if (onPlayLocal != null) '已在我的曲库',
        if (selected) '已选择',
        if (resolving) '正在解析播放地址',
        if (downloadState == ExploreRemoteDownloadState.submitting) '正在提交导入',
        if (downloadState == ExploreRemoteDownloadState.queued) '已提交曲库导入',
      ].join('，'),
      semanticsMode: EchoPressableSemanticsMode.explicitChildren,
      selected: selected,
      onPressed: onPressed,
      onLongPress: onLongPress,
      minimumSize: const Size(double.infinity, 76),
      borderRadius: context.echoRadii.control,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: context.echoRadii.control,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: context.echoSpacing.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              ExcludeSemantics(child: _RemoteCover(song: song)),
              SizedBox(width: context.echoSpacing.sm),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(song.title, style: context.echoTypography.title),
                      SizedBox(height: context.echoSpacing.xxs),
                      _RemoteSongMetadata(
                        song: song,
                        onLongPress: selectionMode ? null : onMetadataLongPress,
                      ),
                      SizedBox(height: context.echoSpacing.xxs),
                      _InlineMetadata(
                        icon: AppIcons.headphones,
                        label: onPlayLocal == null ? '试听' : '试听 · 已在我的曲库',
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: context.echoSpacing.xs),
              if (selectionMode)
                EchoIconButton(
                  icon: selected ? AppIcons.checkCircle : AppIcons.radio,
                  label: selected ? '取消选择 ${song.title}' : '选择 ${song.title}',
                  selected: selected,
                  onPressed: onToggleSelected,
                )
              else if (resolving)
                Semantics(
                  liveRegion: true,
                  label: '正在解析 ${song.title}',
                  child: const SizedBox.square(
                    dimension: 48,
                    child: Center(child: EchoSkeleton.circle(size: 24)),
                  ),
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: context.echoSpacing.xxs,
                  children: <Widget>[
                    EchoIconButton(
                      icon: AppIcons.more,
                      label: '${song.title}，更多试听操作',
                      onPressed: onMorePressed,
                    ),
                    if (onPlayLocal != null)
                      EchoIconButton(
                        icon: AppIcons.playCircleOutline,
                        label: '播放本库版本 ${song.title}',
                        onPressed: onPlayLocal,
                      )
                    else
                      EchoContentReveal(
                        loading:
                            downloadState ==
                            ExploreRemoteDownloadState.submitting,
                        skeleton: _RemoteDownloadStatus(
                          songTitle: song.title,
                          submitting: true,
                        ),
                        child:
                            downloadState == ExploreRemoteDownloadState.queued
                            ? _RemoteDownloadStatus(
                                songTitle: song.title,
                                submitting: false,
                              )
                            : EchoIconButton(
                                icon: AppIcons.downloadOutline,
                                label: '导入 ${song.title} 到我的曲库',
                                onPressed: onDownload,
                              ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RemoteSongMetadata extends StatelessWidget {
  const _RemoteSongMetadata({required this.song, required this.onLongPress});

  final Song song;
  final ExploreMetadataSearch? onLongPress;

  @override
  Widget build(BuildContext context) {
    final artists = exploreArtistNames(song);
    final album = exploreAlbumName(song);
    final style = context.echoTypography.body.copyWith(
      color: context.echoColors.muted,
    );
    Widget name(String value, ExploreSearchType type) => GestureDetector(
      onLongPress: onLongPress == null ? null : () => onLongPress!(value, type),
      child: Text(value, style: style),
    );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (artists.isEmpty) Text('未知歌手', style: style),
        for (var index = 0; index < artists.length; index++) ...[
          if (index > 0) Text(' / ', style: style),
          name(artists[index], ExploreSearchType.artist),
        ],
        if (album != null) ...[
          Text(' · ', style: style),
          name(album, ExploreSearchType.album),
        ],
      ],
    );
  }
}

class _RemoteDownloadStatus extends StatelessWidget {
  const _RemoteDownloadStatus({
    required this.songTitle,
    required this.submitting,
  });

  final String songTitle;
  final bool submitting;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final label = submitting ? '正在导入 $songTitle 到我的曲库' : '$songTitle 已提交曲库导入';

    return Semantics(
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: context.echoInteraction.minimumTouchTarget,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.accent.withValues(alpha: 0.12),
              borderRadius: context.echoRadii.pill,
            ),
            child: Center(
              child: submitting
                  ? const EchoSkeleton.circle(size: 22)
                  : Icon(AppIcons.check, size: 22, color: colors.accent),
            ),
          ),
        ),
      ),
    );
  }
}

class ExploreSelectionBar extends StatelessWidget {
  const ExploreSelectionBar({
    super.key,
    required this.selectedCount,
    required this.downloading,
    required this.onCancel,
    required this.onDownload,
  });

  final int selectedCount;
  final bool downloading;
  final VoidCallback onCancel;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final count = Text(
      '已选 $selectedCount 首',
      style: context.echoTypography.title,
    );
    final actions = <Widget>[
      EchoButton.ghost(label: '取消选择', onPressed: onCancel),
      SizedBox(width: context.echoSpacing.xs),
      EchoContentReveal(
        loading: downloading,
        skeleton: Semantics(
          label: '正在提交选中的歌曲',
          liveRegion: true,
          child: EchoSkeleton(
            width: 108,
            height: context.echoInteraction.buttonHeight,
            borderRadius: context.echoRadii.control,
          ),
        ),
        child: EchoButton.primary(
          label: '导入选中',
          leadingIcon: AppIcons.downloadOutline,
          onPressed: onDownload,
        ),
      ),
    ];

    return EchoSurface(
      level: EchoSurfaceLevel.surface,
      borderRadius: BorderRadius.zero,
      borderColor: context.echoColors.divider,
      padding: EdgeInsets.fromLTRB(
        context.echoPageHorizontalPadding,
        context.echoSpacing.xs,
        context.echoPageHorizontalPadding,
        context.echoSpacing.xs,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stack =
              constraints.maxWidth < 380 ||
              MediaQuery.textScalerOf(context).scale(1) > 1.3;
          if (stack) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                count,
                SizedBox(height: context.echoSpacing.xs),
                Wrap(
                  spacing: context.echoSpacing.xs,
                  runSpacing: context.echoSpacing.xs,
                  children: actions,
                ),
              ],
            );
          }
          return Row(children: <Widget>[count, const Spacer(), ...actions]);
        },
      ),
    );
  }
}

class ExploreResultsLoading extends StatelessWidget {
  const ExploreResultsLoading({super.key, this.count = 6});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: EdgeInsets.only(bottom: context.echoSpacing.sm),
            child: Row(
              children: <Widget>[
                const EchoSkeleton(width: 52, height: 52),
                SizedBox(width: context.echoSpacing.sm),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      EchoSkeleton.line(width: 220, height: 16),
                      SizedBox(height: 8),
                      EchoSkeleton.line(width: 148, height: 12),
                    ],
                  ),
                ),
                SizedBox(width: context.echoSpacing.sm),
                const EchoSkeleton(width: 48, height: 48),
              ],
            ),
          ),
      ],
    );
  }
}

class ExplorePaginationState extends StatelessWidget {
  const ExplorePaginationState({
    super.key,
    this.error,
    required this.loading,
    required this.onRetry,
  });

  final String? error;
  final bool loading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (error != null && !loading) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: context.echoSpacing.md),
        child: Column(
          children: <Widget>[
            Text(
              error!,
              textAlign: TextAlign.center,
              style: context.echoTypography.body.copyWith(
                color: context.echoColors.error,
              ),
            ),
            SizedBox(height: context.echoSpacing.xs),
            EchoButton.secondary(
              label: '重试',
              leadingIcon: AppIcons.refresh,
              onPressed: onRetry,
            ),
          ],
        ),
      );
    }
    if (!loading) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.echoSpacing.md),
      child: Semantics(
        liveRegion: true,
        label: '正在加载更多结果',
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const EchoSkeleton.circle(size: 24),
            SizedBox(width: context.echoSpacing.xs),
            Text(
              '正在加载更多',
              style: context.echoTypography.body.copyWith(
                color: context.echoColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineMetadata extends StatelessWidget {
  const _InlineMetadata({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 15, color: context.echoColors.muted),
        SizedBox(width: context.echoSpacing.xxs),
        Text(
          label,
          style: context.echoTypography.metadata.copyWith(
            color: context.echoColors.muted,
          ),
        ),
      ],
    );
  }
}

class _RemoteCover extends StatelessWidget {
  const _RemoteCover({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: context.echoRadii.detail,
      child: CoverArtImage(
        coverArtId: song.artworkReference,
        size: 52,
        semanticLabel: '${song.title} 封面',
      ),
    );
  }
}

String _songArtistAndAlbum(Song song) {
  final artist = song.artist?.trim();
  final album = song.album?.trim();
  return <String>[
    artist == null || artist.isEmpty ? '未知歌手' : artist,
    if (album != null && album.isNotEmpty) album,
  ].join(' · ');
}
