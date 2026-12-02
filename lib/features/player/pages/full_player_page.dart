import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/network/connectivity_monitor.dart';
import '../../../data/models/audio_quality.dart';
import '../../../data/models/embed_service_config.dart';
import '../../../data/models/song.dart';
import '../../../providers/audio_quality_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/lyrics_cover_provider.dart';
import '../../../providers/offline_download_provider.dart';
import '../../../providers/palette_provider.dart';
import '../../../providers/player_provider.dart';
import '../widgets/full_player_artwork.dart';
import '../widgets/play_queue_sheet.dart';
import '../widgets/player_hero_helpers.dart';
import '../widgets/player_palette_transition.dart';
import '../widgets/player_scrubber.dart';
import '../widgets/player_title.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../widgets/song_options_sheet.dart';
import '../widgets/synced_lyrics_view.dart';

/// Keeps the Navigator's Hero flight alive from touch-down through settling.
class FullPlayerRoute extends PageRouteBuilder<void> {
  FullPlayerRoute({required Duration duration})
    : super(
        pageBuilder: (_, _, _) => const FullPlayerPage(),
        transitionsBuilder: (_, _, _, child) => child,
        transitionDuration: duration,
        reverseTransitionDuration: duration,
      );

  bool _dragging = false;

  void updateDrag(double distance, double height) {
    if (!isCurrent || height <= 0) return;
    if (!_dragging) {
      if (distance <= 0 ||
          isFirst ||
          !controller!.isCompleted ||
          navigator!.userGestureInProgress) {
        return;
      }
      _dragging = true;
      if (transitionDuration == Duration.zero) return;
      navigator!.didStartUserGesture();
      controller!.reverse();
      controller!.stop();
    }
    if (transitionDuration == Duration.zero) return;
    // Keep the route alive until the finger releases, even at the bottom edge.
    controller!.value = (1 - distance / height).clamp(0.001, 1.0);
  }

  void endDrag({required bool dismiss}) {
    if (!_dragging) return;
    _dragging = false;
    final nav = navigator!;
    if (transitionDuration == Duration.zero) {
      if (isCurrent && dismiss) nav.pop();
      return;
    }
    final animation = controller!;
    if (isCurrent && dismiss) {
      nav.pop();
    } else if (isActive) {
      animation.forward();
    }
    if (!animation.isAnimating) {
      nav.didStopUserGesture();
      return;
    }
    void settled(AnimationStatus status) {
      if (status.isAnimating) return;
      animation.removeStatusListener(settled);
      nav.didStopUserGesture();
    }

    animation.addStatusListener(settled);
  }
}

/// Echo's immersive now-playing scene.
class FullPlayerPage extends ConsumerStatefulWidget {
  const FullPlayerPage({super.key});

  @override
  ConsumerState<FullPlayerPage> createState() => _FullPlayerPageState();
}

class _FullPlayerPageState extends ConsumerState<FullPlayerPage>
    with TickerProviderStateMixin {
  bool _showLyrics = false;
  bool _showBitRate = false;
  bool _isClosingRoute = false;
  double _dismissDistance = 0;
  int? _requestedDirection;
  int _trackDirection = 1;

  late final AnimationController _lyricsController;
  late final CurvedAnimation _lyricsProgress;
  Animation<double> _routeForegroundOpacity =
      const AlwaysStoppedAnimation<double>(1);
  CurvedAnimation? _routeForegroundCurvedAnimation;

  @override
  void initState() {
    super.initState();
    _lyricsController = AnimationController(
      vsync: this,
      duration: EchoMotion.standard.state,
      value: _showLyrics ? 1 : 0,
    );
    _lyricsController.addStatusListener(_finishLyricsTransition);
    _lyricsProgress = CurvedAnimation(
      parent: _lyricsController,
      curve: EchoMotion.standard.sceneCurve,
      reverseCurve: EchoMotion.standard.easeOut,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = context.echoMotion;
    final stateDuration = motion.resolve(context, motion.state);
    _lyricsController.duration = stateDuration;

    _routeForegroundCurvedAnimation?.dispose();
    final routeAnimation = ModalRoute.of(context)?.animation;
    if (routeAnimation == null) {
      _routeForegroundCurvedAnimation = null;
      _routeForegroundOpacity = const AlwaysStoppedAnimation<double>(1);
    } else {
      final foregroundOpacity = CurvedAnimation(
        parent: routeAnimation,
        curve: Interval(0.08, 0.82, curve: motion.easeOut),
        // On pop, fade every non-Hero control out during the first 75% of the
        // route flight. The flipped curve makes the exit decisive up front and
        // prevents any foreground control from flashing on the final frame.
        reverseCurve: Interval(0.25, 1, curve: motion.easeOut.flipped),
      );
      _routeForegroundCurvedAnimation = foregroundOpacity;
      _routeForegroundOpacity = foregroundOpacity;
    }

    if (context.echoReduceMotion) {
      _lyricsController.value = _showLyrics ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _routeForegroundCurvedAnimation?.dispose();
    _lyricsProgress.dispose();
    _lyricsController.dispose();
    super.dispose();
  }

  Future<void> _closeToMini() async {
    if (_isClosingRoute || !mounted) return;
    _isClosingRoute = true;
    final navigator = Navigator.of(context);

    try {
      final motion = context.echoMotion;
      final settleDuration = motion.resolve(context, motion.feedback);
      if (_showLyrics || _lyricsController.value > 0) {
        setState(() => _showLyrics = false);
        if (settleDuration == Duration.zero) {
          _lyricsController.value = 0;
        } else {
          await _lyricsController.animateBack(
            0,
            duration: settleDuration,
            curve: motion.easeOut,
          );
        }
        if (!mounted) return;
        await WidgetsBinding.instance.endOfFrame;
      }

      if (!mounted) return;
      navigator.pop();
    } catch (_) {
      _isClosingRoute = false;
    }
  }

  String _buildSubtitle(Song song) {
    final artist = song.artist?.trim() ?? '';
    final album = song.album?.trim() ?? '';
    if (artist.isNotEmpty && album.isNotEmpty) return '$artist · $album';
    if (artist.isNotEmpty) return artist;
    return album;
  }

  void _finishLyricsTransition(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) setState(() {});
  }

  Future<void> _skipTrack(int direction) async {
    _requestedDirection = direction;
    final player = ref.read(playerProvider.notifier);
    try {
      await (direction == 1 ? player.next() : player.previous());
    } catch (error) {
      if (mounted) _showMessage('切歌失败：$error', kind: EchoMessageKind.error);
    } finally {
      if (_requestedDirection == direction) _requestedDirection = null;
    }
  }

  Widget _dismissSurface(Widget child) {
    final route = ModalRoute.of(context);
    if (route is! FullPlayerRoute) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: (_) => _dismissDistance = 0,
      onVerticalDragUpdate: (details) {
        _dismissDistance = (_dismissDistance + details.delta.dy).clamp(
          0.0,
          MediaQuery.sizeOf(context).height,
        );
        route.updateDrag(_dismissDistance, MediaQuery.sizeOf(context).height);
      },
      onVerticalDragCancel: () => route.endDrag(dismiss: false),
      onVerticalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        final threshold = (MediaQuery.sizeOf(context).height * .22).clamp(
          56.0,
          144.0,
        );
        route.endDrag(
          dismiss: velocity.abs() >= 700
              ? velocity > 0 && _dismissDistance > 12
              : _dismissDistance >= threshold,
        );
      },
      child: child,
    );
  }

  Future<void> _enqueuePreviewSong(Song song, {bool force = false}) async {
    final activeLibrary = ref.read(activeLibraryProvider);
    if (activeLibrary == null) {
      _showMessage('当前没有活跃音乐库', kind: EchoMessageKind.warning);
      return;
    }

    final config = EmbedServiceConfig.fromLibraryExtensions(
      activeLibrary.extensions,
    );
    try {
      await ref
          .read(offlineDownloadServiceProvider)
          .enqueuePreviewSong(
            song: song,
            libraryId: activeLibrary.id,
            config: config,
            force: force,
          );
      _showMessage(force ? '已重新添加到离线下载队列' : '已添加到离线下载队列');
    } catch (error) {
      if (error.toString().contains('已在离线队列中') && !force) {
        await _showForceRedownloadConfirmation(song);
      } else {
        _showMessage('添加失败: $error', kind: EchoMessageKind.error);
      }
    }
  }

  Future<void> _showForceRedownloadConfirmation(Song song) async {
    if (!mounted) return;
    final confirmed = await showEchoBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '歌曲已存在',
        subtitle: '「${song.title}」已在离线队列中。',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '是否重新下载？这会替换队列中已有的任务。',
              style: context.echoTypography.body.copyWith(
                color: context.echoColors.muted,
              ),
            ),
            SizedBox(height: context.echoSpacing.lg),
            EchoButton.primary(
              label: '重新下载',
              expand: true,
              onPressed: () => Navigator.of(sheetContext).pop(true),
            ),
            SizedBox(height: context.echoSpacing.xs),
            EchoButton.ghost(
              label: '取消',
              expand: true,
              onPressed: () => Navigator.of(sheetContext).pop(false),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) await _enqueuePreviewSong(song, force: true);
  }

  void _showMessage(
    String message, {
    EchoMessageKind kind = EchoMessageKind.info,
  }) {
    if (!mounted) return;
    showEchoMessage(context, message, kind: kind);
  }

  Future<void> _openSleepTimer() => showSleepTimerSheet(
    context: context,
    visuals: ref.read(resolvedCurrentSongMediaVisualsProvider),
  );

  void _showSongActions(Song song) {
    final mediaVisuals = ref.read(resolvedCurrentSongMediaVisualsProvider);
    unawaited(
      showSongOptionsSheet(
        context: context,
        song: song,
        mode: song.isPreview
            ? SongOptionsSheetMode.offlineOnly
            : SongOptionsSheetMode.full,
        mediaVisuals: mediaVisuals,
        extraActions: [
          if (song.isPreview)
            SongOptionsExtraAction(
              icon: AppIcons.downloadOutline,
              title: '添加到离线下载队列',
              onPressed: () => _enqueuePreviewSong(song),
            ),
          SongOptionsExtraAction(
            icon: AppIcons.timer,
            title: '睡眠定时器',
            onPressed: _openSleepTimer,
          ),
        ],
      ),
    );
  }

  void _toggleLyrics() {
    final next = !_showLyrics;
    setState(() => _showLyrics = next);
    if (context.echoReduceMotion) {
      _lyricsController.value = next ? 1 : 0;
    } else if (next) {
      _lyricsController.forward();
    } else {
      _lyricsController.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playerProvider.select((s) => s.currentSong?.id), (_, _) {
      _trackDirection = _requestedDirection ?? 1;
    });
    final (currentSong, _) = ref.watch(
      playerProvider.select(
        (s) => (s.currentSong, s.currentSong?.artworkReference),
      ),
    );

    if (currentSong == null) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: Scaffold(
          backgroundColor: context.echoColors.canvas,
          body: _dismissSurface(
            SafeArea(
              child: Column(
                children: <Widget>[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: EdgeInsets.all(context.echoSpacing.xs),
                      child: EchoIconButton(
                        icon: AppIcons.chevronDown,
                        label: '关闭播放器',
                        onPressed: _closeToMini,
                      ),
                    ),
                  ),
                  const Expanded(
                    child: EchoEmptyState(
                      title: '暂无播放内容',
                      description: '从音乐流、搜索或资料库选择一首歌曲开始播放。',
                      icon: AppIcons.music,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final visuals = ref.watch(resolvedCurrentSongMediaVisualsProvider);
    final subtitle = _buildSubtitle(currentSong);
    return PlayerPaletteTransition(
      visuals: visuals,
      role: EchoMediaSurfaceRole.stage,
      child: Builder(
        builder: (context) {
          return PopScope<void>(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) async {
              if (!didPop) await _closeToMini();
            },
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: Hero(
                      tag: playerBackgroundHeroTag,
                      transitionOnUserGestures: true,
                      flightShuttleBuilder:
                          playerBackgroundFlightShuttleBuilder,
                      child: EchoPlayerBackdrop(
                        visuals: visuals,
                        mode: EchoPlayerBackdropMode.stage,
                      ),
                    ),
                  ),
                  _buildRouteForeground(
                    child: SafeArea(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final useWideLayout =
                              constraints.maxWidth > constraints.maxHeight ||
                              constraints.maxWidth >=
                                  context.echoBreakpoints.expanded;
                          return useWideLayout
                              ? _buildWidePlayerLayout(
                                  currentSong,
                                  subtitle: subtitle,
                                )
                              : _buildPortraitPlayerLayout(
                                  currentSong,
                                  subtitle: subtitle,
                                );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRouteForeground({required Widget child}) {
    final routeAnimation = ModalRoute.of(context)?.animation;
    return ValueListenableBuilder<bool>(
      valueListenable: Navigator.of(context).userGestureInProgressNotifier,
      child: child,
      builder: (context, inGesture, foreground) {
        final interactive =
            inGesture && routeAnimation != null && !context.echoReduceMotion;
        return SlideTransition(
          position: interactive
              ? Tween(
                  begin: const Offset(0, .18),
                  end: Offset.zero,
                ).animate(routeAnimation)
              : const AlwaysStoppedAnimation(Offset.zero),
          child: FadeTransition(
            key: const ValueKey<String>('full_player_foreground_transition'),
            opacity: interactive ? routeAnimation : _routeForegroundOpacity,
            child: foreground,
          ),
        );
      },
    );
  }

  Widget _buildPortraitPlayerLayout(Song song, {required String subtitle}) {
    return Column(
      key: const ValueKey<String>('full_player_portrait_layout'),
      children: <Widget>[
        _dismissSurface(
          _PlayerTopBar(
            song: song,
            onClose: _closeToMini,
            onOpenActions: () => _showSongActions(song),
            onOpenSleepTimer: _openSleepTimer,
          ),
        ),
        Expanded(child: _buildMiddleContent(song, subtitle: subtitle)),
        _buildControlPanel(song),
      ],
    );
  }

  Widget _buildWidePlayerLayout(Song song, {required String subtitle}) {
    final spacing = context.echoSpacing;
    final horizontalPadding = context.echoWindowClass == EchoWindowClass.compact
        ? spacing.md
        : context.echoPageHorizontalPadding;

    return Column(
      key: const ValueKey<String>('full_player_wide_layout'),
      children: <Widget>[
        _dismissSurface(
          _PlayerTopBar(
            song: song,
            onClose: _closeToMini,
            onOpenActions: () => _showSongActions(song),
            onOpenSleepTimer: _openSleepTimer,
          ),
        ),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              spacing.xxs,
              horizontalPadding,
              spacing.xs,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: context.echoBreakpoints.maxContentWidth,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final compactWidth =
                          constraints.maxWidth < context.echoBreakpoints.medium;
                      final columnGap = compactWidth ? spacing.sm : spacing.lg;
                      final minimumDetailsWidth = compactWidth ? 248.0 : 320.0;
                      final maxArtworkByWidth =
                          (constraints.maxWidth -
                                  columnGap -
                                  minimumDetailsWidth)
                              .clamp(spacing.xxl, 520.0)
                              .toDouble();
                      final maxArtworkByHeight = constraints.maxHeight
                          .clamp(spacing.xxl, 520.0)
                          .toDouble();
                      final artworkPaneWidth =
                          maxArtworkByWidth < maxArtworkByHeight
                          ? maxArtworkByWidth
                          : maxArtworkByHeight;

                      return Row(
                        children: <Widget>[
                          SizedBox(
                            key: const ValueKey<String>(
                              'full_player_artwork_pane',
                            ),
                            width: artworkPaneWidth,
                            child: _buildWideArtworkPane(song),
                          ),
                          SizedBox(width: columnGap),
                          Expanded(
                            child: _buildWideDetailsPane(
                              song,
                              subtitle: subtitle,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWideArtworkPane(Song song) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final spacing = context.echoSpacing;
        final maxCoverByWidth = (constraints.maxWidth - spacing.xs * 2).clamp(
          0.0,
          520.0,
        );
        final maxCoverByHeight = (constraints.maxHeight - spacing.xs * 2).clamp(
          0.0,
          520.0,
        );
        final coverSize = maxCoverByWidth < maxCoverByHeight
            ? maxCoverByWidth
            : maxCoverByHeight;

        return _buildMediaStage(song, coverSize);
      },
    );
  }

  Widget _buildWideDetailsPane(Song song, {required String subtitle}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final spacing = context.echoSpacing;
        final compactHeight = constraints.maxHeight < 520;
        final titleStyle =
            (compactHeight
                    ? context.echoTypography.title
                    : context.echoTypography.headline)
                .copyWith(color: context.echoColors.ink);
        final subtitleStyle =
            (compactHeight
                    ? context.echoTypography.metadata
                    : context.echoTypography.body)
                .copyWith(color: context.echoColors.muted);

        return SingleChildScrollView(
          key: const ValueKey<String>('full_player_details_pane'),
          primary: false,
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildSongIdentity(
                  song: song,
                  subtitle: subtitle,
                  titleStyle: titleStyle,
                  subtitleStyle: subtitleStyle,
                  textAlign: TextAlign.start,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  subtitleMaxLines: compactHeight ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  scrollable: false,
                ),
                SizedBox(height: spacing.xs),
                _buildControlPanel(song, compact: true),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMiddleContent(Song song, {required String subtitle}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final spacing = context.echoSpacing;
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final horizontalPadding =
            context.echoWindowClass == EchoWindowClass.compact
            ? spacing.lg
            : spacing.xl;
        final detailsHeight = (constraints.maxHeight * .38).clamp(
          0.0,
          160.0 * textScale,
        );
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, stage) {
                    final coverSize = stage.biggest.shortestSide.clamp(
                      0.0,
                      400.0,
                    );
                    return _buildMediaStage(song, coverSize);
                  },
                ),
              ),
              SizedBox(height: spacing.sm),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: detailsHeight),
                child: _buildSongIdentity(
                  song: song,
                  subtitle: subtitle,
                  titleStyle: context.echoTypography.headline.copyWith(
                    color: context.echoColors.ink,
                  ),
                  subtitleStyle: context.echoTypography.body.copyWith(
                    color: context.echoColors.muted,
                  ),
                ),
              ),
              SizedBox(height: spacing.sm),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMediaStage(Song song, double coverSize) {
    final coverOpacity = ReverseAnimation(_lyricsProgress);
    return ClipRect(
      clipBehavior: _lyricsController.isDismissed ? Clip.none : Clip.hardEdge,
      child: Stack(
        alignment: Alignment.center,
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            ignoring: _showLyrics,
            child: ExcludeSemantics(
              excluding: _showLyrics,
              child: HeroMode(
                enabled: !_showLyrics,
                child: FadeTransition(
                  opacity: coverOpacity,
                  child: ScaleTransition(
                    scale: Tween(begin: 1.0, end: .88).animate(_lyricsProgress),
                    child: Center(
                      child: _dismissSurface(
                        FullPlayerArtwork(
                          key: const ValueKey('full_player_cover'),
                          song: song,
                          size: coverSize,
                          direction: _trackDirection,
                          onSkip: _skipTrack,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_showLyrics || !_lyricsController.isDismissed)
            ExcludeSemantics(
              excluding: !_showLyrics,
              child: IgnorePointer(
                ignoring: !_showLyrics,
                child: FadeTransition(
                  opacity: _lyricsProgress,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, .06),
                      end: Offset.zero,
                    ).animate(_lyricsProgress),
                    child: const _PlayerLyricsPane(),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSongIdentity({
    required Song song,
    required String subtitle,
    required TextStyle titleStyle,
    required TextStyle subtitleStyle,
    TextAlign textAlign = TextAlign.center,
    CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.center,
    int? subtitleMaxLines,
    TextOverflow? overflow,
    bool scrollable = true,
  }) {
    final identity = Column(
      key: ValueKey(song.id),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: crossAxisAlignment,
      children: <Widget>[
        Hero(
          tag: playerTitleHeroTag,
          transitionOnUserGestures: true,
          createRectTween: playerLinearRectTween,
          flightShuttleBuilder: playerTextFlightShuttleBuilder,
          child: Material(
            type: MaterialType.transparency,
            child: PlayerTitle(
              song.title.replaceAll(RegExp(r'[\r\n]+'), ' '),
              style: titleStyle,
              textAlign: textAlign,
            ),
          ),
        ),
        if (subtitle.isNotEmpty) ...<Widget>[
          SizedBox(height: context.echoSpacing.xxs),
          Hero(
            tag: playerSubtitleHeroTag,
            transitionOnUserGestures: true,
            createRectTween: playerLinearRectTween,
            flightShuttleBuilder: playerTextFlightShuttleBuilder,
            child: Material(
              type: MaterialType.transparency,
              child: Text(
                subtitle,
                style: subtitleStyle,
                textAlign: textAlign,
                maxLines: subtitleMaxLines,
                overflow: overflow,
              ),
            ),
          ),
        ],
      ],
    );

    final transition = AnimatedSwitcher(
      duration: context.echoMotion.resolve(context, context.echoMotion.state),
      layoutBuilder: (current, outgoing) => Stack(
        alignment: textAlign == TextAlign.start
            ? AlignmentDirectional.centerStart
            : Alignment.center,
        children: [
          for (final child in outgoing)
            ExcludeSemantics(child: HeroMode(enabled: false, child: child)),
          if (current != null) current,
        ],
      ),
      transitionBuilder: (child, animation) {
        final direction = _trackDirection;
        return FadeTransition(
          opacity: animation,
          child: AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (context, text) => FractionalTranslation(
              translation: Offset(
                (1 - animation.value) *
                    .10 *
                    direction *
                    (animation.status == AnimationStatus.reverse ? -1 : 1),
                0,
              ),
              child: text,
            ),
          ),
        );
      },
      child: identity,
    );
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: scrollable
          ? SingleChildScrollView(
              primary: false,
              physics: const ClampingScrollPhysics(),
              child: transition,
            )
          : transition,
    );
  }

  Widget _buildControlPanel(Song song, {bool compact = false}) {
    final spacing = context.echoSpacing;
    final content = Column(
      key: const ValueKey<String>('full_player_control_panel'),
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const ProgressBar(),
        SizedBox(height: compact ? spacing.xxs : spacing.sm),
        PlaybackControls(
          key: const ValueKey<String>('full_player_transport_controls'),
          compact: compact,
          onSkip: _skipTrack,
        ),
        SizedBox(height: compact ? spacing.xxs : spacing.xs),
        _PlayerUtilityBar(
          key: const ValueKey<String>('full_player_utility_bar'),
          currentSong: song,
          showLyrics: _showLyrics,
          onToggleLyrics: _toggleLyrics,
          onOpenQueue: () => unawaited(showPlayQueueSheet(context: context)),
        ),
        SizedBox(height: spacing.xxs),
        _buildQualityIndicator(),
      ],
    );

    if (compact) return content;

    final horizontalPadding = context.echoWindowClass == EchoWindowClass.compact
        ? spacing.md
        : spacing.xl;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        spacing.xs,
        horizontalPadding,
        spacing.sm,
      ),
      child: content,
    );
  }

  String _formatSamplingRate(int rate) {
    final khz = rate / 1000;
    return khz == khz.truncateToDouble()
        ? '${khz.toInt()}kHz'
        : '${khz.toStringAsFixed(1)}kHz';
  }

  String _buildAudioSpecText(Song? song) {
    final bitDepth = song?.bitDepth;
    final samplingRate = song?.samplingRate;
    if (bitDepth != null && samplingRate != null && samplingRate > 0) {
      return '${bitDepth}bit/${_formatSamplingRate(samplingRate)}';
    }
    if (bitDepth != null) return '${bitDepth}bit';
    if (samplingRate != null && samplingRate > 0) {
      return _formatSamplingRate(samplingRate);
    }
    return '';
  }

  String _normalizeQualityPartForCompare(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return '';
    final bitrateMatch = RegExp(
      r'(\d{2,4})\s*(k|kbps|kbit/s|kb/s)',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (bitrateMatch != null) return '${bitrateMatch.group(1)}k';
    return trimmed.toLowerCase().replaceAll(RegExp(r'\s+'), '');
  }

  void _appendUniqueQualityPart(List<String> parts, String part) {
    final candidate = part.trim();
    if (candidate.isEmpty) return;
    final normalized = _normalizeQualityPartForCompare(candidate);
    if (parts.any(
      (existing) => _normalizeQualityPartForCompare(existing) == normalized,
    )) {
      return;
    }
    parts.add(candidate);
  }

  Widget _buildQualityIndicator() {
    return Consumer(
      builder: (context, ref, child) {
        final playerState = ref.watch(
          playerProvider.select(
            (state) => (
              currentSong: state.currentSong,
              currentBitRateKbps: state.currentBitRateKbps,
              currentQuality: state.currentQuality,
              playbackSource: state.playbackSource,
            ),
          ),
        );
        final song = playerState.currentSong;
        final rawBitRate = playerState.currentBitRateKbps > 0
            ? playerState.currentBitRateKbps
            : ((song?.bitRate ?? 0) >= 10000
                  ? ((song?.bitRate ?? 0) ~/ 1000)
                  : (song?.bitRate ?? 0));
        final bitRateText = rawBitRate > 0 ? '${rawBitRate}Kbps' : '未知码率';
        final audioSpecText = _buildAudioSpecText(song);
        final parts = <String>[];
        IconData icon;

        if (song?.isPreview == true) {
          final qualityLabel = song?.previewQualityLabel?.trim();
          parts.add('试听');
          _appendUniqueQualityPart(
            parts,
            qualityLabel?.isNotEmpty == true ? qualityLabel! : '未知音质',
          );
          icon = AppIcons.headphones;
        } else {
          final quality =
              playerState.currentQuality ?? ref.watch(effectiveQualityProvider);
          final qualityLabel = switch (quality) {
            AudioQualityLevel.original => '原始无损',
            AudioQualityLevel.high => '高品质',
            AudioQualityLevel.standard => '标准',
            AudioQualityLevel.dataSaver => '流量节省',
            null => '未知音质',
          };
          final source = playerState.playbackSource ?? PlaybackSource.stream;
          switch (source) {
            case PlaybackSource.downloaded:
              parts.add('本地已下载');
              icon = AppIcons.offline;
            case PlaybackSource.cached:
              parts.add('本地缓存');
              icon = AppIcons.checkCircleOutline;
            case PlaybackSource.stream:
              final networkType = ref
                  .watch(currentNetworkTypeProvider)
                  .valueOrNull;
              parts.add(switch (networkType) {
                NetworkType.wifi => 'Wi-Fi',
                NetworkType.mobile => '移动数据',
                NetworkType.none => '无网络',
                null => '未知网络',
              });
              icon = networkType == NetworkType.none
                  ? AppIcons.offline
                  : AppIcons.cloud;
          }
          parts.add(qualityLabel);
        }

        if (_showBitRate) _appendUniqueQualityPart(parts, bitRateText);
        if (audioSpecText.isNotEmpty) {
          _appendUniqueQualityPart(parts, audioSpecText);
        }
        final text = parts.join(' · ');

        return EchoPressable(
          key: const ValueKey<String>('full_player_quality_metadata'),
          semanticLabel: '$text，${_showBitRate ? '点击收起码率' : '点击显示码率'}',
          onPressed: () => setState(() => _showBitRate = !_showBitRate),
          minimumSize: Size(
            context.echoInteraction.minimumTouchTarget,
            context.echoInteraction.minimumTouchTarget,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: context.echoSpacing.sm),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 16, color: context.echoColors.ink),
                SizedBox(width: context.echoSpacing.xs),
                Flexible(
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.echoTypography.metadata.copyWith(
                      color: context.echoColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PlayerTopBar extends StatelessWidget {
  const _PlayerTopBar({
    required this.song,
    required this.onClose,
    required this.onOpenActions,
    required this.onOpenSleepTimer,
  });

  final Song song;
  final VoidCallback onClose;
  final VoidCallback onOpenActions;
  final VoidCallback onOpenSleepTimer;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: context.echoSpacing.xs),
      child: SizedBox(
        height: 56,
        child: Row(
          children: <Widget>[
            _PlayerIconButton(
              icon: AppIcons.chevronDown,
              label: '收起播放器',
              onPressed: onClose,
            ),
            Expanded(
              child: SleepTimerPlayerStatus(
                onPressed: onOpenSleepTimer,
                inactive: Semantics(
                  header: true,
                  child: Text(
                    '正在播放',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: context.echoTypography.label.copyWith(
                      color: context.echoColors.ink,
                    ),
                  ),
                ),
              ),
            ),
            _PlayerIconButton(
              icon: AppIcons.more,
              label: '${song.title} 操作',
              onPressed: onOpenActions,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerLyricsPane extends ConsumerWidget {
  const _PlayerLyricsPane();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyricsAsync = ref.watch(currentLyricsProvider);
    return lyricsAsync.whenEchoContent(
      data: (lyrics) {
        if (lyrics == null || lyrics.isEmpty) {
          return const _PlayerLyricsMessage(
            icon: AppIcons.lyrics,
            title: '暂无歌词',
            description: '当前曲目没有可用的歌词内容。',
          );
        }
        final bestLyrics = lyrics.getBest();
        if (bestLyrics == null) {
          return const _PlayerLyricsMessage(
            icon: AppIcons.lyrics,
            title: '暂无歌词',
            description: '当前曲目没有可用的歌词内容。',
          );
        }
        return SyncedLyricsView(
          lyrics: bestLyrics,
          activePrimaryColor: context.echoColors.ink,
          activeSecondaryColor: context.echoColors.ink,
          inactivePrimaryColor: context.echoColors.muted,
          inactiveSecondaryColor: context.echoColors.muted,
        );
      },
      loading: () => const _PlayerLyricsLoading(),
      error: (error, stackTrace) => _PlayerLyricsMessage(
        icon: AppIcons.error,
        title: '歌词加载失败',
        description: '播放不受影响，可以立即重试。',
        actionLabel: '重试',
        onAction: () => ref.invalidate(currentLyricsProvider),
      ),
    );
  }
}

class _PlayerLyricsMessage extends StatelessWidget {
  const _PlayerLyricsMessage({
    required this.icon,
    required this.title,
    required this.description,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String description;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(context.echoSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Semantics(
              liveRegion: true,
              label: '$title，$description',
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(icon, size: 32, color: context.echoColors.ink),
                    SizedBox(height: context.echoSpacing.sm),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: context.echoTypography.title.copyWith(
                        color: context.echoColors.ink,
                      ),
                    ),
                    SizedBox(height: context.echoSpacing.xs),
                    Text(
                      description,
                      textAlign: TextAlign.center,
                      style: context.echoTypography.body.copyWith(
                        color: context.echoColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              SizedBox(height: context.echoSpacing.lg),
              EchoButton.secondary(label: actionLabel!, onPressed: onAction),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlayerLyricsLoading extends StatelessWidget {
  const _PlayerLyricsLoading();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: '歌词加载中',
      child: ExcludeSemantics(
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final width in <double>[220, 280, 196, 250]) ...<Widget>[
                  EchoSkeleton.line(width: width, height: 16),
                  SizedBox(height: context.echoSpacing.md),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Buffered playback progress with a 48dp interaction target.
class ProgressBar extends ConsumerStatefulWidget {
  const ProgressBar({super.key});

  @override
  ConsumerState<ProgressBar> createState() => _ProgressBarState();
}

class _ProgressBarState extends ConsumerState<ProgressBar>
    with SingleTickerProviderStateMixin {
  double? _dragValue;
  String? _dragSongId;
  late final AnimationController _loadingOpacityController;
  late final Animation<double> _loadingOpacity;
  bool _isLoadingPulseActive = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _loadingOpacityController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _loadingOpacity = Tween<double>(begin: 1, end: 0.52).animate(
      CurvedAnimation(
        parent: _loadingOpacityController,
        curve: Curves.easeInOut,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = context.echoReduceMotion;
    if (_reduceMotion) {
      _loadingOpacityController
        ..stop()
        ..value = 0;
      _isLoadingPulseActive = false;
    }
  }

  @override
  void dispose() {
    _loadingOpacityController.dispose();
    super.dispose();
  }

  void _syncLoadingPulse(bool shouldPulse) {
    final resolved = shouldPulse && !_reduceMotion;
    if (resolved == _isLoadingPulseActive) return;
    _isLoadingPulseActive = resolved;
    if (resolved) {
      _loadingOpacityController.repeat(reverse: true);
    } else {
      _loadingOpacityController
        ..stop()
        ..value = 0;
    }
  }

  void _clearSeekSession() {
    _dragValue = null;
    _dragSongId = null;
  }

  void _cancelSeekSession() {
    if (_dragValue == null && _dragSongId == null) return;
    setState(_clearSeekSession);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(
      playerProvider.select((state) => state.currentSong?.id),
      (previous, next) {
        if (previous != next) _cancelSeekSession();
      },
    );
    final state = ref.watch(
      playerProvider.select(
        (state) => (
          songId: state.currentSong?.id,
          position: state.position,
          duration: state.duration,
          buffered: state.bufferedPosition,
          processing: state.processingState,
        ),
      ),
    );
    final isLoading =
        state.processing == ProcessingState.loading ||
        state.processing == ProcessingState.buffering;
    _syncLoadingPulse(isLoading);

    final maxMilliseconds = state.duration.inMilliseconds > 0
        ? state.duration.inMilliseconds.toDouble()
        : 1.0;
    final activeDragValue = _dragSongId == state.songId ? _dragValue : null;
    final sliderValue =
        (activeDragValue ?? state.position.inMilliseconds.toDouble()).clamp(
          0.0,
          maxMilliseconds,
        );
    final bufferedValue = state.buffered.inMilliseconds
        .toDouble()
        .clamp(0.0, maxMilliseconds)
        .toDouble();
    final displayPosition = activeDragValue == null
        ? state.position
        : Duration(milliseconds: activeDragValue.round());
    final progressLabel =
        '${_formatDuration(displayPosition)} / ${_formatDuration(state.duration)}';
    final timeStyle = context.echoTypography.metadata.copyWith(
      color: context.echoColors.muted,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: context.echoInteraction.minimumTouchTarget,
          child: AnimatedBuilder(
            animation: _loadingOpacity,
            builder: (context, child) => Opacity(
              opacity: isLoading && !_reduceMotion ? _loadingOpacity.value : 1,
              child: child,
            ),
            child: EchoPlayerScrubber(
              key: ValueKey<String?>(state.songId),
              value: sliderValue,
              min: 0,
              max: maxMilliseconds,
              secondaryValue: bufferedValue,
              semanticStep: 10000,
              semanticLabel: '播放进度',
              semanticValue: progressLabel,
              semanticValueFormatter: (value) {
                final position = Duration(milliseconds: value.round());
                return '${_formatDuration(position)} / '
                    '${_formatDuration(state.duration)}';
              },
              activeColor: context.echoColors.accent,
              secondaryColor: context.echoColors.accent.withValues(alpha: 0.42),
              inactiveColor: context.echoColors.divider,
              thumbColor: context.echoColors.ink,
              onChangeStart: state.duration <= Duration.zero
                  ? null
                  : (value) {
                      setState(() {
                        _dragSongId = state.songId;
                        _dragValue = value;
                      });
                    },
              onChanged: state.duration <= Duration.zero
                  ? null
                  : (value) {
                      if (_dragSongId != state.songId) return;
                      setState(() => _dragValue = value);
                    },
              onChangeEnd: state.duration <= Duration.zero
                  ? null
                  : (endedValue) {
                      final sessionSongId = _dragSongId;
                      final value = (_dragValue ?? endedValue)
                          .clamp(0.0, maxMilliseconds)
                          .toDouble();
                      setState(_clearSeekSession);
                      if (sessionSongId == null ||
                          sessionSongId != state.songId) {
                        return;
                      }
                      HapticFeedback.selectionClick();
                      unawaited(
                        ref
                            .read(playerProvider.notifier)
                            .seek(Duration(milliseconds: value.round())),
                      );
                    },
              onChangeCancel: state.duration <= Duration.zero
                  ? null
                  : (_) => _cancelSeekSession(),
            ),
          ),
        ),
        ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: context.echoSpacing.sm),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(_formatDuration(displayPosition), style: timeStyle),
                Text(_formatDuration(state.duration), style: timeStyle),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static String _formatDuration(Duration duration) {
    final safe = duration.isNegative ? Duration.zero : duration;
    final minutes = safe.inMinutes;
    final seconds = safe.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

/// The primary transport zone contains only previous, play/pause, and next.
/// Position ticks and secondary utility state stay outside its dependency set.
class PlaybackControls extends ConsumerWidget {
  const PlaybackControls({super.key, this.compact = false, this.onSkip});

  final Future<void> Function(int direction)? onSkip;

  // The Remix play glyph has a centered advance box, but its triangular ink
  // mass sits to the left of that center. Shift it by the measured optical
  // correction so it reads centered inside the circular transport control.
  static const double _playIconOpticalCorrection = 0.09;

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      playerProvider.select(
        (state) => (
          isPlaying: state.isPlaying,
          hasPrevious: state.hasPrevious,
          hasNext: state.hasNext,
        ),
      ),
    );

    final playDimension = compact ? 56.0 : 64.0;
    final playIconSize = compact ? 30.0 : 32.0;
    final buttons = <Widget>[
      _PlayerIconButton(
        icon: AppIcons.previous,
        label: '上一首',
        iconSize: 30,
        onPressed: !state.hasPrevious
            ? null
            : () => unawaited(
                onSkip?.call(-1) ??
                    ref.read(playerProvider.notifier).previous(),
              ),
      ),
      _PlayerIconButton(
        icon: state.isPlaying ? AppIcons.pause : AppIcons.play,
        label: state.isPlaying ? '暂停' : '播放',
        iconBuilder: EchoAnimatedIconSwitcher.playback,
        emphasized: true,
        dimension: playDimension,
        iconSize: playIconSize,
        iconOffset: state.isPlaying
            ? Offset.zero
            : Offset(playIconSize * _playIconOpticalCorrection, 0),
        onPressed: () =>
            unawaited(ref.read(playerProvider.notifier).togglePlayPause()),
      ),
      _PlayerIconButton(
        icon: AppIcons.next,
        label: '下一首',
        iconSize: 30,
        onPressed: !state.hasNext
            ? null
            : () => unawaited(
                onSkip?.call(1) ?? ref.read(playerProvider.notifier).next(),
              ),
      ),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: buttons,
        ),
      ),
    );
  }
}

class _PlayerUtilityBar extends ConsumerWidget {
  const _PlayerUtilityBar({
    super.key,
    required this.currentSong,
    required this.showLyrics,
    required this.onToggleLyrics,
    required this.onOpenQueue,
  });

  final Song currentSong;
  final bool showLyrics;
  final VoidCallback onToggleLyrics;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(
      playerProvider.select(
        (state) => (
          shuffleEnabled: state.shuffleEnabled,
          loopMode: state.loopMode,
          starred: state.currentSong?.starred ?? currentSong.starred,
        ),
      ),
    );
    final mode = state.shuffleEnabled
        ? PlaybackMode.shuffle
        : state.loopMode == LoopMode.one
        ? PlaybackMode.repeatOne
        : PlaybackMode.repeatAll;
    final modeIcon = switch (mode) {
      PlaybackMode.shuffle => AppIcons.shuffle,
      PlaybackMode.repeatAll => AppIcons.repeat,
      PlaybackMode.repeatOne => AppIcons.repeatOne,
    };
    final modeLabel = switch (mode) {
      PlaybackMode.shuffle => '随机播放，点击切换到列表循环',
      PlaybackMode.repeatAll => '列表循环，点击切换到单曲循环',
      PlaybackMode.repeatOne => '单曲循环，点击切换到随机播放',
    };

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: <Widget>[
            _PlayerIconButton(
              icon: modeIcon,
              label: modeLabel,
              selected: mode != PlaybackMode.repeatAll,
              onPressed: () {
                ref.read(playerProvider.notifier).cyclePlaybackMode();
              },
            ),
            _PlayerIconButton(
              icon: showLyrics ? AppIcons.lyricsFilled : AppIcons.lyrics,
              label: showLyrics ? '显示封面' : '显示歌词',
              selected: showLyrics,
              onPressed: onToggleLyrics,
            ),
            _PlayerIconButton(
              icon: AppIcons.queue,
              label: '播放队列',
              onPressed: onOpenQueue,
            ),
            _PlayerIconButton(
              icon: state.starred ? AppIcons.heart : AppIcons.heartOutline,
              label: state.starred ? '取消红心' : '红心',
              selected: state.starred,
              iconBuilder: EchoAnimatedIconSwitcher.favorite,
              enableHaptics: state.starred,
              onPressed: () {
                if (!state.starred) HapticFeedback.lightImpact();
                ref.read(playerProvider.notifier).toggleFavorite();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerIconButton extends StatelessWidget {
  const _PlayerIconButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.emphasized = false,
    this.dimension = 48,
    this.iconSize = 22,
    this.iconOffset = Offset.zero,
    this.iconBuilder,
    this.enableHaptics = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;
  final bool emphasized;
  final double dimension;
  final double iconSize;
  final Offset iconOffset;
  final Widget Function(Icon icon)? iconBuilder;
  final bool enableHaptics;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final enabled = onPressed != null;
    final foreground = emphasized
        ? EchoColors.readableOn(colors.ink)
        : enabled
        ? colors.ink
        : colors.onDisabled;
    final background = emphasized
        ? colors.ink
        : selected
        ? colors.ink.withValues(alpha: 0.14)
        : Colors.transparent;

    final glyph = Icon(icon, size: iconSize, color: foreground);
    return EchoPressable(
      semanticLabel: label,
      selected: selected,
      onPressed: onPressed,
      enableHaptics: enableHaptics,
      scaleOnPress: true,
      minimumSize: Size.square(dimension),
      borderRadius: context.echoRadii.pill,
      child: SizedBox.square(
        dimension: dimension,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: background,
            borderRadius: context.echoRadii.pill,
            border: !emphasized && selected
                ? Border.all(color: colors.accent)
                : null,
          ),
          child: Center(
            child: Transform.translate(
              key: emphasized
                  ? const ValueKey<String>(
                      'full_player_primary_transport_glyph',
                    )
                  : null,
              offset: iconOffset,
              child: iconBuilder?.call(glyph) ?? glyph,
            ),
          ),
        ),
      ),
    );
  }
}
