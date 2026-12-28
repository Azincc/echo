import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/album.dart';
import '../../../data/models/song.dart';
import '../../../providers/home_pins_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/echo_artwork.dart';
import '../../../widgets/song_list_item.dart';
import '../../library/widgets/library_collection_components.dart';

class DiscoverSongTile extends ConsumerStatefulWidget {
  const DiscoverSongTile({
    super.key,
    required this.song,
    this.number,
    required this.onPressed,
    required this.onOpenActions,
    this.onLongPress,
  });

  final Song song;
  final int? number;
  final FutureOr<void> Function() onPressed;
  final VoidCallback onOpenActions;
  final VoidCallback? onLongPress;

  @override
  ConsumerState<DiscoverSongTile> createState() => _DiscoverSongTileState();
}

class _DiscoverSongTileState extends ConsumerState<DiscoverSongTile> {
  String? _startingId;

  Future<void> _onPressed() async {
    final id = widget.song.id;
    if (ref.read(songRowPlayback(id)) != null) {
      await ref.read(playerProvider.notifier).togglePlayPause();
      return;
    }
    // Until the outgoing track fades out the player still reports its ID.
    if (_startingId == id) return;
    _startingId = id;
    try {
      await widget.onPressed();
    } finally {
      if (_startingId == id) _startingId = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final number = widget.number;
    final playing = ref.watch(songRowPlayback(song.id));
    final metrics = context.echoInteraction;
    final spacing = context.echoSpacing;
    final slot = EchoCanvasGroupSlot.maybeOf(context);
    final grouped = slot != null;
    final verticalEdge = grouped ? spacing.xs : 0.0;
    final row = EchoSongRow(
      song: song,
      variant: number == null
          ? EchoSongRowVariant.standard
          : EchoSongRowVariant.topRank,
      rank: number,
      isCurrent: playing != null,
      isPlaying: playing ?? false,
      contentPadding: EdgeInsetsDirectional.fromSTEB(
        grouped ? spacing.sm : spacing.xs,
        spacing.xxs + (slot?.isFirst == true ? verticalEdge : 0),
        grouped ? spacing.sm : spacing.xs,
        spacing.xxs + (slot?.isLast == true ? verticalEdge : 0),
      ),
      onPressed: _onPressed,
      onLongPress: widget.onLongPress ?? widget.onOpenActions,
      onMorePressed: widget.onOpenActions,
      moreSemanticLabel: '${song.title} 操作',
    );
    if (grouped) return row;
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: (metrics.expandedSongRowHeight - metrics.songRowHeight) / 2,
      ),
      child: row,
    );
  }
}

class DiscoverAlbumTile extends StatelessWidget {
  const DiscoverAlbumTile({
    super.key,
    required this.album,
    required this.onPressed,
    required this.width,
    this.heroTag,
    this.onLongPress,
  });

  final Album album;
  final VoidCallback onPressed;
  final double width;
  final Object? heroTag;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: EchoAlbumTile(
        album: album,
        heroTag: heroTag,
        onPressed: onPressed,
        onLongPress: onLongPress,
      ),
    );
  }
}

double _recentWidth(double width) => ((width - 24) / 2.12).clamp(122.0, 214.0);
double _recentHeight(double width, double scale) => width + 12 + 48 * scale;

class DiscoverRecentAlbumRail extends ConsumerStatefulWidget {
  const DiscoverRecentAlbumRail({
    super.key,
    required this.albums,
    required this.sectionLabel,
    required this.heroTagFor,
    required this.onAlbumPressed,
    this.onAlbumLongPress,
  });

  final List<Album> albums;
  final String sectionLabel;
  final Object Function(Album) heroTagFor;
  final ValueChanged<Album> onAlbumPressed;
  final ValueChanged<Album>? onAlbumLongPress;

  @override
  ConsumerState<DiscoverRecentAlbumRail> createState() => _RecentRailState();
}

class _RecentRailState extends ConsumerState<DiscoverRecentAlbumRail> {
  Album? _pending;
  int _request = 0;

  bool? _albumPlayback(PlayerState state, String albumId) {
    final song = state.currentSong;
    if (song == null || song.isPreview || song.albumId != albumId) return null;
    return state.pauseControlVisible;
  }

  Future<void> _play(Album album) async {
    final state = ref.read(playerProvider);
    if (_albumPlayback(state, album.id) != null) {
      // A different album may still be loading. The latest tap wins.
      if (_pending != null) {
        _request++;
        setState(() => _pending = null);
      }
      await ref.read(playerProvider.notifier).togglePlayPause();
      return;
    }
    if (_pending?.id == album.id) return;
    final section = widget.sectionLabel;
    final name = album.name.trim();
    final ticket = ++_request;
    setState(() => _pending = album);
    final library = ref.read(homeLibraryIdProvider);
    final current = state.currentSong;
    // Keep the auto-disposed provider alive only while the request is pending.
    final detail = ref.listenManual(
      albumDetailProvider(album.id).future,
      (_, _) {},
    );
    bool relevant() =>
        ticket == _request &&
        ModalRoute.of(context)?.isCurrent != false &&
        library == ref.read(homeLibraryIdProvider);
    try {
      final songs = (await detail.read())?.songs;
      if (!mounted ||
          !relevant() ||
          current != ref.read(playerProvider).currentSong) {
        return;
      }
      if (songs == null || songs.isEmpty) {
        showEchoMessage(context, '这张专辑暂时没有可播放的歌曲');
        return;
      }
      await ref
          .read(playerProvider.notifier)
          .playQueue(
            // Some servers omit albumId on tracks nested under getAlbum.
            [
              for (final song in songs)
                if (song.albumId?.isNotEmpty == true)
                  song
                else
                  song.copyWith(albumId: album.id),
            ],
            albumQueue: true,
            sourceLabel: name.isEmpty ? section : '$section · $name',
          );
    } catch (_) {
      if (mounted && relevant()) {
        showEchoMessage(context, '专辑播放失败，请稍后重试', kind: EchoMessageKind.error);
      }
    } finally {
      detail.close();
      if (mounted && ticket == _request) setState(() => _pending = null);
    }
  }

  Widget _playButton(Album album, {bool overlay = false}) {
    return Consumer(
      builder: (context, ref, _) {
        final playing = ref.watch(
          playerProvider.select((state) => _albumPlayback(state, album.id)),
        );
        final busy = playing == null && _pending?.id == album.id;
        final action = switch (playing) {
          true => '暂停',
          false => '继续播放',
          null => '播放',
        };
        return EchoGlassOrb(
          label: '$action专辑 ${album.name}',
          icon: playing == true ? AppIcons.pause : AppIcons.play,
          selected: playing != null,
          inCollection: true,
          foreground: overlay ? Colors.white : null,
          fill: overlay ? const Color(0xFF20232A) : null,
          iconBuilder: busy
              ? (icon) => SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: icon.color,
                  ),
                )
              : EchoAnimatedIconSwitcher.playback,
          haptic: EchoHaptic.detent,
          onPressed: busy ? null : () => _play(album),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
        if (scale > 1.3) {
          return Column(
            key: const Key('discover-recent-spotlight'),
            children: [
              for (final album in widget.albums)
                Row(
                  children: [
                    Expanded(
                      child: EchoAlbumRow(
                        album: album,
                        heroTag: widget.heroTagFor(album),
                        contentPadding: EdgeInsets.symmetric(
                          vertical: context.echoSpacing.xs,
                        ),
                        onPressed: () => widget.onAlbumPressed(album),
                        onLongPress: widget.onAlbumLongPress == null
                            ? null
                            : () => widget.onAlbumLongPress!(album),
                      ),
                    ),
                    _playButton(album),
                  ],
                ),
            ],
          );
        }
        final width = _recentWidth(constraints.maxWidth);
        final height = _recentHeight(width, scale);
        return SizedBox(
          key: const Key('discover-recent-spotlight'),
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: widget.albums.length,
            separatorBuilder: (context, index) =>
                SizedBox(width: context.echoSpacing.sm),
            itemBuilder: (context, index) {
              final album = widget.albums[index];
              return DiscoverRecentAlbumCard(
                key: ValueKey(album.id),
                album: album,
                sectionLabel: widget.sectionLabel,
                heroTag: widget.heroTagFor(album),
                width: width,
                height: height,
                playButton: _playButton(album, overlay: true),
                onPressed: () => widget.onAlbumPressed(album),
                onLongPress: widget.onAlbumLongPress == null
                    ? null
                    : () => widget.onAlbumLongPress!(album),
              );
            },
          ),
        );
      },
    );
  }
}

class _AlbumCardSurface extends StatelessWidget {
  const _AlbumCardSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: context.echoRadii.scene,
        border: Border.all(color: colors.divider),
      ),
      child: child,
    );
  }
}

class DiscoverRecentAlbumCard extends StatelessWidget {
  const DiscoverRecentAlbumCard({
    super.key,
    required this.album,
    required this.sectionLabel,
    required this.width,
    required this.height,
    required this.onPressed,
    required this.playButton,
    this.heroTag,
    this.onLongPress,
  });

  final Album album;
  final String sectionLabel;
  final Object? heroTag;
  final double width;
  final double height;
  final Widget playButton;
  final VoidCallback onPressed;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final artist = album.artist?.trim();
    final single = album.songCount == 1;
    final byline = [
      if (artist != null && artist.isNotEmpty) artist,
      if (single) '单曲' else if (artist == null || artist.isEmpty) '专辑',
    ].join(' · ');
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          EchoPressable(
            semanticLabel: [
              '$sectionLabel，专辑 ${album.name}',
              if (artist != null && artist.isNotEmpty) artist,
              single ? '单曲' : '${album.songCount} 首歌曲',
            ].join('，'),
            onPressed: onPressed,
            onLongPress: onLongPress,
            minimumSize: Size(width, height),
            borderRadius: context.echoRadii.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EchoArtwork(
                  coverArtId: album.coverArt,
                  size: width,
                  requestSize: 480,
                  semanticLabel: '${album.name} 封面',
                  heroTag: heroTag,
                  borderRadius: context.echoRadii.surface,
                ),
                SizedBox(height: context.echoSpacing.xs),
                Text(
                  album.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.echoTypography.title,
                ),
                Text(
                  byline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.echoTypography.metadata,
                ),
              ],
            ),
          ),
          PositionedDirectional(end: 8, top: width - 56, child: playButton),
        ],
      ),
    );
  }
}

class DiscoverAlbumRail extends StatelessWidget {
  const DiscoverAlbumRail({
    super.key,
    required this.albums,
    required this.heroTagFor,
    required this.onAlbumPressed,
    this.onAlbumLongPress,
  });

  final List<Album> albums;
  final Object Function(Album) heroTagFor;
  final ValueChanged<Album> onAlbumPressed;
  final ValueChanged<Album>? onAlbumLongPress;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(
          context,
        ).scale(1).clamp(1.0, 2.0).toDouble();
        if (scale > 1.3) {
          return Column(
            key: const Key('discover-newest-rail'),
            children: <Widget>[
              for (final album in albums)
                EchoAlbumRow(
                  album: album,
                  heroTag: heroTagFor(album),
                  contentPadding: EdgeInsets.symmetric(
                    vertical: context.echoSpacing.xs,
                  ),
                  onPressed: () => onAlbumPressed(album),
                  onLongPress: onAlbumLongPress == null
                      ? null
                      : () => onAlbumLongPress!(album),
                ),
            ],
          );
        }

        final tileWidth = constraints.maxWidth < 400 ? 132.0 : 148.0;
        final tileHeight = tileWidth + 104 + (scale - 1) * 112;

        return SizedBox(
          key: const Key('discover-newest-rail'),
          height: tileHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: albums.length,
            separatorBuilder: (context, index) =>
                SizedBox(width: context.echoSpacing.sm),
            itemBuilder: (context, index) {
              final album = albums[index];
              return DiscoverAlbumTile(
                album: album,
                heroTag: heroTagFor(album),
                width: tileWidth,
                onPressed: () => onAlbumPressed(album),
                onLongPress: onAlbumLongPress == null
                    ? null
                    : () => onAlbumLongPress!(album),
              );
            },
          ),
        );
      },
    );
  }
}

class DiscoverFrequentAlbumShelf extends StatelessWidget {
  const DiscoverFrequentAlbumShelf({
    super.key,
    required this.albums,
    required this.heroTagFor,
    required this.onAlbumPressed,
    this.onAlbumLongPress,
  });

  final List<Album> albums;
  final Object Function(Album) heroTagFor;
  final ValueChanged<Album> onAlbumPressed;
  final ValueChanged<Album>? onAlbumLongPress;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(
          context,
        ).scale(1).clamp(1.0, 2.0).toDouble();
        final useAccessibleList = scale >= 1.3 || constraints.maxWidth < 280;

        if (useAccessibleList) {
          return Column(
            key: const Key('discover-frequent-shelf'),
            children: <Widget>[
              for (final album in albums)
                EchoAlbumRow(
                  album: album,
                  heroTag: heroTagFor(album),
                  contentPadding: EdgeInsets.symmetric(
                    vertical: context.echoSpacing.xs,
                  ),
                  onPressed: () => onAlbumPressed(album),
                  onLongPress: onAlbumLongPress == null
                      ? null
                      : () => onAlbumLongPress!(album),
                ),
            ],
          );
        }

        final maximumWidth = constraints.maxWidth < 340
            ? constraints.maxWidth
            : 340.0;
        final minimumWidth = constraints.maxWidth < 280
            ? constraints.maxWidth
            : 280.0;
        final tileWidth = (constraints.maxWidth * 0.86)
            .clamp(minimumWidth, maximumWidth)
            .toDouble();
        final itemHeight = 104 + (scale - 1) * 80;
        final groupCount = (albums.length + 1) ~/ 2;

        return SizedBox(
          key: const Key('discover-frequent-shelf'),
          height: itemHeight * 2 + context.echoSpacing.sm,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: groupCount,
            separatorBuilder: (context, index) =>
                SizedBox(width: context.echoSpacing.md),
            itemBuilder: (context, groupIndex) {
              final start = groupIndex * 2;
              final end = (start + 2).clamp(0, albums.length);
              return _DiscoverFrequentAlbumGroup(
                key: ValueKey<String>('discover-frequent-group-$groupIndex'),
                albums: albums.sublist(start, end),
                heroTagFor: heroTagFor,
                width: tileWidth,
                onAlbumPressed: onAlbumPressed,
                onAlbumLongPress: onAlbumLongPress,
              );
            },
          ),
        );
      },
    );
  }
}

class _DiscoverFrequentAlbumGroup extends StatelessWidget {
  const _DiscoverFrequentAlbumGroup({
    super.key,
    required this.albums,
    required this.heroTagFor,
    required this.width,
    required this.onAlbumPressed,
    this.onAlbumLongPress,
  });

  final List<Album> albums;
  final Object Function(Album) heroTagFor;
  final double width;
  final ValueChanged<Album> onAlbumPressed;
  final ValueChanged<Album>? onAlbumLongPress;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final radius = context.echoRadii.scene;
    return SizedBox(
      width: width,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: ClipRRect(
          borderRadius: radius,
          child: _AlbumCardSurface(
            child: Column(
              children: <Widget>[
                for (var index = 0; index < albums.length; index++) ...<Widget>[
                  if (index > 0) const EchoDivider(),
                  Expanded(
                    child: EchoCanvasGroupSlot(
                      isFirst: index == 0,
                      isLast: index == albums.length - 1,
                      child: EchoAlbumRow(
                        album: albums[index],
                        heroTag: heroTagFor(albums[index]),
                        allowFullText: false,
                        contentPadding: EdgeInsets.fromLTRB(
                          spacing.sm,
                          spacing.xs + (index == 0 ? spacing.xxs : 0),
                          spacing.sm,
                          spacing.xs +
                              (index == albums.length - 1 ? spacing.xxs : 0),
                        ),
                        onPressed: () => onAlbumPressed(albums[index]),
                        onLongPress: onAlbumLongPress == null
                            ? null
                            : () => onAlbumLongPress!(albums[index]),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DiscoverSectionMessage extends StatelessWidget {
  const DiscoverSectionMessage({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    this.onRetry,
  });

  final String title;
  final String description;
  final IconData icon;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '$title，$description',
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: context.echoSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ExcludeSemantics(
              child: SizedBox.square(
                dimension: context.echoInteraction.minimumTouchTarget,
                child: Center(
                  child: Icon(icon, size: 24, color: context.echoColors.muted),
                ),
              ),
            ),
            SizedBox(width: context.echoSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(title, style: context.echoTypography.title),
                        SizedBox(height: context.echoSpacing.xxs),
                        Text(
                          description,
                          style: context.echoTypography.body.copyWith(
                            color: context.echoColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onRetry != null) ...<Widget>[
                    SizedBox(height: context.echoSpacing.xs),
                    EchoButton.ghost(
                      label: '重试',
                      leadingIcon: AppIcons.refresh,
                      onPressed: onRetry,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DiscoverSongLoading extends StatelessWidget {
  const DiscoverSongLoading({super.key, this.count = 6});

  final int count;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final columns = textScale > 1.3 || constraints.maxWidth < 720 ? 1 : 2;
        final gap = context.echoSpacing.md;
        final itemWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;

        return Wrap(
          spacing: gap,
          runSpacing: context.echoSpacing.xxs,
          children: <Widget>[
            for (var index = 0; index < count; index++)
              SizedBox(
                width: itemWidth,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: context.echoInteraction.expandedSongRowHeight,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.echoSpacing.xs,
                      vertical: context.echoSpacing.xxs,
                    ),
                    child: Row(
                      children: <Widget>[
                        const EchoSkeleton(width: 48, height: 48),
                        SizedBox(width: context.echoSpacing.sm),
                        const Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              EchoSkeleton.line(height: 16),
                              SizedBox(height: 8),
                              EchoSkeleton.line(width: 112, height: 12),
                            ],
                          ),
                        ),
                        SizedBox(width: context.echoSpacing.sm),
                        const EchoSkeleton(width: 48, height: 48),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class DiscoverRecentAlbumLoading extends StatelessWidget {
  const DiscoverRecentAlbumLoading({super.key, this.count = 3});

  final int count;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(
          context,
        ).scale(1).clamp(1.0, 2.0).toDouble();
        if (scale > 1.3) {
          return Column(
            children: <Widget>[
              for (var index = 0; index < count; index++)
                const _DiscoverAlbumRowSkeleton(),
            ],
          );
        }

        final width = _recentWidth(constraints.maxWidth);
        return SizedBox(
          height: _recentHeight(width, scale),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: count,
            separatorBuilder: (context, index) =>
                SizedBox(width: context.echoSpacing.sm),
            itemBuilder: (context, index) => SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EchoSkeleton(
                    width: width,
                    height: width,
                    borderRadius: context.echoRadii.surface,
                  ),
                  SizedBox(height: context.echoSpacing.sm),
                  EchoSkeleton.line(width: width * .82, height: 14 * scale),
                  SizedBox(height: context.echoSpacing.xs),
                  EchoSkeleton.line(width: width * .5, height: 11 * scale),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class DiscoverAlbumLoading extends StatelessWidget {
  const DiscoverAlbumLoading({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(
          context,
        ).scale(1).clamp(1.0, 2.0).toDouble();
        if (scale > 1.3) {
          return Column(
            children: <Widget>[
              for (var index = 0; index < count; index++)
                const _DiscoverAlbumRowSkeleton(),
            ],
          );
        }

        final width = constraints.maxWidth < 400 ? 132.0 : 148.0;
        final height = width + 104 + (scale - 1) * 112;

        return SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: count,
            separatorBuilder: (context, index) =>
                SizedBox(width: context.echoSpacing.sm),
            itemBuilder: (context, index) => SizedBox(
              width: width,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  EchoSkeleton(
                    width: width,
                    height: width,
                    borderRadius: context.echoRadii.control,
                  ),
                  SizedBox(height: context.echoSpacing.xs),
                  EchoSkeleton.line(height: 16 * scale),
                  SizedBox(height: context.echoSpacing.xs),
                  EchoSkeleton.line(width: 88, height: 12 * scale),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class DiscoverFrequentAlbumLoading extends StatelessWidget {
  const DiscoverFrequentAlbumLoading({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(
          context,
        ).scale(1).clamp(1.0, 2.0).toDouble();
        final useAccessibleList = scale >= 1.3 || constraints.maxWidth < 280;

        if (useAccessibleList) {
          return Column(
            children: <Widget>[
              for (var index = 0; index < count; index++)
                const _DiscoverAlbumRowSkeleton(),
            ],
          );
        }

        final itemHeight = 104 + (scale - 1) * 80;

        final maximumWidth = constraints.maxWidth < 340
            ? constraints.maxWidth
            : 340.0;
        final minimumWidth = constraints.maxWidth < 280
            ? constraints.maxWidth
            : 280.0;
        final tileWidth = (constraints.maxWidth * 0.86)
            .clamp(minimumWidth, maximumWidth)
            .toDouble();
        final groupCount = (count + 1) ~/ 2;

        return SizedBox(
          height: itemHeight * 2 + context.echoSpacing.sm,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: groupCount,
            separatorBuilder: (context, index) =>
                SizedBox(width: context.echoSpacing.md),
            itemBuilder: (context, groupIndex) {
              final start = groupIndex * 2;
              final groupItemCount = (count - start).clamp(0, 2);
              return SizedBox(
                width: tileWidth,
                child: ClipRRect(
                  borderRadius: context.echoRadii.scene,
                  child: _AlbumCardSurface(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.echoSpacing.sm,
                        vertical: context.echoSpacing.xxs,
                      ),
                      child: Column(
                        children: <Widget>[
                          for (
                            var itemIndex = 0;
                            itemIndex < groupItemCount;
                            itemIndex++
                          ) ...<Widget>[
                            if (itemIndex > 0) const EchoDivider(),
                            const Expanded(child: _DiscoverAlbumRowSkeleton()),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _DiscoverAlbumRowSkeleton extends StatelessWidget {
  const _DiscoverAlbumRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: context.echoSpacing.xs),
      child: Row(
        children: <Widget>[
          EchoSkeleton(
            width: 72,
            height: 72,
            borderRadius: context.echoRadii.detail,
          ),
          SizedBox(width: context.echoSpacing.sm),
          const Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                EchoSkeleton.line(height: 16),
                SizedBox(height: 8),
                EchoSkeleton.line(width: 104, height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
