import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../providers/palette_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/echo_listening_canvas.dart';
import '../pages/full_player_page.dart';
import 'play_queue_sheet.dart';
import 'player_cover_art.dart';
import 'player_expansion.dart';
import 'player_hero_helpers.dart';
import 'player_motion.dart';
import 'player_stage.dart';
import 'player_palette_transition.dart';
import 'song_options_sheet.dart';

/// Stable bridge between the application shell and the immersive player.
class MiniPlayer extends ConsumerStatefulWidget {
  const MiniPlayer({super.key});

  static const double height = 72;

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  final _activeRoute = ValueNotifier<FullPlayerRoute?>(null);

  // A committed pull moves the live controls from the portal to the route.
  // Never reuse a departing route's key for a subsequent gesture.
  GlobalKey _panelKey = GlobalKey();

  @override
  void dispose() {
    _activeRoute.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(
      playerProvider.select(
        (state) => (
          currentSong: state.currentSong,
          artwork: state.currentSong?.artworkReference,
          queue: state.queue,
          currentIndex: state.currentIndex,
          isPlaying: state.isPlaying,
          pendingPlayIntent: state.pendingPlayIntent,
          shuffleEnabled: state.shuffleEnabled,
          order: state.order,
          isPreviewSession: state.isPreviewSession,
        ),
      ),
    );
    final playerState = PlayerState(
      currentSong: snapshot.currentSong,
      queue: snapshot.queue,
      currentIndex: snapshot.currentIndex,
      isPlaying: snapshot.isPlaying,
      pendingPlayIntent: snapshot.pendingPlayIntent,
      shuffleEnabled: snapshot.shuffleEnabled,
      order: snapshot.order,
      isPreviewSession: snapshot.isPreviewSession,
    );
    final visuals = ref.watch(
      themedPlayerVisualsProvider(Theme.of(context).brightness),
    );
    final currentSong = playerState.currentSong;
    if (currentSong == null) return const SizedBox.shrink();

    if (EchoGlass.qualityOf(context) != null) {
      EchoListeningCanvas.prepare(ref, playerCoverHeroTag, snapshot.artwork);
    }
    // The route only changes visibility. Keep the original dock controls
    // and artwork out of the first and last animation frames' build work.
    return ValueListenableBuilder<FullPlayerRoute?>(
      valueListenable: _activeRoute,
      builder: (_, route, child) => IgnorePointer(
        ignoring: route != null,
        child: Opacity(opacity: route == null ? 1 : 0, child: child),
      ),
      child: MiniPlayerView(
        playerState: playerState,
        mediaVisuals: visuals,
        onOpenPlayer: () => _openFullPlayer(0),
        onExpand: _openFullPlayer,
        onTogglePlayPause: () =>
            ref.read(playerProvider.notifier).togglePlayPause(),
        onPrevious: () => ref.read(playerProvider.notifier).previous(),
        onNext: () => ref.read(playerProvider.notifier).next(),
        previewBuilder: () {
          Widget Function(Rect origin, double progress)? builder;
          return (origin, progress) =>
              (builder ??= FullPlayerPage.previewBuilder(
                panelKey: _panelKey,
                song: currentSong,
                visuals: visuals,
                playing: playerState.isPlaying,
              ))(origin, progress);
        }(),
        onOpenActions: () => _showPlayerActions(
          context: context,
          ref: ref,
          playerState: playerState,
          song: currentSong,
        ),
      ),
    );
  }

  void _openFullPlayer(double progress) {
    if (_activeRoute.value != null) return;
    final nav = Navigator.of(context);
    Rect? measure() {
      if (!mounted) return null;
      final box = context.findRenderObject();
      final overlay = nav.overlay?.context.findRenderObject();
      if (box is! RenderBox ||
          !box.attached ||
          !box.hasSize ||
          overlay == null ||
          !overlay.attached) {
        return null;
      }
      return MatrixUtils.transformRect(
        box.getTransformTo(overlay),
        Offset.zero & box.size,
      );
    }

    final route = FullPlayerRoute(
      duration: context.echoMotion.resolve(context, context.echoMotion.scene),
      initialExpansion: progress,
      panelKey: progress > 0 ? _panelKey : null,
      measureOrigin: measure,
      depth: PlayerDepthScope.of(context),
    );
    void restoreMini() {
      if (!mounted || !identical(_activeRoute.value, route)) return;
      if (route.panelKey != null) setState(() => _panelKey = GlobalKey());
      _activeRoute.value = null;
    }

    _activeRoute.value = route;
    unawaited(nav.push(route));
    route.animation?.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) restoreMini();
    });
    // Also restore after removeRoute, which skips the reverse animation.
    route.completed.whenComplete(restoreMini);
  }

  static Future<void> _showPlayerActions({
    required BuildContext context,
    required WidgetRef ref,
    required PlayerState playerState,
    required Song song,
  }) async {
    void closeThen(
      BuildContext sheetContext,
      FutureOr<void> Function() action,
    ) {
      if (ModalRoute.isCurrentOf(sheetContext) != true) return;
      Navigator.of(sheetContext).pop();
      Future<void>.microtask(() async {
        if (!context.mounted) return;
        await action();
      });
    }

    await showEchoBottomSheet<void>(
      context: context,
      diagnosticName: 'mini_player_actions',
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '播放操作',
        subtitle: <String>[
          song.title,
          if (song.artist?.trim().isNotEmpty == true) song.artist!.trim(),
        ].join(' · '),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.55,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                EchoActionRow(
                  icon: AppIcons.previous,
                  title: '上一首',
                  onPressed: playerState.hasPrevious
                      ? () => closeThen(
                          sheetContext,
                          () => ref.read(playerProvider.notifier).previous(),
                        )
                      : null,
                ),
                EchoActionRow(
                  icon: AppIcons.next,
                  title: '下一首',
                  onPressed: playerState.hasNext
                      ? () => closeThen(
                          sheetContext,
                          () => ref.read(playerProvider.notifier).next(),
                        )
                      : null,
                ),
                EchoActionRow(
                  icon: AppIcons.queue,
                  title: '查看播放队列',
                  onPressed: () => openAfterEchoSheet(
                    sheetContext,
                    context,
                    () => showPlayQueueSheet(context: context),
                  ),
                ),
                EchoActionRow(
                  icon: AppIcons.more,
                  title: '曲目操作',
                  onPressed: () => openAfterEchoSheet(
                    sheetContext,
                    context,
                    () => showSongOptionsSheet(context: context, song: song),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pure player surface kept public so gesture, semantics and large-text
/// behaviour can be tested without constructing the audio engine.
@visibleForTesting
class MiniPlayerView extends StatefulWidget {
  const MiniPlayerView({
    super.key,
    required this.playerState,
    required this.onOpenPlayer,
    required this.onTogglePlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onOpenActions,
    this.onExpand,
    this.mediaVisuals,
    this.albumColor,
    this.previewBuilder,
  });

  final PlayerState playerState;
  final EchoMediaVisuals? mediaVisuals;

  /// Compatibility seed for provider-free tests and older call sites.
  final Color? albumColor;
  final VoidCallback onOpenPlayer;
  final ValueChanged<double>? onExpand;
  final Future<void> Function() onTogglePlayPause;
  final Future<void> Function() onPrevious;
  final Future<void> Function() onNext;
  final VoidCallback onOpenActions;
  final Widget Function(Rect origin, double progress)? previewBuilder;

  @override
  State<MiniPlayerView> createState() => _MiniPlayerViewState();
}

class _MiniPlayerViewState extends State<MiniPlayerView>
    with SingleTickerProviderStateMixin {
  late final _swipe = AnimationController.unbounded(vsync: this);
  double _swipeViewportWidth = 0;
  bool _swiping = false;
  int? _pendingDirection;
  Timer? _confirmationGuard;
  bool get _awaitingSongConfirmation => _pendingDirection != null;

  PlayerState get _playerState => widget.playerState;

  @override
  void didUpdateWidget(covariant MiniPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playerState.currentSong?.id != _playerState.currentSong?.id ||
        oldWidget.playerState.currentIndex != _playerState.currentIndex) {
      _confirmationGuard?.cancel();
      final pending = _pendingDirection;
      final continuing =
          pending != null &&
          PlayerMotion.neighbor(oldWidget.playerState, pending)?.id ==
              _playerState.currentSong?.id;
      _pendingDirection = null;
      _swiping = false;
      if (continuing) {
        // Rebase the moving strip on the new centre. The audio command and
        // the visual settle run concurrently, even for a fast local skip.
        _swipe.value += pending * _swipeViewportWidth;
        _settleSwipe(0);
      } else {
        _swipe.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _confirmationGuard?.cancel();
    _swipe.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    EchoHaptics.play(context, EchoHaptic.control);
    unawaited(widget.onTogglePlayPause());
  }

  void _handleSwipeDragStart(DragStartDetails details) {
    if (_awaitingSongConfirmation) return;
    _swiping = true;
    _swipe.stop();
  }

  void _handleSwipeDragUpdate(DragUpdateDetails details) {
    if (!_swiping) return;
    _swipe.value = (_swipe.value + (details.primaryDelta ?? 0)).clamp(
      -_swipeViewportWidth,
      _swipeViewportWidth,
    );
  }

  void _handleSwipeDragEnd(DragEndDetails details) {
    if (!_swiping) return;
    _swiping = false;
    final direction = PlayerMotion.skipDirection(
      _swipe.value,
      details.primaryVelocity ?? 0,
      _swipeViewportWidth,
    );
    if (direction > 0 && _playerState.hasNext ||
        direction < 0 && _playerState.hasPrevious) {
      unawaited(_switchTrack(next: direction > 0));
    } else {
      _settleSwipe(0);
    }
  }

  void _handleSwipeDragCancel() {
    if (!_swiping) return;
    _swiping = false;
    _settleSwipe(0);
  }

  void _settleSwipe(double target) {
    final motion = context.echoMotion;
    _swipe.animateTo(
      target,
      duration: motion.resolve(context, motion.feedback),
      curve: motion.easeOut,
    );
  }

  Future<void> _switchTrack({required bool next}) async {
    if (_awaitingSongConfirmation) return;
    EchoHaptics.play(context, EchoHaptic.detent);
    final direction = next ? 1 : -1;
    final target = PlayerMotion.neighbor(_playerState, direction);
    setState(() => _pendingDirection = direction);
    _settleSwipe(target == null ? 0 : -direction * _swipeViewportWidth);
    try {
      await (next ? widget.onNext() : widget.onPrevious());
    } catch (_) {
      if (!mounted || _pendingDirection != direction) return;
      setState(() => _pendingDirection = null);
      _settleSwipe(0);
      return;
    }
    // Some transports complete before their state notification. Keep the
    // preview locked through the settle, but recover if no change arrives.
    if (!mounted || _pendingDirection != direction) return;
    void unlock() {
      if (!mounted || _pendingDirection != direction) return;
      setState(() => _pendingDirection = null);
      _settleSwipe(0);
    }

    if (_playerState.queue.length <= 1) {
      unlock();
    } else {
      _confirmationGuard = Timer(context.echoMotion.scene, unlock);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentSong = _playerState.currentSong;
    if (currentSong == null) return const SizedBox.shrink();

    final song = currentSong;
    final previousSong = PlayerMotion.neighbor(_playerState, -1);
    final nextSong = PlayerMotion.neighbor(_playerState, 1);
    final visuals =
        widget.mediaVisuals ??
        EchoMediaVisuals.fallback(
          brightness: Theme.of(context).brightness,
          seed: widget.albumColor ?? EchoColors.contentTintFallback,
        );

    return PlayerPaletteTransition(
      visuals: visuals,
      role: EchoMediaSurfaceRole.mini,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final slim = bounds.maxHeight <= 60;
          final condensed = slim && bounds.maxWidth < 274;
          final onCover = slim && bounds.maxWidth < 223;
          final playback = EchoIconButton(
            embedded: true,
            icon: _playerState.pauseControlVisible
                ? AppIcons.pause
                : AppIcons.play,
            label: _playerState.pauseControlVisible ? '暂停' : '播放',
            iconBuilder: EchoAnimatedIconSwitcher.playback,
            foregroundColor: onCover ? Colors.white : context.echoColors.ink,
            backgroundColor: onCover
                ? Colors.transparent
                : context.echoColors.ink.withValues(alpha: .09),
            onPressed: _togglePlayPause,
          );
          final radius = slim
              ? BorderRadius.circular(30)
              : context.echoRadii.surface;
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final showSubtitle = textScale <= (slim ? 1.18 : 1.4);
          final semanticState =
              _awaitingSongConfirmation ||
                  _playerState.pendingPlayIntent == true
              ? '正在切换曲目'
              : _playerState.isPlaying
              ? '正在播放'
              : '已暂停';
          final semanticSubtitle = song.artist?.trim().isNotEmpty == true
              ? '，${song.artist!.trim()}'
              : '';

          final surface = Semantics(
            container: true,
            explicitChildNodes: true,
            label: '迷你播放器，${song.title}$semanticSubtitle',
            value: semanticState,
            onTap: _awaitingSongConfirmation ? null : widget.onOpenPlayer,
            onLongPress: condensed ? widget.onOpenActions : null,
            customSemanticsActions: _awaitingSongConfirmation
                ? const <CustomSemanticsAction, VoidCallback>{}
                : <CustomSemanticsAction, VoidCallback>{
                    const CustomSemanticsAction(label: '上一首'): () {
                      if (_playerState.hasPrevious) {
                        unawaited(_switchTrack(next: false));
                      }
                    },
                    const CustomSemanticsAction(label: '下一首'): () {
                      if (_playerState.hasNext) {
                        unawaited(_switchTrack(next: true));
                      }
                    },
                  },
            child: PlayerExpansion(
              song: song,
              playing: _playerState.pauseControlVisible,
              visuals: visuals,
              enabled: !_awaitingSongConfirmation,
              previewBuilder: widget.previewBuilder,
              onOpen: widget.onExpand ?? (_) => widget.onOpenPlayer(),
              child: SizedBox(
                key: const Key('mini-player-surface'),
                height: slim ? 60 : MiniPlayer.height,
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: Hero(
                        tag: playerBackgroundHeroTag,
                        createRectTween: playerBackgroundRectTween,
                        transitionOnUserGestures: true,
                        flightShuttleBuilder:
                            playerBackgroundFlightShuttleBuilder,
                        child: EchoPlayerBackdrop(
                          visuals: visuals,
                          mode: EchoPlayerBackdropMode.mini,
                          artwork: song.artworkReference,
                        ),
                      ),
                    ),
                    ClipPath.shape(
                      shape: RoundedRectangleBorder(borderRadius: radius),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: GestureDetector(
                              key: const Key('mini-player-track'),
                              behavior: HitTestBehavior.opaque,
                              onTap: _awaitingSongConfirmation
                                  ? null
                                  : widget.onOpenPlayer,
                              onLongPress: condensed
                                  ? widget.onOpenActions
                                  : null,
                              onHorizontalDragStart: _handleSwipeDragStart,
                              onHorizontalDragUpdate: _handleSwipeDragUpdate,
                              onHorizontalDragEnd: _handleSwipeDragEnd,
                              onHorizontalDragCancel: _handleSwipeDragCancel,
                              child: Listener(
                                onPointerCancel: (_) =>
                                    _handleSwipeDragCancel(),
                                child: Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                    slim ? 9 : context.echoSpacing.sm,
                                    slim ? 4 : context.echoSpacing.xs,
                                    0,
                                    slim ? 4 : context.echoSpacing.xs,
                                  ),
                                  child: ClipRect(
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        final width = constraints.maxWidth;
                                        _swipeViewportWidth = width;
                                        return OverflowBox(
                                          alignment: Alignment.centerLeft,
                                          minWidth: width * 3,
                                          maxWidth: width * 3,
                                          child: AnimatedBuilder(
                                            animation: _swipe,
                                            builder: (context, child) =>
                                                Transform.translate(
                                                  offset: Offset(
                                                    _swipe.value *
                                                            (previousSong ==
                                                                        null &&
                                                                    nextSong ==
                                                                        null
                                                                ? .2
                                                                : 1) -
                                                        width,
                                                    0,
                                                  ),
                                                  child: child,
                                                ),
                                            child: Row(
                                              children: <Widget>[
                                                SizedBox(
                                                  width: width,
                                                  child: previousSong == null
                                                      ? const SizedBox.shrink()
                                                      : _MiniPlayerTrack(
                                                          slim: slim,
                                                          song: previousSong,
                                                          useHero: false,
                                                          showSubtitle:
                                                              showSubtitle,
                                                        ),
                                                ),
                                                SizedBox(
                                                  width: width,
                                                  child: _MiniPlayerTrack(
                                                    slim: slim,
                                                    song: song,
                                                    useHero:
                                                        !_awaitingSongConfirmation,
                                                    showSubtitle: showSubtitle,
                                                  ),
                                                ),
                                                SizedBox(
                                                  width: width,
                                                  child: nextSong == null
                                                      ? const SizedBox.shrink()
                                                      : _MiniPlayerTrack(
                                                          slim: slim,
                                                          song: nextSong,
                                                          useHero: false,
                                                          showSubtitle:
                                                              showSubtitle,
                                                        ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (!onCover) playback,
                          if (!condensed) ...[
                            SizedBox(
                              width: PlayerStage.miniActionGap(
                                context,
                                bounds.maxWidth,
                              ),
                            ),
                            EchoIconButton(
                              icon: AppIcons.more,
                              label: '更多播放操作',
                              embedded: true,
                              foregroundColor: context.echoColors.ink,
                              onPressed: widget.onOpenActions,
                            ),
                          ],
                          SizedBox(width: slim ? 6 : context.echoSpacing.xs),
                        ],
                      ),
                    ),
                    if (onCover)
                      PositionedDirectional(
                        start: 6,
                        top: 6,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0x82000000),
                              ),
                              child: SizedBox.square(dimension: 42),
                            ),
                            playback,
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
          return surface;
        },
      ),
    );
  }
}

class _MiniPlayerTrack extends StatelessWidget {
  const _MiniPlayerTrack({
    required this.slim,
    required this.song,
    required this.useHero,
    required this.showSubtitle,
  });

  final Song song;
  final bool useHero;
  final bool showSubtitle;
  final bool slim;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        PlayerCoverArt(song: song, size: slim ? 42 : 48, useHero: useHero),
        SizedBox(width: slim ? 8 : context.echoSpacing.sm),
        Expanded(
          child: PlayerIdentity(
            song: song,
            useHero: useHero,
            showSubtitle: showSubtitle,
          ),
        ),
      ],
    );
  }
}
