import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/album.dart';
import '../../../providers/palette_provider.dart';
import '../../../widgets/cover_art_image.dart';
import '../utils/library_sorting.dart';

Future<SongSortOption?> showMediaSongSortSheet({
  required BuildContext context,
  required SongSortOption current,
}) {
  return showEchoBottomSheet<SongSortOption>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheetContext) => EchoBottomSheet(
      title: '歌曲排序',
      subtitle: '当前：${current.label}',
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final option in selectableSongSortOptions)
              EchoActionRow(
                icon: AppIcons.sort,
                title: option.label,
                selected: option == current,
                trailing: option == current
                    ? Icon(
                        AppIcons.check,
                        color: sheetContext.echoColors.accent,
                      )
                    : null,
                onPressed: () => Navigator.of(sheetContext).pop(option),
              ),
          ],
        ),
      ),
    ),
  );
}

class MediaDetailHeaderSurface extends ConsumerStatefulWidget {
  const MediaDetailHeaderSurface({
    super.key,
    required this.child,
    this.coverArtId,
    this.useContentTint = true,
  });

  final Widget child;
  final String? coverArtId;
  final bool useContentTint;

  @override
  ConsumerState<MediaDetailHeaderSurface> createState() =>
      _MediaDetailHeaderSurfaceState();
}

class _MediaDetailHeaderSurfaceState
    extends ConsumerState<MediaDetailHeaderSurface> {
  Color? _lastSeed;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final cover = widget.coverArtId?.trim() ?? '';
    if (widget.useContentTint && cover.isNotEmpty) {
      final result = ref.watch(
        mediaPaletteProvider(MediaPaletteRequest.coverReference(cover)),
      );
      // Hold the previous tint while the next cover is being sampled.
      if (!result.isLoading) {
        final palette = result.valueOrNull;
        _lastSeed =
            palette?.dominantColor?.color ??
            palette?.vibrantColor?.color ??
            palette?.mutedColor?.color ??
            colors.contentTint;
      }
    } else {
      _lastSeed = widget.useContentTint ? colors.contentTint : null;
    }
    final background = _lastSeed != null
        ? mediaDetailHeaderBackgroundColor(context, _lastSeed)
        : colors.canvas;
    final motion = context.echoMotion;
    final duration = motion.resolve(context, motion.scene);

    return TweenAnimationBuilder<Color?>(
      // Even a warm palette starts on the same canvas as the detail skeleton.
      tween: ColorTween(begin: colors.canvas, end: background),
      duration: duration,
      curve: Curves.easeInOut,
      builder: (context, color, child) => DecoratedBox(
        key: const ValueKey<String>('media-detail-header-surface'),
        decoration: BoxDecoration(
          color: duration == Duration.zero ? background : color,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              colors.canvas,
              duration == Duration.zero ? background : color ?? colors.canvas,
              colors.canvas,
            ],
            stops: const [0, .37, 1],
          ),
        ),
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// Builds a restrained artwork tint while keeping Echo text readable.
///
/// The fallback seed is [EchoColors.contentTint], so missing artwork and
/// extraction failures retain the same stable visual identity. Tint strength
/// is reduced until both primary and secondary text meet WCAG AA.
Color mediaDetailHeaderBackgroundColor(BuildContext context, Color? seed) {
  final colors = context.echoColors;
  final tint = seed ?? colors.contentTint;
  var strength = Theme.of(context).brightness == Brightness.dark ? 0.24 : 0.16;

  for (var attempt = 0; attempt < 10; attempt += 1) {
    final candidate = Color.alphaBlend(
      tint.withValues(alpha: strength),
      colors.canvas,
    );
    final inkRatio = EchoColors.contrastRatio(colors.ink, candidate);
    final mutedRatio = EchoColors.contrastRatio(colors.muted, candidate);
    if (inkRatio >= 4.5 && mutedRatio >= 4.5) {
      return candidate;
    }
    strength *= 0.65;
  }

  return colors.canvas;
}

class MediaDetailArtwork extends StatelessWidget {
  const MediaDetailArtwork({
    super.key,
    required this.coverArtId,
    required this.semanticLabel,
    this.heroTag,
    this.circular = false,
    this.requestSize = 720,
  });

  final String? coverArtId;
  final String semanticLabel;
  final Object? heroTag;
  final bool circular;
  final int requestSize;

  @override
  Widget build(BuildContext context) {
    Widget artwork = CoverArtImage(
      coverArtId: coverArtId,
      requestSize: requestSize,
      fit: BoxFit.cover,
      semanticLabel: semanticLabel,
      heroTag: heroTag,
    );
    artwork = circular
        ? ClipOval(child: artwork)
        : ClipRRect(borderRadius: context.echoRadii.surface, child: artwork);

    if (heroTag != null) {
      artwork = Hero(
        tag: heroTag!,
        // On Android the shared flight starts when the predictive pop commits.
        transitionOnUserGestures:
            Theme.of(context).platform != TargetPlatform.android,
        flightShuttleBuilder: EchoPageRoute.artworkFlightShuttle,
        // Keep resolving the detail rendition behind the flying thumbnail.
        placeholderBuilder: (_, size, child) => SizedBox.fromSize(
          size: size,
          child: Offstage(child: TickerMode(enabled: false, child: child)),
        ),
        child: artwork,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: circular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circular ? null : context.echoRadii.surface,
        boxShadow: [
          BoxShadow(
            color: context.echoColors.scrim.withValues(alpha: .18),
            blurRadius: 22,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: artwork,
    );
  }
}

class MediaDetailAlbumTile extends StatelessWidget {
  const MediaDetailAlbumTile({
    super.key,
    required this.album,
    required this.onPressed,
    required this.onLongPress,
  });

  final Album album;
  final VoidCallback onPressed;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final metadata = <String>[
      if (album.year != null) '${album.year}',
      '${album.songCount} 首',
    ].join(' · ');

    return EchoPressable(
      semanticLabel: '${album.name}，$metadata',
      onPressed: onPressed,
      onLongPress: onLongPress,
      borderRadius: context.echoRadii.surface,
      minimumSize: const Size(double.infinity, 64),
      child: Padding(
        padding: EdgeInsets.only(bottom: context.echoSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 1,
              child: MediaDetailArtwork(
                coverArtId: album.coverArt,
                semanticLabel: '${album.name} 封面',
                heroTag: 'album-cover-${album.id}',
                requestSize: 480,
              ),
            ),
            SizedBox(height: context.echoSpacing.xs),
            Text(album.name, style: context.echoTypography.title, maxLines: 2),
            SizedBox(height: context.echoSpacing.xxs),
            Text(
              metadata,
              style: context.echoTypography.metadata.copyWith(
                color: context.echoColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MediaDetailLoadingView extends StatelessWidget {
  const MediaDetailLoadingView({super.key, this.circularArtwork = false});

  final bool circularArtwork;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.all(context.echoSpacing.md),
      children: <Widget>[
        Center(
          child: circularArtwork
              ? const EchoSkeleton.circle(size: 160)
              : const SizedBox.square(
                  dimension: 220,
                  child: EchoSkeleton(
                    height: 220,
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                  ),
                ),
        ),
        SizedBox(height: context.echoSpacing.lg),
        const EchoSkeleton.line(width: 220, height: 28),
        SizedBox(height: context.echoSpacing.sm),
        const EchoSkeleton.line(width: 160),
        SizedBox(height: context.echoSpacing.lg),
        const MediaDetailTracksSkeleton(),
      ],
    );
  }
}

class MediaDetailTracksSkeleton extends StatelessWidget {
  const MediaDetailTracksSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var index = 0; index < 6; index++)
          Padding(
            padding: EdgeInsets.only(bottom: context.echoSpacing.md),
            child: Row(
              children: [
                const EchoSkeleton.circle(),
                SizedBox(width: context.echoSpacing.sm),
                const Expanded(child: EchoSkeleton.line(height: 18)),
              ],
            ),
          ),
      ],
    );
  }
}

class MediaDetailLoadingSliver extends StatelessWidget {
  const MediaDetailLoadingSliver({super.key});

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.all(context.echoSpacing.md),
        child: const MediaDetailTracksSkeleton(),
      ),
    );
  }
}

class MediaLoadNotice extends StatelessWidget {
  const MediaLoadNotice({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: message,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.echoColors.raised,
          borderRadius: context.echoRadii.control,
          border: Border.all(color: context.echoColors.controlBoundary),
        ),
        child: Padding(
          padding: EdgeInsets.all(context.echoSpacing.sm),
          child: Row(
            children: <Widget>[
              Icon(
                AppIcons.wifiOff,
                size: 20,
                color: context.echoColors.warning,
              ),
              SizedBox(width: context.echoSpacing.xs),
              Expanded(
                child: Text(message, style: context.echoTypography.body),
              ),
              SizedBox(width: context.echoSpacing.xs),
              EchoButton.ghost(label: '重试', onPressed: onRetry),
            ],
          ),
        ),
      ),
    );
  }
}
