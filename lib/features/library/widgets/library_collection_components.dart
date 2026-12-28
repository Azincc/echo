import 'package:flutter/material.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/album.dart';
import '../../../data/models/artist.dart';
import '../../../widgets/cover_art_image.dart';
import '../../../widgets/echo_artwork.dart';

class EchoAlbumTile extends StatelessWidget {
  const EchoAlbumTile({
    super.key,
    required this.album,
    required this.onPressed,
    this.heroTag,
    this.onLongPress,
    this.allowFullText = false,
  });

  final Album album;
  final Object? heroTag;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final bool allowFullText;

  @override
  Widget build(BuildContext context) {
    final artist = album.artist?.trim() ?? '';
    final semanticLabel = <String>[
      '专辑 ${album.name}',
      if (artist.isNotEmpty) artist,
      if (album.starred) '已收藏',
    ].join('，');

    return EchoPressable(
      semanticLabel: semanticLabel,
      onPressed: onPressed,
      onLongPress: onLongPress,
      minimumSize: const Size(96, 96),
      borderRadius: context.echoRadii.control,
      child: Padding(
        padding: EdgeInsets.only(bottom: context.echoSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  EchoArtwork(
                    coverArtId: album.coverArt,
                    semanticLabel: '${album.name} 封面',
                    heroTag: heroTag,
                    requestSize: 420,
                    borderRadius: context.echoRadii.control,
                  ),
                  if (album.starred)
                    PositionedDirectional(
                      start: context.echoSpacing.xs,
                      bottom: context.echoSpacing.xs,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: context.echoColors.surface,
                          borderRadius: context.echoRadii.pill,
                          border: Border.all(
                            color: context.echoColors.controlBoundary,
                          ),
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(context.echoSpacing.xxs),
                          child: Icon(
                            AppIcons.heart,
                            size: 16,
                            color: context.echoColors.error,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(height: context.echoSpacing.xs),
            Text(
              album.name,
              maxLines: allowFullText ? null : 2,
              overflow: allowFullText ? null : TextOverflow.ellipsis,
              style: context.echoTypography.title,
            ),
            if (artist.isNotEmpty) ...<Widget>[
              SizedBox(height: context.echoSpacing.xxs),
              Text(
                artist,
                maxLines: allowFullText ? null : 2,
                overflow: allowFullText ? null : TextOverflow.ellipsis,
                style: context.echoTypography.metadata.copyWith(
                  color: context.echoColors.muted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class EchoAlbumRow extends StatelessWidget {
  const EchoAlbumRow({
    super.key,
    required this.album,
    required this.onPressed,
    this.heroTag,
    this.onLongPress,
    this.contentPadding,
    this.borderRadius,
    this.allowFullText = true,
  });

  final Album album;
  final Object? heroTag;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry? contentPadding;
  final BorderRadius? borderRadius;
  final bool allowFullText;

  @override
  Widget build(BuildContext context) {
    final artist = album.artist?.trim() ?? '';
    return EchoPressable(
      semanticLabel: <String>[
        '专辑 ${album.name}',
        if (artist.isNotEmpty) artist,
        if (album.starred) '已收藏',
      ].join('，'),
      onPressed: onPressed,
      onLongPress: onLongPress,
      borderRadius: borderRadius ?? EchoCanvasGroupSlot.borderRadiusOf(context),
      minimumSize: Size(
        double.infinity,
        context.echoInteraction.expandedSongRowHeight,
      ),
      child: Padding(
        padding:
            contentPadding ??
            EdgeInsets.symmetric(
              horizontal: context.echoPageHorizontalPadding,
              vertical: context.echoSpacing.xs,
            ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            EchoArtwork(
              coverArtId: album.coverArt,
              semanticLabel: '${album.name} 封面',
              heroTag: heroTag,
              size: 72,
              requestSize: 240,
              borderRadius: context.echoRadii.detail,
            ),
            SizedBox(width: context.echoSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    album.name,
                    maxLines: allowFullText ? null : 2,
                    overflow: allowFullText
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                    style: context.echoTypography.title,
                  ),
                  if (artist.isNotEmpty) ...<Widget>[
                    SizedBox(height: context.echoSpacing.xxs),
                    Text(
                      artist,
                      maxLines: allowFullText ? null : 1,
                      overflow: allowFullText
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                      style: context.echoTypography.body.copyWith(
                        color: context.echoColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: context.echoSpacing.xs),
            if (album.starred)
              Icon(AppIcons.heart, size: 18, color: context.echoColors.error),
            SizedBox(width: context.echoSpacing.xs),
            Icon(
              AppIcons.chevronRight,
              size: 20,
              color: context.echoColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class EchoArtistRow extends StatelessWidget {
  const EchoArtistRow({
    super.key,
    required this.artist,
    required this.onPressed,
    this.heroTag,
    this.contentPadding,
    this.borderRadius,
  });

  final Artist artist;
  final Object? heroTag;
  final VoidCallback onPressed;
  final EdgeInsetsGeometry? contentPadding;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final albumCount = artist.albumCount;
    final artwork = ClipOval(child: _ArtistImage(artist: artist));
    return EchoPressable(
      semanticLabel: <String>[
        '歌手 ${artist.name}',
        if (albumCount != null) '$albumCount 张专辑',
      ].join('，'),
      onPressed: onPressed,
      borderRadius: borderRadius ?? EchoCanvasGroupSlot.borderRadiusOf(context),
      minimumSize: Size(
        double.infinity,
        context.echoInteraction.expandedSongRowHeight,
      ),
      child: Padding(
        padding:
            contentPadding ??
            EdgeInsets.symmetric(
              horizontal: context.echoPageHorizontalPadding,
              vertical: context.echoSpacing.xs,
            ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            if (heroTag != null)
              Hero(
                tag: heroTag!,
                transitionOnUserGestures: true,
                child: artwork,
              )
            else
              artwork,
            SizedBox(width: context.echoSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(artist.name, style: context.echoTypography.title),
                  if (albumCount != null) ...<Widget>[
                    SizedBox(height: context.echoSpacing.xxs),
                    Text(
                      '$albumCount 张专辑',
                      style: context.echoTypography.metadata.copyWith(
                        color: context.echoColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: context.echoSpacing.xs),
            Icon(
              AppIcons.chevronRight,
              size: 20,
              color: context.echoColors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistImage extends StatelessWidget {
  const _ArtistImage({required this.artist});

  final Artist artist;

  @override
  Widget build(BuildContext context) {
    final coverArt = artist.coverArt?.trim() ?? '';
    if (coverArt.isEmpty) {
      return ColoredBox(
        color: context.echoColors.raised,
        child: SizedBox.square(
          dimension: 56,
          child: Center(
            child: Icon(
              AppIcons.profile,
              size: 24,
              color: context.echoColors.muted,
            ),
          ),
        ),
      );
    }
    return CoverArtImage(
      coverArtId: coverArt,
      size: 56,
      requestSize: 192,
      semanticLabel: '${artist.name} 图片',
    );
  }
}

class EchoLibrarySectionLabel extends StatelessWidget {
  const EchoLibrarySectionLabel({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.echoColors.canvas,
          border: Border(bottom: BorderSide(color: context.echoColors.divider)),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.echoPageHorizontalPadding,
            vertical: context.echoSpacing.xs,
          ),
          child: Text(
            label,
            style: context.echoTypography.label.copyWith(
              color: context.echoColors.accent,
            ),
          ),
        ),
      ),
    );
  }
}

class EchoMediaListSkeleton extends StatelessWidget {
  const EchoMediaListSkeleton({super.key, this.circle = false, this.count = 8});

  final bool circle;
  final int count;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      itemCount: count,
      itemBuilder: (context, index) => Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.echoPageHorizontalPadding,
          vertical: context.echoSpacing.xs,
        ),
        child: Row(
          children: <Widget>[
            circle
                ? const EchoSkeleton.circle(size: 56)
                : EchoSkeleton(
                    width: 56,
                    height: 56,
                    borderRadius: context.echoRadii.detail,
                  ),
            SizedBox(width: context.echoSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  EchoSkeleton.line(width: 168 + (index % 3) * 24, height: 16),
                  SizedBox(height: context.echoSpacing.xs),
                  EchoSkeleton.line(width: 88 + (index % 2) * 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EchoAlbumGridSkeleton extends StatelessWidget {
  const EchoAlbumGridSkeleton({
    super.key,
    required this.columns,
    this.count = 8,
  });

  final int columns;
  final int count;

  @override
  Widget build(BuildContext context) {
    final inset = context.echoPageHorizontalPadding;
    final spacing = context.echoSpacing;
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(inset, spacing.xs, inset, spacing.lg),
      itemCount: (count / columns).ceil() + 1,
      itemBuilder: (context, row) => row == 0
          ? Padding(
              padding: EdgeInsets.only(bottom: spacing.md),
              child: const Align(
                alignment: AlignmentDirectional.centerStart,
                child: EchoSkeleton.line(width: 16, height: 14),
              ),
            )
          : Padding(
              padding: EdgeInsets.only(bottom: spacing.lg),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var slot = 0; slot < columns; slot++) ...[
                    if (slot > 0) SizedBox(width: spacing.sm),
                    Expanded(
                      child: (row - 1) * columns + slot >= count
                          ? const SizedBox.shrink()
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AspectRatio(
                                  aspectRatio: 1,
                                  child: EchoSkeleton(
                                    height: double.infinity,
                                    borderRadius: context.echoRadii.control,
                                  ),
                                ),
                                SizedBox(height: spacing.xs),
                                const EchoSkeleton.line(width: 120, height: 16),
                                SizedBox(height: spacing.xxs),
                                const EchoSkeleton.line(width: 72),
                              ],
                            ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
