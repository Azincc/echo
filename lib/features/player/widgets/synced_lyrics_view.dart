import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassQuality;
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/structured_lyrics.dart';
import '../../../providers/player_provider.dart';

/// A negative result represents the instrumental lead-in before the first
/// timed lyric. Preview and full view must agree even after a calibration.
int lyricIndexAt(
  StructuredLyrics lyrics,
  Duration position,
  int calibrationMs,
) {
  if (!lyrics.synced || lyrics.lines.isEmpty) return -1;
  final ms = position.inMilliseconds - lyrics.offsetMs - calibrationMs;
  var left = 0;
  var right = lyrics.lines.length;
  while (left < right) {
    final middle = (left + right) >> 1;
    if ((lyrics.lines[middle].startMs ?? 0) <= ms) {
      left = middle + 1;
    } else {
      right = middle;
    }
  }
  return left - 1;
}

class _LyricsRenderParts {
  const _LyricsRenderParts(this.primary, [this.secondary]);

  final String primary;
  final String? secondary;
}

class SyncedLyricsView extends ConsumerWidget {
  const SyncedLyricsView({
    super.key,
    required this.lyrics,
    this.calibrationMs = 0,
    this.activePrimaryColor,
    this.activeSecondaryColor,
    this.inactivePrimaryColor,
    this.inactiveSecondaryColor,
  });

  final StructuredLyrics lyrics;
  final int calibrationMs;
  final Color? activePrimaryColor;
  final Color? activeSecondaryColor;
  final Color? inactivePrimaryColor;
  final Color? inactiveSecondaryColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only changing lines invalidates the viewport and its cached rows.
    ref.watch(
      playerProvider.select(
        (state) => lyricIndexAt(lyrics, state.position, calibrationMs),
      ),
    );
    return SyncedLyricsSurface(
      lyrics: lyrics,
      calibrationMs: calibrationMs,
      position: ref.read(playerProvider).position,
      activePrimaryColor: activePrimaryColor,
      activeSecondaryColor: activeSecondaryColor,
      inactivePrimaryColor: inactivePrimaryColor,
      inactiveSecondaryColor: inactiveSecondaryColor,
      onSeek: (target) => ref.read(playerProvider.notifier).seek(target),
      onPlayLine: (target) async {
        final songId = ref.read(playerProvider).currentSong?.id;
        final player = ref.read(playerProvider.notifier);
        await player.seek(target);
        if (!context.mounted) return;
        final state = ref.read(playerProvider);
        if (state.currentSong?.id == songId && !state.isPlaying) {
          await player.play();
        }
      },
    );
  }
}

/// Provider-free lyric surface for deterministic position and motion tests.
@visibleForTesting
class SyncedLyricsSurface extends StatefulWidget {
  const SyncedLyricsSurface({
    super.key,
    required this.lyrics,
    this.calibrationMs = 0,
    required this.position,
    required this.onSeek,
    this.onPlayLine,
    this.activePrimaryColor,
    this.activeSecondaryColor,
    this.inactivePrimaryColor,
    this.inactiveSecondaryColor,
  });

  final StructuredLyrics lyrics;
  final int calibrationMs;
  final Duration position;
  final Future<void> Function(Duration target) onSeek;
  final Future<void> Function(Duration target)? onPlayLine;
  final Color? activePrimaryColor;
  final Color? activeSecondaryColor;
  final Color? inactivePrimaryColor;
  final Color? inactiveSecondaryColor;

  @override
  State<SyncedLyricsSurface> createState() => _SyncedLyricsSurfaceState();
}

class _SyncedLyricsSurfaceState extends State<SyncedLyricsSurface> {
  static final _depthFilter = ImageFilter.blur(sigmaX: .56, sigmaY: .56);
  static const _edgeFade = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Colors.transparent,
      Colors.white,
      Colors.white,
      Colors.transparent,
    ],
    stops: [0, 0.09, 0.91, 1],
  );
  static final RegExp _cjkRegExp = RegExp(r'[\u4e00-\u9fff]');
  static final RegExp _latinRegExp = RegExp(r'[A-Za-z]');
  static final RegExp _enZhBoundary = RegExp(
    r'^(.*?[A-Za-z0-9][^\u4e00-\u9fff]*?)\s+([\u4e00-\u9fff].*)$',
  );
  static final RegExp _zhEnBoundary = RegExp(
    r'^([\u4e00-\u9fff].*?)\s+([A-Za-z].*)$',
  );
  static final RegExp _visibleLyricsCharacter = RegExp(
    r'[^\s\u0000-\u001F\u007F-\u009F\u00AD\u034F\u061C\u180E'
    r'\u200B-\u200F\u2028-\u202F\u2060-\u206F\uFE00-\uFE0F\uFEFF]',
    unicode: true,
  );

  final ItemScrollController _itemScrollController = ItemScrollController();
  final ItemPositionsListener _itemPositionsListener =
      ItemPositionsListener.create();
  int _currentIndex = -1;
  bool _hasInitialAutoPositioned = false;
  bool _isUserScrolling = false;
  Timer? _userScrollTimer;

  @override
  void didUpdateWidget(covariant SyncedLyricsSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lyrics != widget.lyrics) {
      _currentIndex = -1;
      _hasInitialAutoPositioned = false;
      _isUserScrolling = false;
      _userScrollTimer?.cancel();
    }
  }

  @override
  void dispose() {
    _userScrollTimer?.cancel();
    super.dispose();
  }

  double _alignmentForIndex(int index) {
    if (index < 0 || index >= widget.lyrics.lines.length) return 0.47;
    final parts = _splitBilingualLine(widget.lyrics.lines[index].value);
    return parts.secondary?.isNotEmpty == true ? 0.44 : 0.47;
  }

  void _scrollToLine(int index, {bool animated = true}) {
    if (_isUserScrolling || !widget.lyrics.synced) return;
    if (index < 0 || index >= widget.lyrics.lines.length) return;

    final reduceMotion = context.echoReduceMotion;
    try {
      if (animated && !reduceMotion) {
        _itemScrollController.scrollTo(
          index: index,
          duration: context.echoMotion.resolve(
            context,
            context.echoMotion.state,
          ),
          curve: context.echoMotion.easeOut,
          alignment: _alignmentForIndex(index),
        );
      } else {
        _itemScrollController.jumpTo(
          index: index,
          alignment: _alignmentForIndex(index),
        );
      }
    } catch (_) {
      // The list may be between attachment frames while lyrics are replaced.
    }
  }

  int get _offsetMs => widget.lyrics.offsetMs + widget.calibrationMs;

  _LyricsRenderParts _splitBilingualLine(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return const _LyricsRenderParts('');
    if (!_cjkRegExp.hasMatch(text) || !_latinRegExp.hasMatch(text)) {
      return _LyricsRenderParts(text);
    }

    final enZh = _enZhBoundary.firstMatch(text);
    if (enZh != null) {
      final first = enZh.group(1)?.trim() ?? '';
      final second = enZh.group(2)?.trim() ?? '';
      if (first.isNotEmpty && second.isNotEmpty) {
        return _LyricsRenderParts(first, second);
      }
    }

    final zhEn = _zhEnBoundary.firstMatch(text);
    if (zhEn != null) {
      final first = zhEn.group(1)?.trim() ?? '';
      final second = zhEn.group(2)?.trim() ?? '';
      if (first.isNotEmpty && second.isNotEmpty) {
        return _LyricsRenderParts(first, second);
      }
    }
    return _LyricsRenderParts(text);
  }

  bool _hasVisibleLyricsCharacters(String value) {
    return _visibleLyricsCharacter.hasMatch(value);
  }

  bool _handleScroll(ScrollNotification notification) {
    if (!widget.lyrics.synced || notification.depth != 0) return false;
    final userInput =
        (notification is ScrollStartNotification &&
            notification.dragDetails != null) ||
        (notification is UserScrollNotification &&
            notification.direction != ScrollDirection.idle);
    if (userInput) {
      _userScrollTimer?.cancel();
      if (!_isUserScrolling) setState(() => _isUserScrolling = true);
    } else if (notification is ScrollEndNotification && _isUserScrolling) {
      _userScrollTimer?.cancel();
      _userScrollTimer = Timer(const Duration(seconds: 5), _resumeFollow);
    }
    return false;
  }

  void _resumeFollow([int? index]) {
    _userScrollTimer?.cancel();
    if (_isUserScrolling) setState(() => _isUserScrolling = false);
    _scrollToLine(index ?? _currentIndex);
  }

  Duration _seekTarget(int startMs) =>
      Duration(milliseconds: (startMs + _offsetMs).clamp(0, 1 << 53).toInt());

  void _seekLine(int index, Duration target, {bool play = false}) {
    EchoHaptics.play(context, EchoHaptic.selection);
    if (_isUserScrolling) _resumeFollow(index);
    final action = play ? widget.onPlayLine ?? widget.onSeek : widget.onSeek;
    unawaited(action(target));
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lyrics.lines;
    if (lines.isEmpty) return const SizedBox.shrink();
    final quality = EchoGlass.qualityOf(context);
    final blur =
        quality == GlassQuality.standard || quality == GlassQuality.premium;

    final newIndex = lyricIndexAt(
      widget.lyrics,
      widget.position,
      widget.calibrationMs,
    );
    final initialIndex = newIndex.clamp(0, lines.length - 1).toInt();

    if (newIndex != _currentIndex) {
      final shouldAnimate = _hasInitialAutoPositioned;
      _currentIndex = newIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToLine(newIndex, animated: shouldAnimate);
        _hasInitialAutoPositioned = true;
      });
    }

    // Move only the fade while browsing. Resizing the list during a drag
    // would change the line at the centre marker and its seek target.
    final toolbarInset = _isUserScrolling
        ? context.echoInteraction.buttonHeight + context.echoSpacing.xs * 2
        : 0.0;
    return Semantics(
      container: true,
      label: widget.lyrics.synced ? '同步歌词' : '歌词',
      child: Stack(
        fit: StackFit.expand,
        children: [
          ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => _edgeFade.createShader(
              Rect.fromLTRB(
                bounds.left,
                bounds.top,
                bounds.right,
                bounds.bottom - toolbarInset.clamp(0.0, bounds.height * .36),
              ),
            ),
            child: NotificationListener<ScrollNotification>(
              onNotification: _handleScroll,
              child: ScrollablePositionedList.builder(
                itemScrollController: _itemScrollController,
                itemPositionsListener: _itemPositionsListener,
                initialScrollIndex: initialIndex,
                initialAlignment: _alignmentForIndex(initialIndex),
                padding: EdgeInsets.symmetric(
                  vertical: context.echoSpacing.xxl * 2,
                  horizontal: context.echoSpacing.md,
                ),
                itemCount: lines.length,
                itemBuilder: (context, index) =>
                    _buildLine(context, index, blur),
              ),
            ),
          ),
          if (_isUserScrolling) ...[
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: IgnorePointer(
                child: Container(
                  width: context.echoSpacing.sm,
                  height: 1,
                  color: context.echoColors.muted,
                ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.bottomEnd,
              child: Padding(
                padding: EdgeInsets.all(context.echoSpacing.xs),
                child: _buildBrowseActions(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLine(BuildContext context, int index, bool blur) {
    final colors = context.echoColors;
    final activePrimaryColor = widget.activePrimaryColor ?? colors.accent;
    final activeSecondaryColor =
        widget.activeSecondaryColor ?? activePrimaryColor;
    final inactivePrimaryColor = widget.inactivePrimaryColor ?? colors.muted;
    final inactiveSecondaryColor =
        widget.inactiveSecondaryColor ?? colors.muted;
    final stateDuration = context.echoMotion.resolve(
      context,
      context.echoMotion.state,
    );
    final line = widget.lyrics.lines[index];
    final isCurrent = widget.lyrics.synced && index == _currentIndex;
    final parts = _splitBilingualLine(line.value);
    final secondary = parts.secondary;
    final hasVisibleLyrics = _hasVisibleLyricsCharacters(line.value);
    final canSeek = widget.lyrics.synced && line.startMs != null;
    final target = _seekTarget(line.startMs ?? 0);
    final timeLabel = _formatDuration(target);
    final semanticLabel = <String>[
      if (isCurrent && hasVisibleLyrics) '当前歌词',
      if (_hasVisibleLyricsCharacters(parts.primary)) parts.primary,
      if (secondary != null && _hasVisibleLyricsCharacters(secondary))
        secondary,
      if (canSeek) '跳转到 $timeLabel',
    ].join('，');
    final gap = (index - _currentIndex).abs();
    final depth =
        !widget.lyrics.synced ||
            _currentIndex < 0 ||
            _isUserScrolling ||
            context.echoReduceMotion ||
            MediaQuery.highContrastOf(context)
        ? 0.0
        : (gap / 3).clamp(0.0, 1.0);
    // The text already animates its color. Fold the fade into it rather than
    // compositing an additional fractional-opacity layer for each row.
    Color attenuate(Color color) =>
        color.withValues(alpha: color.a * (1 - depth * .30));
    // Keep the adjacent pair readable. Only the next two rows on either side
    // need a filter; the rest of the list and its cache use opacity alone.
    final soften =
        blur && depth > 0 && gap >= 2 && gap <= 3 && hasVisibleLyrics;
    final content = _SyncedLyricLineContent(
      key: ValueKey<String>('lyrics-line-$index'),
      index: index,
      primary: parts.primary,
      secondary: secondary,
      isCurrent: isCurrent,
      showIndicator: isCurrent && hasVisibleLyrics,
      duration: _isUserScrolling ? Duration.zero : stateDuration,
      activePrimaryColor: activePrimaryColor,
      activeSecondaryColor: activeSecondaryColor,
      inactivePrimaryColor: attenuate(inactivePrimaryColor),
      inactiveSecondaryColor: attenuate(inactiveSecondaryColor),
    );
    final lineContent = soften
        ? ImageFiltered(imageFilter: _depthFilter, child: content)
        : content;

    if (!canSeek) {
      return Semantics(
        container: true,
        selected: isCurrent,
        label: semanticLabel,
        child: ExcludeSemantics(child: lineContent),
      );
    }
    return EchoPressable(
      semanticLabel: semanticLabel,
      selected: isCurrent,
      onPressed: () => _seekLine(index, target),
      minimumSize: Size(
        double.infinity,
        context.echoInteraction.minimumTouchTarget,
      ),
      child: lineContent,
    );
  }

  Widget _buildBrowseActions() {
    return ValueListenableBuilder<Iterable<ItemPosition>>(
      valueListenable: _itemPositionsListener.itemPositions,
      builder: (context, positions, _) {
        int? index;
        for (final item in positions) {
          if (item.itemLeadingEdge <= 0.5 &&
              item.itemTrailingEdge > 0.5 &&
              item.index < widget.lyrics.lines.length) {
            index = item.index;
            break;
          }
        }
        final selectedIndex = index;
        final start = selectedIndex == null
            ? null
            : widget.lyrics.lines[selectedIndex].startMs;
        final target = start == null ? null : _seekTarget(start);
        return EchoGlassSurface(
          color: context.echoColors.surface,
          radius: 24,
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: context.echoSpacing.xxs,
            runSpacing: context.echoSpacing.xxs,
            children: [
              if (target != null && selectedIndex != null)
                EchoButton.ghost(
                  pill: true,
                  label: _formatDuration(target),
                  leadingIcon: AppIcons.play,
                  semanticLabel: '播放此行 ${_formatDuration(target)}',
                  onPressed: () => _seekLine(selectedIndex, target, play: true),
                ),
              EchoButton.ghost(
                pill: true,
                label: '回到当前行',
                onPressed: _resumeFollow,
              ),
            ],
          ),
        );
      },
    );
  }

  static String _formatDuration(Duration duration) {
    final safe = duration.isNegative ? Duration.zero : duration;
    final minutes = safe.inMinutes;
    final seconds = safe.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

class _SyncedLyricLineContent extends StatelessWidget {
  const _SyncedLyricLineContent({
    super.key,
    required this.index,
    required this.primary,
    required this.secondary,
    required this.isCurrent,
    required this.showIndicator,
    required this.duration,
    required this.activePrimaryColor,
    required this.activeSecondaryColor,
    required this.inactivePrimaryColor,
    required this.inactiveSecondaryColor,
  });

  final int index;
  final String primary;
  final String? secondary;
  final bool isCurrent;
  final bool showIndicator;
  final Duration duration;
  final Color activePrimaryColor;
  final Color activeSecondaryColor;
  final Color inactivePrimaryColor;
  final Color inactiveSecondaryColor;

  @override
  Widget build(BuildContext context) {
    final typography = context.echoTypography;
    final base = DefaultTextStyle.of(context).style;
    final primaryStyle = base
        .merge(typography.headline)
        .copyWith(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          height: 1.20,
          color: isCurrent ? activePrimaryColor : inactivePrimaryColor,
        );
    final secondaryStyle = base
        .merge(typography.body)
        .copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          height: 1.35,
          color: isCurrent ? activeSecondaryColor : inactiveSecondaryColor,
        );

    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: context.echoInteraction.minimumTouchTarget,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: context.echoSpacing.sm),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: ExcludeSemantics(
                child: SizedBox(
                  width: 3,
                  height: 28,
                  child: AnimatedOpacity(
                    key: ValueKey<String>('lyrics-line-marker-$index'),
                    duration: duration,
                    curve: context.echoMotion.easeOut,
                    opacity: showIndicator ? 1 : 0,
                    child: AnimatedScale(
                      duration: duration,
                      curve: context.echoMotion.easeOut,
                      scale: showIndicator ? 1 : 0.72,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: activePrimaryColor,
                          borderRadius: context.echoRadii.pill,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: context.echoSpacing.sm),
            Expanded(
              child: AnimatedScale(
                duration: duration,
                curve: context.echoMotion.easeOut,
                scale: isCurrent ? 1 : 0.90,
                alignment: AlignmentDirectional.centerStart.resolve(
                  Directionality.of(context),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    AnimatedDefaultTextStyle(
                      key: ValueKey<String>('lyrics-primary-style-$index'),
                      duration: duration,
                      curve: context.echoMotion.easeOut,
                      style: primaryStyle,
                      child: Text(
                        primary,
                        key: ValueKey<String>('lyrics-primary-$index'),
                        textAlign: TextAlign.start,
                      ),
                    ),
                    if (secondary?.isNotEmpty == true) ...<Widget>[
                      SizedBox(height: context.echoSpacing.xxs),
                      AnimatedDefaultTextStyle(
                        key: ValueKey<String>('lyrics-secondary-style-$index'),
                        duration: duration,
                        curve: context.echoMotion.easeOut,
                        style: secondaryStyle,
                        child: Text(
                          secondary!,
                          key: ValueKey<String>('lyrics-secondary-$index'),
                          textAlign: TextAlign.start,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
