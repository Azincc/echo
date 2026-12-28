import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/design/echo_design.dart';
import '../data/models/song.dart';
import '../providers/player_provider.dart';
import 'echo_artwork.dart';
import 'echo_metadata_line.dart';
import 'playing_indicator.dart';

enum EchoSongRowVariant { albumTrack, standard, topRank }

/// A media-first song row with explicit playback and availability states.
class EchoSongRow extends StatelessWidget {
  const EchoSongRow({
    super.key,
    required this.song,
    this.index = 0,
    this.variant = EchoSongRowVariant.standard,
    this.rank,
    this.coverArtId,
    this.loadArtwork = true,
    this.contentPadding,
    this.borderRadius,
    this.onPressed,
    this.onLongPress,
    this.onMorePressed,
    this.moreSemanticLabel,
    this.selectionMode = false,
    this.selected = false,
    this.onToggleSelected,
    this.isCurrent = false,
    this.isPlaying = false,
    this.prominentCurrent = false,
    this.isDownloaded = false,
    this.isFavorite,
    this.isPreview,
  });

  static const double _coverSize = 48;
  static const double _numberWidth = 36;

  final Song song;
  final int index;
  final EchoSongRowVariant variant;
  final int? rank;
  final String? coverArtId;
  final bool loadArtwork;
  final EdgeInsetsGeometry? contentPadding;
  final BorderRadius? borderRadius;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final VoidCallback? onMorePressed;
  final String? moreSemanticLabel;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onToggleSelected;
  final bool isCurrent;
  final bool isPlaying;
  final bool prominentCurrent;
  final bool isDownloaded;
  final bool? isFavorite;
  final bool? isPreview;

  bool get _favorite => isFavorite ?? song.starred;
  bool get _preview => isPreview ?? song.isPreview;

  @override
  Widget build(BuildContext context) {
    final artist = song.artist?.trim();
    final artistText = artist != null && artist.isNotEmpty ? artist : '-';
    final selectionAction = onToggleSelected ?? onPressed;
    final mainAction = selectionMode ? selectionAction : onPressed;
    final mainLongPress = selectionMode ? selectionAction : onLongPress;
    final moreAction = selectionMode ? null : onMorePressed ?? onLongPress;
    final semanticLabel = selectionMode
        ? <String>[
            song.title,
            artistText,
            song.durationString,
            if (selected) '已选择',
          ].join('，')
        : _buildSemanticLabel(context, artistText);
    final metrics = context.echoInteraction;
    final spacing = context.echoSpacing;
    final slot = EchoCanvasGroupSlot.maybeOf(context);
    final grouped = slot != null;
    final padding =
        contentPadding?.resolve(Directionality.of(context)) ??
        EdgeInsets.symmetric(
          horizontal: spacing.md,
          vertical: (metrics.songRowHeight - metrics.minimumTouchTarget) / 2,
        );
    // Keep the content aligned to the page gutter, but put the last few
    // pixels of that gutter inside the row's shared feedback surface. Inside
    // a grouped card, keep the entire inset within the row so highlights reach
    // the card boundary cleanly.
    final inset = grouped
        ? padding
        : padding
              .clamp(EdgeInsets.zero, EdgeInsets.all(spacing.xs))
              .resolve(Directionality.of(context));
    final margin = padding - inset;
    final height =
        (grouped
                ? metrics.songRowHeight +
                      (inset.vertical - spacing.xs).clamp(0.0, double.infinity)
                : metrics.songRowHeight - margin.vertical)
            .clamp(
              metrics.minimumTouchTarget + (grouped ? 0 : inset.vertical),
              double.infinity,
            );
    final rowRadius =
        borderRadius ??
        EchoCanvasGroupSlot.borderRadiusOf(context) ??
        context.echoRadii.control;
    final leading = _buildLeading(context);
    final Widget? trailing;
    if (selectionMode && selectionAction != null) {
      trailing = EchoIconButton(
        icon: selected ? AppIcons.checkCircle : AppIcons.radio,
        label: selected ? '取消选择 ${song.title}' : '选择 ${song.title}',
        selected: selected,
        backgroundColor: Colors.transparent,
        onPressed: selectionAction,
      );
    } else if (moreAction != null) {
      trailing = EchoIconButton(
        icon: AppIcons.more,
        label: moreSemanticLabel ?? '${song.title}，更多操作',
        onPressed: moreAction,
      );
    } else {
      trailing = null;
    }

    final decoration = BoxDecoration(
      color: selectionMode && selected
          ? context.echoColors.selectionFill
          : isCurrent && !selectionMode
          ? context.echoColors.ink.withValues(
              alpha: prominentCurrent ? .15 : .085,
            )
          : Colors.transparent,
      borderRadius: rowRadius,
    );
    final content = Padding(
      padding: inset,
      child: Row(
        children: [
          if (leading != null) ...[leading, SizedBox(width: spacing.sm)],
          Expanded(child: _buildDetails(context, artistText)),
          if (trailing != null)
            SizedBox(width: spacing.xs + metrics.minimumTouchTarget),
        ],
      ),
    );
    final selectedState = selectionMode ? selected : (isCurrent ? true : null);
    final main = mainAction != null || mainLongPress != null
        ? EchoPressable(
            semanticLabel: semanticLabel,
            selected: selectedState,
            onPressed: mainAction,
            onLongPress: mainLongPress,
            minimumSize: Size(0, height),
            borderRadius: rowRadius,
            decoration: decoration,
            child: content,
          )
        : Semantics(
            container: true,
            selected: selectedState,
            label: semanticLabel,
            excludeSemantics: true,
            child: Container(
              constraints: BoxConstraints(minHeight: height),
              decoration: decoration,
              child: content,
            ),
          );

    return Padding(
      padding: margin,
      child: trailing == null
          ? main
          : Stack(
              fit: StackFit.passthrough,
              children: [
                main,
                // A sibling wins hit testing before the row. Pressing the
                // menu must not light up or activate the song underneath.
                Positioned.fill(
                  child: Padding(
                    padding: inset,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: trailing,
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildDetails(BuildContext context, String artistText) {
    final showFullText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final rowStyle = context.echoAppearance.songRowStyle;
    // Large text always keeps the full, wrapping layout regardless of style.
    final compact = rowStyle == EchoSongRowStyle.minimal && !showFullText;
    final statusMarkers = <Widget>[
      if (_favorite)
        const _SongStatusMarker(icon: AppIcons.heart, label: '已收藏'),
      if (isDownloaded)
        const _SongStatusMarker(icon: AppIcons.download, label: '已下载'),
      if (_preview) const _SongStatusMarker(icon: AppIcons.cloud, label: '试听'),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          song.title,
          maxLines: compact ? 1 : (showFullText ? null : 2),
          overflow: showFullText ? TextOverflow.visible : TextOverflow.ellipsis,
          style: context.echoTypography.title.copyWith(
            color: isCurrent
                ? context.echoColors.accent
                : context.echoColors.ink,
          ),
        ),
        SizedBox(height: context.echoSpacing.xxs),
        EchoMetadataLine(
          items: <String?>[
            artistText,
            if (rowStyle == EchoSongRowStyle.detailed) song.album,
            if (rowStyle != EchoSongRowStyle.minimal) song.durationString,
            if (rowStyle == EchoSongRowStyle.detailed) _qualityLabel(song),
          ],
          maxLines: compact ? 1 : (showFullText ? null : 2),
        ),
        if (statusMarkers.isNotEmpty) ...<Widget>[
          SizedBox(height: context.echoSpacing.xxs),
          ExcludeSemantics(
            child: Wrap(
              spacing: context.echoSpacing.sm,
              runSpacing: context.echoSpacing.xxs,
              children: statusMarkers,
            ),
          ),
        ],
      ],
    );
  }

  Widget? _buildLeading(BuildContext context) {
    return switch (variant) {
      EchoSongRowVariant.standard
          when context.echoAppearance.songRowStyle ==
              EchoSongRowStyle.minimal =>
        isCurrent
            ? PlayingIndicator(
                isPlaying: isPlaying,
                size: 20,
                color: context.echoColors.accent,
              )
            : null,
      EchoSongRowVariant.standard => SizedBox.square(
        dimension: _coverSize,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned.fill(
              child: EchoArtwork(
                coverArtId: loadArtwork
                    ? coverArtId ?? song.artworkReference
                    : null,
                semanticLabel: '${song.title} 封面',
                requestSize: 192,
                borderRadius: context.echoRadii.detail,
              ),
            ),
            if (prominentCurrent && isCurrent)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: context.echoRadii.detail,
                    color: Colors.black.withValues(alpha: .48),
                  ),
                  child: Center(
                    child: PlayingIndicator(
                      isPlaying: isPlaying,
                      size: 26,
                      color: Colors.white,
                    ),
                  ),
                ),
              )
            else
              PositionedDirectional(
                end: -2,
                bottom: -2,
                child: AnimatedSwitcher(
                  duration: context.echoMotion.resolve(
                    context,
                    context.echoMotion.feedback,
                  ),
                  child: isCurrent
                      ? _CurrentPlayingBadge(
                          isPlaying: isPlaying,
                          background: context.echoColors.accent,
                          foreground: context.echoColors.onAccent,
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
      EchoSongRowVariant.albumTrack => _NumberLeading(
        value: song.track ?? index + 1,
        isCurrent: isCurrent,
        isPlaying: isPlaying,
      ),
      EchoSongRowVariant.topRank => _NumberLeading(
        value: rank ?? index + 1,
        isCurrent: isCurrent,
        isPlaying: isPlaying,
        prominent: true,
      ),
    };
  }

  String _buildSemanticLabel(BuildContext context, String artistText) {
    final rowStyle = context.echoAppearance.songRowStyle;
    return <String>[
      if (isCurrent) isPlaying ? '正在播放' : '当前歌曲，已暂停',
      song.title,
      artistText,
      if (rowStyle == EchoSongRowStyle.detailed &&
          song.album?.trim().isNotEmpty == true)
        song.album!.trim(),
      song.durationString,
      if (rowStyle == EchoSongRowStyle.detailed && _qualityLabel(song) != null)
        _qualityLabel(song)!,
      if (_favorite) '已收藏',
      if (isDownloaded) '已下载',
      if (_preview) '试听',
    ].join('，');
  }
}

/// The stream facts a detailed row shows next to artist, album, and duration.
String? _qualityLabel(Song song) {
  final parts = <String>[
    if (song.suffix?.trim().isNotEmpty == true)
      song.suffix!.trim().toUpperCase(),
    if (song.bitRate != null && song.bitRate! > 0) '${song.bitRate} kbps',
    if (song.bitDepth != null && song.bitDepth! > 0) '${song.bitDepth} bit',
    if (song.samplingRate != null && song.samplingRate! > 0)
      '${(song.samplingRate! / 1000).toStringAsFixed(song.samplingRate! % 1000 == 0 ? 0 : 1)} kHz',
  ];
  return parts.isEmpty ? null : parts.join(' ');
}

class _NumberLeading extends StatelessWidget {
  const _NumberLeading({
    required this.value,
    required this.isCurrent,
    required this.isPlaying,
    this.prominent = false,
  });

  final int value;
  final bool isCurrent;
  final bool isPlaying;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: EchoSongRow._numberWidth,
      child: Center(
        child: isCurrent
            ? PlayingIndicator(
                isPlaying: isPlaying,
                size: 20,
                color: context.echoColors.accent,
              )
            : Text(
                '$value',
                textAlign: TextAlign.center,
                style:
                    (prominent
                            ? context.echoTypography.title
                            : context.echoTypography.metadata)
                        .copyWith(
                          color: context.echoColors.muted,
                          fontWeight: prominent ? FontWeight.w700 : null,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
              ),
      ),
    );
  }
}

class _CurrentPlayingBadge extends StatelessWidget {
  const _CurrentPlayingBadge({
    required this.isPlaying,
    required this.background,
    required this.foreground,
  });

  final Color background;
  final Color foreground;
  final bool isPlaying;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: context.echoRadii.pill,
        border: Border.all(color: context.echoColors.surface, width: 2),
      ),
      child: SizedBox.square(
        dimension: 20,
        child: Center(
          child: PlayingIndicator(
            isPlaying: isPlaying,
            size: 12,
            color: foreground,
          ),
        ),
      ),
    );
  }
}

class _SongStatusMarker extends StatelessWidget {
  const _SongStatusMarker({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 14, color: context.echoColors.muted),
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

/// Backwards-compatible variants used by existing library pages.
enum SongListItemVariant { albumTrack, standard }

// Drop position ticks before notifying the mounted library rows.
final _listPlaybackProvider = Provider.autoDispose(
  (ref) => ref.watch(
    playerProvider.select(
      (state) => (id: state.currentSong?.id, playing: state.isPlaying),
    ),
  ),
);

/// Compatibility wrapper for call sites that still use [SongListItem].
class SongListItem extends ConsumerWidget {
  const SongListItem({
    super.key,
    required this.song,
    required this.index,
    required this.variant,
    this.coverArtId,
    this.loadArtwork = true,
    this.contentPadding,
    this.onTap,
    this.onLongPress,
    this.onMorePressed,
    this.selectionMode = false,
    this.selected = false,
    this.onToggleSelected,
    this.isCurrent,
    this.isPlaying = false,
    this.isDownloaded = false,
    this.isFavorite,
    this.isPreview,
  });

  final Song song;
  final int index;
  final SongListItemVariant variant;
  final String? coverArtId;
  final bool loadArtwork;
  final EdgeInsetsGeometry? contentPadding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMorePressed;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onToggleSelected;
  final bool? isCurrent;
  final bool isPlaying;
  final bool isDownloaded;
  final bool? isFavorite;
  final bool? isPreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = switch (isCurrent) {
      true => isPlaying,
      false => null,
      null => ref.watch(
        _listPlaybackProvider.select(
          (playback) => playback.id == song.id ? playback.playing : null,
        ),
      ),
    };
    return EchoSongRow(
      song: song,
      index: index,
      variant: switch (variant) {
        SongListItemVariant.albumTrack => EchoSongRowVariant.albumTrack,
        SongListItemVariant.standard => EchoSongRowVariant.standard,
      },
      coverArtId: coverArtId,
      loadArtwork: loadArtwork,
      contentPadding: contentPadding,
      onPressed: onTap,
      onLongPress: onLongPress,
      onMorePressed: onMorePressed,
      selectionMode: selectionMode,
      selected: selected,
      onToggleSelected: onToggleSelected,
      isCurrent: playing != null,
      isPlaying: playing ?? false,
      isDownloaded: isDownloaded,
      isFavorite: isFavorite,
      isPreview: isPreview,
    );
  }
}
