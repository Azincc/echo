import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup, GlassButtonGroup, GlassButtonGroupItem;

import '../../../core/design/echo_design.dart';
import '../../../core/utils/logger.dart';
import '../../../data/models/song.dart';
import '../../../providers/lyrics_cover_provider.dart';
import '../../../providers/lyric_calibration_provider.dart';
import '../../../providers/palette_provider.dart';
import '../../../providers/player_provider.dart';
import '../../library/widgets/add_to_playlist_sheet.dart';
import '../widgets/full_player_artwork.dart';
import '../widgets/player_quality_badge.dart';
import '../widgets/play_queue_sheet.dart';
import '../widgets/lyric_calibration_sheet.dart';
import '../widgets/player_motion.dart';
import '../widgets/player_palette_transition.dart';
import '../widgets/player_scrubber.dart';
import '../widgets/player_stage.dart';
import '../widgets/sleep_timer_sheet.dart';
import '../widgets/song_options_sheet.dart';
import '../widgets/synced_lyrics_view.dart';

/// A single normalized coordinate drives both gesture directions, the stage
/// surface, and the shell. A reverse during push starts at the painted value.
///
/// The stage handles its own shared elements. A PageRoute asks HeroController
/// to lay it out offstage at zero, leaving the dock empty for the first frame.
class FullPlayerRoute extends ModalRoute<void> {
  FullPlayerRoute({
    required Duration duration,
    this.initialExpansion = 0,
    this.depth,
    this.measureOrigin,
    this.panelKey,
  }) : origin = measureOrigin?.call(),
       transitionDuration = duration;

  static const _interactiveAt = .92;

  @override
  final Duration transitionDuration;

  @override
  bool get opaque => true;

  @override
  bool get maintainState => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => HeroMode(enabled: false, child: FullPlayerPage._routed(this));

  final GlobalKey? panelKey;
  final double initialExpansion;
  final PlayerDepthController? depth;
  final ValueGetter<Rect?>? measureOrigin;
  Rect? origin;

  @override
  AnimationController createAnimationController() {
    final a = super.createAnimationController();
    a.value = initialExpansion.clamp(0.0, 1.0);
    return a;
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    if (transitionDuration == Duration.zero) return null;
    return _springTo(forward ? 1 : 0);
  }

  SpringSimulation _springTo(double target) {
    return SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 600, damping: 49),
      controller!.value,
      target,
      0,
      snapToEnd: true,
      tolerance: const Tolerance(distance: .001, velocity: .035),
    );
  }

  void _updateDepth() => depth?.update(this, controller!.value);

  @override
  TickerFuture didPush() {
    Logger.infoWithTag(
      'PLAYER',
      'open full_player drag=${initialExpansion > 0}',
    );
    depth?.claim(this);
    if (depth != null && transitionDuration != Duration.zero) {
      controller!.addListener(_updateDepth);
      _updateDepth();
    }
    return super.didPush();
  }

  bool _dragging = false;
  bool _holdsUserGesture = false;
  bool _popping = false;
  bool _disposed = false;
  double _dragOrigin = 1;

  void _beginUserGesture() {
    if (_holdsUserGesture || _disposed) return;
    final nav = navigator;
    if (nav == null || !nav.mounted) return;
    _holdsUserGesture = true;
    nav.didStartUserGesture();
  }

  void _releaseUserGesture() {
    if (!_holdsUserGesture) return;
    controller?.removeListener(_checkSettle);
    _holdsUserGesture = false;
    final nav = navigator;
    if (nav != null && nav.mounted) {
      nav.didStopUserGesture();
    }
  }

  void _releaseOrTrackUserGesture() {
    if (!_holdsUserGesture) return;
    controller?.removeListener(_checkSettle);
    controller?.addListener(_checkSettle);
    _checkSettle();
  }

  void _checkSettle() {
    final animation = controller;
    // Navigator itself ignores touches until didStopUserGesture. Unlock a
    // returning stage at the same point as the page's own hit testing.
    if (_disposed ||
        animation == null ||
        !animation.isAnimating ||
        (animation.status == AnimationStatus.forward &&
            animation.value >= _interactiveAt)) {
      _releaseUserGesture();
    }
  }

  void updateDrag(double distance, double height) {
    if (_disposed || !isCurrent || height <= 0) return;
    if (!_dragging) {
      if (distance <= 0 ||
          isFirst ||
          controller!.value < _interactiveAt ||
          controller!.status == AnimationStatus.reverse ||
          navigator!.userGestureInProgress) {
        return;
      }
      origin = measureOrigin?.call() ?? origin;
      _dragging = true;
      if (transitionDuration == Duration.zero) return;
      _dragOrigin = controller!.value;
      _beginUserGesture();
      controller!.reverse();
      controller!.stop();
    }
    if (transitionDuration == Duration.zero) return;
    // Keep the route alive until the finger releases, even at the bottom edge.
    final travel = origin?.top ?? height;
    controller!.value =
        (_dragOrigin - distance / (travel > 0 ? travel : height)).clamp(
          0.001,
          1.0,
        );
  }

  void endDrag({required bool dismiss}) {
    if (!_dragging) return;
    _dragging = false;
    final nav = navigator;
    if (_disposed || nav == null) {
      _releaseUserGesture();
      return;
    }
    if (transitionDuration == Duration.zero) {
      if (isCurrent && dismiss) nav.pop();
      _releaseUserGesture();
      return;
    }
    final animation = controller!;
    if (isCurrent && dismiss) {
      nav.pop();
    } else if (isActive && !animation.isCompleted) {
      animation.animateWith(_springTo(1));
    }
    _releaseOrTrackUserGesture();
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    if (nextRoute != null && isActive && (_dragging || _holdsUserGesture)) {
      _dragging = false;
      if (!_disposed && controller != null) {
        controller!.value = controller!.upperBound;
      }
      _releaseUserGesture();
    }
    super.didChangeNext(nextRoute);
  }

  @override
  bool didPop(void result) {
    _dragging = false;
    if (controller!.isCompleted) origin = measureOrigin?.call() ?? origin;
    _popping = true;
    final popped = super.didPop(result);
    _popping = false;
    _releaseOrTrackUserGesture();
    return popped;
  }

  @override
  void didComplete(void result) {
    Logger.infoWithTag('PLAYER', 'close full_player');
    _dragging = false;
    if (_popping) {
      _releaseOrTrackUserGesture();
    } else {
      _releaseUserGesture();
    }
    super.didComplete(result);
  }

  @override
  void dispose() {
    _disposed = true;
    controller?.removeListener(_updateDepth);
    depth?.release(this);
    _dragging = false;
    _releaseUserGesture();
    super.dispose();
  }
}

/// Echo's immersive now-playing scene.
class FullPlayerPage extends ConsumerStatefulWidget {
  const FullPlayerPage({super.key}) : _route = null;
  const FullPlayerPage._routed(this._route);

  // Only the atmosphere needs to observe isCurrent when a sheet covers us.
  // Passing the route keeps the entire player out of that dependency.
  final FullPlayerRoute? _route;

  /// Render the actual transport in the dock overlay, without pushing a route
  /// or fetching lyrics and refreshing metadata on a canceled gesture.
  static Widget Function(Rect, double) previewBuilder({
    required Song song,
    required EchoMediaVisuals visuals,
    required bool playing,
    required GlobalKey panelKey,
  }) {
    final header = _PlayerTopBar(
      song: song,
      onClose: _ignore,
      onOpenActions: _ignore,
      onOpenSleepTimer: _ignore,
    );
    final actions = _TrackActions(song: song, onOpenActions: _ignore);
    final controls = _StageControls.builder(panelKey: panelKey);
    return (origin, progress) => PlayerStage(
      preview: true,
      settled: false,
      song: song,
      visuals: visuals,
      playing: playing,
      origin: origin,
      progress: progress,
      header: header,
      actions: actions,
      controls: controls,
    );
  }

  static void _ignore() {}

  @override
  ConsumerState<FullPlayerPage> createState() => _FullPlayerPageState();
}

class _FullPlayerPageState extends ConsumerState<FullPlayerPage>
    with TickerProviderStateMixin {
  bool _showLyrics = false;
  bool _isClosingRoute = false;
  double _dismissDistance = 0;
  int? _requestedDirection;
  int _trackDirection = 1;

  late final AnimationController _lyricsController;
  late final CurvedAnimation _lyricsProgress;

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

  Animation<double>? _entrance;
  late bool _settled = widget._route == null;
  late bool _lyricsReady = widget._route == null;
  bool _settling = false;
  bool _refreshed = false;

  void _scheduleOnlineRefresh() {
    if (_refreshed) return;
    _refreshed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget._route?.isActive == false) return;
      ref.read(playerProvider.notifier).refreshCurrentSongWhenOnline();
    });
  }

  void _handleEntranceStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _settling) return;
    _settling = true;
    _entrance?.removeStatusListener(_handleEntranceStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget._route?.isActive == false) return;
      setState(() => _settled = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget._route?.isActive == false) return;
        setState(() => _lyricsReady = true);
        _scheduleOnlineRefresh();
      });
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entrance == null) {
      _entrance = widget._route?.animation ?? kAlwaysCompleteAnimation;
      if (context.echoReduceMotion) {
        _settled = true;
        _lyricsReady = true;
      }
      if (_entrance!.isCompleted && (_settled && _lyricsReady)) {
        _settling = true;
        _scheduleOnlineRefresh();
      } else {
        _entrance!.addStatusListener(_handleEntranceStatus);
        _handleEntranceStatus(_entrance!.status);
      }
    }
    final motion = context.echoMotion;
    final stateDuration = motion.resolve(context, motion.state);
    _lyricsController.duration = stateDuration;

    if (context.echoReduceMotion) {
      _lyricsController.value = _showLyrics ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _entrance?.removeStatusListener(_handleEntranceStatus);
    _lyricsProgress.dispose();
    _lyricsController.dispose();
    super.dispose();
  }

  Future<void> _closeToMini() async {
    if (_isClosingRoute || !mounted) return;
    _isClosingRoute = true;
    final navigator = Navigator.of(context);
    final route = widget._route ?? ModalRoute.of(context);
    var didPop = false;

    try {
      final motion = context.echoMotion;
      final settleDuration = motion.resolve(context, motion.feedback);
      if (_showLyrics || _lyricsController.value > 0) {
        setState(() => _showLyrics = false);
        if (settleDuration == Duration.zero) {
          _lyricsController.value = 0;
        } else {
          try {
            await _lyricsController
                .animateBack(0, duration: settleDuration, curve: motion.easeOut)
                .orCancel;
          } on TickerCanceled {
            // A reduced-motion change can complete the collapse immediately.
            if (!mounted || _lyricsController.value != 0) return;
          }
        }
        if (!mounted) return;
        await WidgetsBinding.instance.endOfFrame;
      }

      if (!mounted) return;
      if (route?.isCurrent ?? true) {
        navigator.pop();
        didPop = true;
      }
    } finally {
      if (!didPop) {
        _isClosingRoute = false;
      }
    }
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
    final route = widget._route;
    if (route == null) return child;
    return _FullPlayerDismissSurface(
      route: route,
      onDistanceChanged: (distance) => _dismissDistance = distance,
      getDistance: () => _dismissDistance,
      child: child,
    );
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
    visuals: ref.read(
      themedPlayerVisualsProvider(Theme.of(context).brightness),
    ),
  );

  void _showSongActions(Song song) {
    final timingKey = _showLyrics
        ? ref.read(currentLyricCalibrationKeyProvider)
        : null;
    final mediaVisuals = ref.read(
      themedPlayerVisualsProvider(Theme.of(context).brightness),
    );
    unawaited(
      showSongOptionsSheet(
        context: context,
        song: song,
        mode: song.isPreview
            ? SongOptionsSheetMode.offlineOnly
            : SongOptionsSheetMode.full,
        mediaVisuals: mediaVisuals,
        extraActions: [
          if (timingKey != null)
            SongOptionsExtraAction(
              icon: AppIcons.tune,
              title: '歌词时间校准',
              opensRoute: true,
              onPressed: () => showLyricCalibrationSheet(
                context: context,
                timingKey: timingKey,
                visuals: mediaVisuals,
              ),
            ),
          SongOptionsExtraAction(
            icon: AppIcons.timer,
            title: '睡眠定时器',
            opensRoute: true,
            onPressed: _openSleepTimer,
          ),
        ],
      ),
    );
  }

  void _toggleLyrics() {
    if (_isClosingRoute) return;
    final next = !_showLyrics;
    Logger.infoWithTag('PLAYER', 'lyrics visible=$next');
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
    final (currentSong, _, _, _, _) = ref.watch(
      playerProvider.select(
        (s) => (
          s.currentSong,
          s.currentSong?.artworkReference,
          s.currentSong?.title,
          s.currentSong?.artist,
          s.currentSong?.album,
        ),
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
                      padding: EdgeInsets.symmetric(
                        horizontal: context.echoSpacing.xs,
                        vertical: context.echoSpacing.xxs,
                      ),
                      child: _PlayerIconButton(
                        floating: true,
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

    final visuals = ref.watch(
      themedPlayerVisualsProvider(Theme.of(context).brightness),
    );
    final route = widget._route;
    final expansion = route?.animation ?? kAlwaysCompleteAnimation;
    final playing = ref.watch(playerProvider.select((s) => s.isPlaying));
    // The spring only updates geometry. Keep the glass and Riverpod
    // subscriptions stable across ticks, including the reverse gesture.
    final lyricHint = _lyricsReady
        ? IgnorePointer(
            ignoring: _showLyrics,
            child: FadeTransition(
              opacity: ReverseAnimation(_lyricsProgress),
              child: _LyricPreview(onTap: _toggleLyrics),
            ),
          )
        : null;
    final header = _dismissSurface(
      _PlayerTopBar(
        song: currentSong,
        onClose: _closeToMini,
        onOpenActions: () => _showSongActions(currentSong),
        onOpenSleepTimer: _openSleepTimer,
      ),
    );
    final actions = _TrackActions(
      song: currentSong,
      onOpenActions: () => _showSongActions(currentSong),
    );
    final controls = _StageControls.builder(
      panelKey: route?.panelKey,
      showLyrics: _showLyrics,
      onSkip: _skipTrack,
      onToggleLyrics: _toggleLyrics,
      onOpenQueue: () => unawaited(showPlayQueueSheet(context: context)),
      onOpenSleepTimer: _openSleepTimer,
    );
    return PlayerPaletteTransition(
      visuals: visuals,
      role: EchoMediaSurfaceRole.stage,
      child: PopScope<void>(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (!didPop) await _closeToMini();
        },
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: AnimatedBuilder(
            animation: expansion,
            builder: (context, _) {
              final progress = context.echoReduceMotion ? 1.0 : expansion.value;
              return IgnorePointer(
                ignoring:
                    progress < FullPlayerRoute._interactiveAt ||
                    expansion.status == AnimationStatus.reverse,
                child: PlayerStage(
                  song: currentSong,
                  visuals: visuals,
                  progress: progress,
                  playing: playing,
                  settled: _settled,
                  origin: route?.origin,
                  direction: _trackDirection,
                  lyricHint: lyricHint,
                  header: header,
                  holdHeader: route?._dragging ?? false,
                  artwork: (size, growth, radius) =>
                      _buildMediaStage(currentSong, size, growth, radius),
                  actions: actions,
                  controls: controls,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMediaStage(
    Song song,
    double coverSize,
    double growth,
    double? radius,
  ) {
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
                          expansion: growth,
                          compactRadius: radius,
                          direction: _trackDirection,
                          allowFullResolution: _settled,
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
}

class _StageControls extends StatelessWidget {
  const _StageControls({
    super.key,
    required this.visibleHeight,
    required this.compact,
    required this.transport,
    required this.utility,
  });

  final double visibleHeight;
  final bool compact;
  final Widget transport;
  final Widget utility;

  static Widget Function(bool, double) builder({
    GlobalKey? panelKey,
    Future<void> Function(int direction)? onSkip,
    bool showLyrics = false,
    VoidCallback onToggleLyrics = FullPlayerPage._ignore,
    VoidCallback onOpenQueue = FullPlayerPage._ignore,
    VoidCallback onOpenSleepTimer = FullPlayerPage._ignore,
  }) {
    const transportKey = ValueKey('full_player_transport_controls');
    PlaybackControls? regular;
    PlaybackControls? small;
    final utility = _PlayerUtilityBar(
      key: const ValueKey('full_player_utility_bar'),
      showLyrics: showLyrics,
      onOpenSleepTimer: onOpenSleepTimer,
      onToggleLyrics: onToggleLyrics,
      onOpenQueue: onOpenQueue,
    );
    return (compact, visible) => _StageControls(
      key: panelKey,
      visibleHeight: visible,
      compact: compact,
      transport: compact
          ? (small ??= PlaybackControls(
              key: transportKey,
              compact: true,
              onSkip: onSkip,
            ))
          : (regular ??= PlaybackControls(key: transportKey, onSkip: onSkip)),
      utility: utility,
    );
  }

  @override
  Widget build(BuildContext context) {
    final gap = PlayerStage.controlGap(compact);
    // PlayerStage already fades this entire panel. Slide each row into its
    // slot as it clears the bottom edge, without another opacity layer over
    // the glass. At rest the spring can travel beyond the row bounds.
    Widget reveal(double threshold, Widget child) {
      final progress = Curves.easeOut.transform(
        ((visibleHeight - threshold + 6) / 22).clamp(0.0, 1.0),
      );
      return Visibility(
        visible: progress > 0,
        maintainSize: true,
        maintainState: true,
        maintainAnimation: true,
        child: ClipRect(
          clipBehavior: progress == 1 ? Clip.none : Clip.hardEdge,
          child: FractionalTranslation(
            translation: Offset(0, 1 - progress),
            child: child,
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: GlassBackdropGroup(
        child: Column(
          key: const ValueKey<String>('full_player_control_panel'),
          children: <Widget>[
            reveal(32, const EchoGlassContentOpacity(child: ProgressBar())),
            SizedBox(height: gap),
            reveal(
              PlayerStage.progressHeight +
                  gap +
                  PlayerStage.transportHeight(compact),
              transport,
            ),
            SizedBox(height: gap),
            reveal(PlayerStage.controlHeight(compact) - 3, utility),
          ],
        ),
      ),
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
        child: EchoGlassCluster(
          blurBackdrop: false,
          child: Row(
            children: <Widget>[
              _PlayerIconButton(
                floating: true,
                icon: AppIcons.chevronDown,
                label: '收起播放器',
                onPressed: onClose,
              ),
              Expanded(
                child: EchoGlassContentOpacity(
                  child: SleepTimerPlayerStatus(
                    onPressed: onOpenSleepTimer,
                    inactive: const _PlayerQueueTitle(),
                  ),
                ),
              ),
              _PlayerIconButton(
                floating: true,
                icon: AppIcons.more,
                label: '${song.title} 操作',
                onPressed: onOpenActions,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerQueueTitle extends ConsumerWidget {
  const _PlayerQueueTitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (source, index, length, back, album, preview) = ref.watch(
      playerProvider.select(
        (s) => (
          s.sourceLabel.trim(),
          s.currentIndex,
          s.queue.length,
          s.isPreviewSession ? s.restoreLabel : null,
          s.albumQueue ? s.currentSong?.album?.trim() : null,
          s.currentSong?.isPreview == true,
        ),
      ),
    );
    final title = back != null
        ? '返回 $back'
        : source.isNotEmpty
        ? source
        : album != null && album.isNotEmpty
        ? album
        : preview
        ? '试听队列'
        : length > 1
        ? '播放队列 · $length 首'
        : '播放队列';
    final location = length > 1 && index >= 0 && index < length
        ? '第 ${index + 1} 首，共 $length 首，'
        : '';
    return EchoPressable(
      semanticLabel: back == null
          ? '正在播放，$title，$location打开播放队列'
          : '结束试听，返回$back',
      feedbackAlignment: Alignment.center,
      borderRadius: context.echoRadii.control,
      onPressed: () => back == null
          ? unawaited(showPlayQueueSheet(context: context))
          : unawaited(ref.read(playerProvider.notifier).restorePreviousQueue()),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.echoSpacing.sm,
          vertical: context.echoSpacing.xxs,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '正在播放',
                  style: context.echoTypography.metadata.copyWith(
                    fontSize: 11.5,
                    height: 1.2,
                    letterSpacing: .65,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (back != null) ...[
                    EchoIcon(
                      AppIcons.restorePlayback,
                      size: 16,
                      color: context.echoColors.ink,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.32),
                      style: context.echoTypography.title.copyWith(
                        fontSize: 15,
                        height: 1.12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackActions extends ConsumerWidget {
  const _TrackActions({required this.song, required this.onOpenActions});
  final Song song;
  final VoidCallback onOpenActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final starred = ref.watch(
      playerProvider.select((s) => s.currentSong?.starred ?? false),
    );
    if (song.isPreview) {
      return _PlayerIconButton(
        icon: AppIcons.more,
        floating: true,
        label: '试听操作',
        onPressed: onOpenActions,
      );
    }
    return EchoGlassCluster(
      blurBackdrop: false,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: context.echoSpacing.xxs,
        children: [
          _PlayerIconButton(
            floating: true,
            icon: starred ? AppIcons.heart : AppIcons.heartOutline,
            label: starred ? '取消红心' : '红心',
            selected: starred,
            iconSize: 25,
            iconBuilder: EchoAnimatedIconSwitcher.favorite,
            haptic: starred ? EchoHaptic.control : EchoHaptic.detent,
            onPressed: () => ref.read(playerProvider.notifier).toggleFavorite(),
          ),
          _PlayerIconButton(
            floating: true,
            icon: AppIcons.playlistAdd,
            label: '添加到歌单',
            iconSize: 24,
            onPressed: () => unawaited(
              showAddToPlaylistSheet(context: context, songs: [song]),
            ),
          ),
        ],
      ),
    );
  }
}

class _LyricPreview extends ConsumerWidget {
  const _LyricPreview({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(currentLyricsProvider).asData?.value?.getBest();
    if (lyrics == null || !lyrics.synced || lyrics.lines.isEmpty) {
      return const SizedBox.shrink();
    }
    final calibration = ref.watch(currentLyricCalibrationMsProvider);
    final index = ref.watch(
      playerProvider.select(
        (s) => lyrics.lineIndexAt(s.position, calibrationMs: calibration),
      ),
    );
    if (index < 0) return const SizedBox.shrink();
    final line = lyrics.lines[index].value
        .trim()
        .split(RegExp(r'[\r\n]+'))
        .first;
    if (line.isEmpty) return const SizedBox.shrink();
    return EchoPressable(
      onPressed: onTap,
      semanticLabel: '当前歌词，$line，打开歌词',
      feedbackAlignment: Alignment.center,
      borderRadius: context.echoRadii.pill,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.echoSpacing.sm,
          vertical: context.echoSpacing.xs,
        ),
        child: EchoKeyedSwitcher(
          token: line,
          duration: context.echoMotion.resolve(
            context,
            context.echoMotion.state,
          ),
          child: Text(
            line,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: context.echoTypography.label.copyWith(
              color: context.echoColors.muted,
              fontWeight: FontWeight.w500,
              fontSize: 14,
            ),
          ),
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
          calibrationMs: ref.watch(currentLyricCalibrationMsProvider),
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

    Widget clock(Duration time, AlignmentDirectional alignment) => Expanded(
      child: ExcludeSemantics(
        child: Align(
          alignment: alignment,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(_formatDuration(time), style: timeStyle),
          ),
        ),
      ),
    );
    return SizedBox(
      height: PlayerStage.progressHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: 48,
            child: Row(
              children: [
                clock(displayPosition, AlignmentDirectional.centerStart),
                Expanded(
                  flex: 3,
                  child: Center(
                    child: PlayerQualityBadge(key: ValueKey(state.songId)),
                  ),
                ),
                clock(state.duration, AlignmentDirectional.centerEnd),
              ],
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: context.echoInteraction.minimumTouchTarget,
            child: FadeTransition(
              opacity: _loadingOpacity,
              child: EchoPlayerScrubber(
                key: ValueKey<String?>(state.songId),
                value: sliderValue,
                min: 0,
                max: maxMilliseconds,
                secondaryValue: bufferedValue,
                semanticStep: 10000,
                seekLabel: (value) =>
                    _formatDuration(Duration(milliseconds: value.round())),
                semanticLabel: '播放进度',
                semanticValue: progressLabel,
                semanticValueFormatter: (value) {
                  final position = Duration(milliseconds: value.round());
                  return '${_formatDuration(position)} / '
                      '${_formatDuration(state.duration)}';
                },
                activeColor: context.echoColors.accent,
                secondaryColor: context.echoColors.ink.withValues(alpha: .28),
                inactiveColor: context.echoColors.ink.withValues(alpha: .32),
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
        ],
      ),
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

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!Visibility.of(context)) {
      return SizedBox(height: PlayerStage.transportHeight(compact));
    }
    final state = ref.watch(
      playerProvider.select(
        (state) => (
          showPause: state.pauseControlVisible,
          hasPrevious: state.hasPrevious,
          hasNext: state.hasNext,
        ),
      ),
    );

    final playDimension = PlayerStage.transportHeight(compact);
    final playIconSize = compact ? 38.0 : 44.0;
    final buttons = <Widget>[
      _PlayerIconButton(
        dimension: compact ? 56 : 64,
        floating: true,
        icon: AppIcons.previous,
        label: '上一首',
        haptic: EchoHaptic.detent,
        iconSize: compact ? 32 : 36,
        onPressed: !state.hasPrevious
            ? null
            : () => unawaited(
                onSkip?.call(-1) ??
                    ref.read(playerProvider.notifier).previous(),
              ),
      ),
      _PlayerIconButton(
        icon: state.showPause ? AppIcons.pause : AppIcons.play,
        label: state.showPause ? '暂停' : '播放',
        iconBuilder: EchoAnimatedIconSwitcher.playback,
        emphasized: true,
        floating: true,
        dimension: playDimension,
        iconSize: playIconSize,
        onPressed: () =>
            unawaited(ref.read(playerProvider.notifier).togglePlayPause()),
      ),
      _PlayerIconButton(
        dimension: compact ? 56 : 64,
        floating: true,
        icon: AppIcons.next,
        label: '下一首',
        haptic: EchoHaptic.detent,
        iconSize: compact ? 32 : 36,
        onPressed: !state.hasNext
            ? null
            : () => unawaited(
                onSkip?.call(1) ?? ref.read(playerProvider.notifier).next(),
              ),
      ),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 304),
        child: EchoGlassCluster(
          blurBackdrop: false,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: buttons,
          ),
        ),
      ),
    );
  }
}

class _PlayerUtilityBar extends ConsumerWidget {
  const _PlayerUtilityBar({
    super.key,
    required this.onOpenSleepTimer,
    required this.showLyrics,
    required this.onToggleLyrics,
    required this.onOpenQueue,
  });

  final VoidCallback onOpenSleepTimer;
  final bool showLyrics;
  final VoidCallback onToggleLyrics;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!Visibility.of(context)) {
      return const SizedBox(height: PlayerStage.utilityHeight);
    }
    final state = ref.watch(
      playerProvider.select(
        (state) => (
          shuffleEnabled: state.shuffleEnabled,
          loopMode: state.loopMode,
          timer: state.sleepTimer.isActive,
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

    final buttons = <_PlayerIconButton>[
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
        icon: AppIcons.timer,
        label: state.timer ? '睡眠定时器，已开启' : '睡眠定时器',
        selected: state.timer,
        onPressed: onOpenSleepTimer,
      ),
    ];
    final colors = context.echoColors;
    final quality = EchoGlass.qualityOf(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 296),
        child: quality != null && !MediaQuery.accessibleNavigationOf(context)
            ? LayoutBuilder(
                builder: (context, bounds) {
                  final slot = bounds.maxWidth / buttons.length;
                  Widget buildItemIcon(int index) {
                    final button = buttons[index];
                    final iconWidget = SizedBox(
                      width: slot,
                      height: 56,
                      child: Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: button.selected
                                ? EchoGlass.selectionFill(context)
                                : Colors.transparent,
                            boxShadow: button.selected
                                ? EchoGlass.selectionShadow(context)
                                : null,
                          ),
                          child: SizedBox.square(
                            dimension: 42,
                            child: EchoIcon(
                              button.icon,
                              size: button.iconSize,
                              color: button.selected
                                  ? colors.accent
                                  : colors.ink,
                            ),
                          ),
                        ),
                      ),
                    );
                    return index == 0
                        ? EchoGlassMotionSync(child: iconWidget)
                        : iconWidget;
                  }

                  // One stretching pill, independent full-height hit targets.
                  return GlassButtonGroup.icons(
                    useOwnLayer: true,
                    quality: quality,
                    settings: EchoGlass.material(
                      colors.surface,
                      blurBackdrop: false,
                      quality: quality,
                      visibility: EchoGlassOpacity.of(context),
                    ),
                    borderRadius: 28,
                    itemPadding: EdgeInsets.zero,
                    items: [
                      for (var i = 0; i < buttons.length; i++)
                        GlassButtonGroupItem(
                          label: buttons[i].label,
                          onTap: () {
                            EchoHaptics.play(context, buttons[i].haptic);
                            buttons[i].onPressed!();
                          },
                          icon: buildItemIcon(i),
                        ),
                    ],
                  );
                },
              )
            : EchoGlassSurface(
                color: colors.surface,
                radius: 28,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 4,
                    horizontal: 6,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: buttons,
                  ),
                ),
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
    this.floating = false,
    this.dimension = PlayerStage.actionSize,
    this.iconSize = 22,
    this.iconBuilder,
    this.haptic = EchoHaptic.control,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;
  final bool emphasized;
  final bool floating;
  final double dimension;
  final double iconSize;
  final Widget Function(Icon icon)? iconBuilder;
  final EchoHaptic haptic;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final enabled = onPressed != null;
    final foreground = !enabled
        ? colors.onDisabled
        : selected
        ? (icon == AppIcons.heart ? colors.error : colors.accent)
        : colors.ink;
    if (floating && EchoGlass.qualityOf(context) != null) {
      return EchoGlassOrb(
        label: label,
        icon: icon,
        iconSize: iconSize,
        size: dimension,
        foreground: foreground,
        emphasized: emphasized,
        selected: selected,
        onPressed: onPressed,
        haptic: haptic,
        iconBuilder: iconBuilder,
      );
    }
    final background = emphasized
        ? colors.raised
        : selected && icon != AppIcons.heart
        ? colors.ink.withValues(alpha: 0.09)
        : Colors.transparent;

    final glyph = EchoIcon(icon, size: iconSize, color: foreground);
    return EchoPressable(
      semanticLabel: label,
      selected: selected,
      onPressed: onPressed,
      enableHaptics: true,
      haptic: haptic,
      scaleOnPress: true,
      minimumSize: Size.square(dimension),
      borderRadius: context.echoRadii.pill,
      decoration: BoxDecoration(
        color: background,
        boxShadow: emphasized
            ? [
                BoxShadow(
                  color: colors.ink.withValues(alpha: .10),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: SizedBox.square(
        dimension: dimension,
        child: Center(child: iconBuilder?.call(glyph) ?? glyph),
      ),
    );
  }
}

class _FullPlayerDismissSurface extends StatefulWidget {
  const _FullPlayerDismissSurface({
    required this.route,
    required this.onDistanceChanged,
    required this.getDistance,
    required this.child,
  });

  final FullPlayerRoute route;
  final ValueChanged<double> onDistanceChanged;
  final ValueGetter<double> getDistance;
  final Widget child;

  @override
  State<_FullPlayerDismissSurface> createState() =>
      _FullPlayerDismissSurfaceState();
}

class _FullPlayerDismissSurfaceState extends State<_FullPlayerDismissSurface> {
  bool _ownsDrag = false;
  bool _notified = false;

  @override
  void dispose() {
    if (_ownsDrag) {
      _ownsDrag = false;
      final route = widget.route;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        route.endDrag(dismiss: false);
      });
    }
    super.dispose();
  }

  void _cancelDrag() {
    if (!_ownsDrag) return;
    _ownsDrag = false;
    widget.route.endDrag(dismiss: false);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: (_) {
        _ownsDrag = true;
        _notified = false;
        widget.onDistanceChanged(0);
      },
      onVerticalDragUpdate: (details) {
        if (!_ownsDrag) return;
        final height = MediaQuery.sizeOf(context).height;
        final next = (widget.getDistance() + details.delta.dy).clamp(
          0.0,
          height,
        );
        widget.onDistanceChanged(next);
        widget.route.updateDrag(next, height);
        if (!_notified && next >= PlayerMotion.detent) {
          EchoHaptics.play(context, EchoHaptic.detent);
          _notified = true;
        }
      },
      onVerticalDragCancel: _cancelDrag,
      onVerticalDragEnd: (details) {
        if (!_ownsDrag) return;
        _ownsDrag = false;
        final velocity = details.primaryVelocity ?? 0;
        final distance = widget.getDistance();
        final dismiss = PlayerMotion.acceptPull(distance, velocity);
        if (dismiss && !_notified) EchoHaptics.play(context, EchoHaptic.detent);
        widget.route.endDrag(dismiss: dismiss);
      },
      // After the recognizer wins, pointer cancellation also calls onEnd.
      // Cancel first so crossing the distance threshold cannot commit a pop.
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerCancel: (_) => _cancelDrag(),
        child: widget.child,
      ),
    );
  }
}
