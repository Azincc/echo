import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import 'player_cover_art.dart';
import 'player_hero_helpers.dart';
import 'player_title.dart';

/// The pull overlay and the pushed route use the same slots at the same
/// coordinates. Only the card changes bounds. Nothing below it is relaid out.
class PlayerStage extends StatelessWidget {
  const PlayerStage({
    super.key,
    required this.song,
    required this.visuals,
    required this.playing,
    required this.progress,
    required this.origin,
    this.preview = false,
    this.settled = true,
    this.holdHeader = false,
    this.header,
    this.actions,
    this.controls,
    this.artwork,
    this.lyricHint,
    this.direction = 1,
  });

  final Song song;
  final EchoMediaVisuals visuals;
  final bool playing;
  final double progress;
  final Rect? origin;
  final bool preview;
  final bool settled;
  final bool holdHeader;
  final Widget? header;
  final Widget? actions;
  final Widget Function(bool compact, double visibleHeight)? controls;
  final Widget Function(double size, double expansion, double? radius)? artwork;
  final Widget? lyricHint;
  final int direction;

  static const double _headerHeight = 56;
  static const double utilityHeight = 56;
  static const double actionSize = 48;
  // Four utility buttons and their two 6 dp insets in a folded dock.
  static const double _minimumPanelWidth = 4 * actionSize + 12;
  // Match the dock at both ends of the pull. Leave a little more space for
  // the title when both buttons are visible on a narrow player.
  static double miniActionGap(BuildContext context, double width) =>
      width < 320 ? 2 : context.echoSpacing.xxs;
  static const double progressHeight = 80;
  static double transportHeight(bool compact) => compact ? 64 : 76;
  static double controlGap(bool compact) => compact ? 4 : 12;
  static double controlHeight(bool compact) =>
      progressHeight +
      controlGap(compact) * 2 +
      transportHeight(compact) +
      utilityHeight;

  static Widget _buildForegroundTransition(
    BuildContext context,
    double progress,
    Widget panel,
  ) {
    final opacity = const Interval(
      .08,
      .96,
      curve: Curves.easeOut,
    ).transform(progress);
    const key = ValueKey('full_player_foreground_transition');
    final content = RepaintBoundary(child: panel);
    if (EchoGlass.isPremium(context)) {
      return EchoGlassOpacity(key: key, opacity: opacity, child: content);
    }
    return FadeTransition(
      key: key,
      opacity: AlwaysStoppedAnimation(opacity),
      child: content,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    final safe = MediaQuery.paddingOf(context);
    final screen = MediaQuery.sizeOf(context);
    final home =
        origin ??
        Rect.fromLTWH(
          12,
          screen.height - safe.bottom - 72,
          screen.width - 24,
          60,
        );
    final card = Rect.lerp(home, Offset.zero & screen, t)!;
    final slim = home.height <= 60.5;
    final miniInset = slim ? 9.0 : context.echoSpacing.sm;
    final thumb = slim ? 42.0 : 48.0;
    final condensed = slim && home.width < 274;
    final onCover = slim && home.width < 223;
    final travel = math.max(0.0, card.height - home.height);
    final lift = Curves.easeInOut.transform(
      ((travel - 34) / 88).clamp(0.0, 1.0),
    );
    final fade = 1 - (travel / 68).clamp(0.0, 1.0);
    final chrome = const Interval(
      .35,
      .95,
      curve: Curves.easeInOut,
    ).transform(t);
    final edge = 30 * (1 - Curves.easeIn.transform(t));
    final stage = t == 1;
    final available = Size(
      screen.width - safe.horizontal,
      screen.height - safe.vertical,
    );
    final wide =
        available.width > 440 && available.width > available.height ||
        available.width >= context.echoBreakpoints.expanded;
    final compact = available.height < 640;
    final pad = available.width < 360 ? 18.0 : 24.0;
    final left = math.max(
      pad + safe.left,
      (screen.width - (wide ? 1160 : 484)) / 2,
    );
    final right = math.max(
      pad + safe.right,
      (screen.width - (wide ? 1160 : 484)) / 2,
    );
    final width = screen.width - left - right;
    final top = safe.top + _headerHeight;
    final bottom = safe.bottom + (compact ? 8 : 16);
    final scale = MediaQuery.textScalerOf(context);
    final labelHeight = math.max(
      56.0,
      scale.scale(24) * 1.24 + scale.scale(15) * 1.4 + 8,
    );
    final panelHeight = controlHeight(compact);
    final gap = compact ? 8.0 : 14.0;
    final fullHeight = screen.height - top - bottom;
    final wideGap = width < 740 ? 24.0 : 44.0;
    final wideCover = math.min(
      math.min(520.0, fullHeight),
      math.max(72.0, math.min(width * .48, width - wideGap - 238)),
    );
    final artWidth = wide ? wideCover : width;
    final detailLeft = wide ? left + wideCover + wideGap : left;
    final detailWidth = math.max(0.0, screen.width - right - detailLeft);
    final detailHeight = labelHeight + panelHeight;
    final detailTop = wide
        ? top + math.max(0.0, (fullHeight - detailHeight) / 2)
        : screen.height - bottom - detailHeight;

    // Resolve the destination once from the fully open layout. The controls
    // below must never pull the cover sideways as they come into view.
    final artBottom = wide ? screen.height - bottom : detailTop - gap;
    final hint = !wide && available.height > 670 && scale.scale(14) < 20
        ? (artBottom - top - artWidth + 24).clamp(0.0, 38.0)
        : 0.0;
    final room = math.max(thumb, artBottom - top - hint);
    final fullSize = math.max(thumb, math.min(artWidth, room));

    // Use the original Hero flight in screen coordinates, measured from the
    // leading edge so a folded dock and RTL both start at the real thumbnail.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final homeStart = rtl ? screen.width - home.right : home.left;
    final cardStart = rtl ? screen.width - card.right : card.left;
    final cover = playerCoverRectTween(
      Rect.fromLTWH(
        homeStart + miniInset,
        home.center.dy - thumb / 2,
        thumb,
        thumb,
      ),
      Rect.fromLTWH(
        (wide ? left + artWidth / 2 : screen.width / 2) - fullSize / 2,
        top + (room - fullSize) / 2,
        fullSize,
        fullSize,
      ),
    ).transform(t)!;
    final x = cover.left - cardStart;
    final y = cover.top - card.top;
    final size = cover.width;

    // Start beside the thumbnail. Only use space the rising cover has
    // already cleared to reveal the transport during a partial pull.
    final labelH = lerpDouble(home.height, labelHeight, lift)!;
    final naturalTop = detailTop * t;
    final clearance = math.max(0.0, naturalTop - (y + size) - gap * t);
    final labelTop = wide
        ? naturalTop
        : naturalTop - clearance * (3 * t * (1 - t));

    final initialLabelStart =
        miniInset + thumb + (slim ? 8 : context.echoSpacing.sm);
    final endInset = slim ? 6.0 : context.echoSpacing.xs;
    final miniGap = miniActionGap(context, home.width);
    final initialLabelEnd =
        endInset +
        (onCover
            ? 0
            : condensed
            ? actionSize
            : actionSize * 2 + miniGap);
    final labelStart = lerpDouble(initialLabelStart, detailLeft, t)!;
    final labelEnd = lerpDouble(initialLabelEnd, right, lift)!;
    // The title travels out from beside the artwork. The transport stays
    // centered in the growing card, independently of the title's insets.
    final panelWidth = wide
        ? detailWidth
        : math.max(_minimumPanelWidth, card.width - left - right);
    // Part of the expanding card can be behind Android's navigation buttons.
    final visibleBottom = math.min(card.bottom, screen.height - safe.bottom);
    final visiblePanelHeight = visibleBottom - card.top - labelTop - labelH;
    final actionWidth = song.isPreview
        ? actionSize
        : actionSize * 2 + context.echoSpacing.xxs;
    final actionsT = const Interval(
      .20,
      .42,
      curve: Curves.easeOut,
    ).transform(t);
    final miniSubtitle = scale.scale(1) <= (slim ? 1.18 : 1.4);
    final grow = Curves.easeOut.transform(((t - .03) / .58).clamp(0.0, 1.0));
    final showSubtitle = miniSubtitle || lift == 1;
    final identity = SizedBox(
      height: labelH,
      child: Row(
        children: [
          Expanded(
            child: PlayerIdentity(
              song: song,
              useHero: !preview,
              showSubtitle: showSubtitle,
              allowMarquee: settled,
              expansion: grow,
              direction: direction,
            ),
          ),
          if (actions != null && lift > 0) ...[
            SizedBox(width: 8 * lift),
            SizedBox(
              width: actionWidth * lift,
              child: OverflowBox(
                minWidth: actionWidth,
                maxWidth: actionWidth,
                alignment: AlignmentDirectional.centerEnd,
                child: EchoGlassFade(
                  opacity: actionsT,
                  child: actionsT == 0 ? null : actions,
                ),
              ),
            ),
          ],
        ],
      ),
    );
    final headerOpacity = const Interval(
      .52,
      1.0,
      curve: Curves.easeInOut,
    ).transform(t);
    final backdrop = EchoPlayerBackdrop(
      visuals: visuals,
      artwork: song.artworkReference,
      mode: stage ? EchoPlayerBackdropMode.stage : EchoPlayerBackdropMode.mini,
      expansion: stage ? 0 : t,
    );
    final content = Stack(
      key: preview
          ? const ValueKey('player-pull-preview')
          : ValueKey(
              wide ? 'full_player_wide_layout' : 'full_player_portrait_layout',
            ),
      fit: StackFit.expand,
      children: [
        ClipRRect(
          clipBehavior: stage ? Clip.none : Clip.antiAlias,
          borderRadius: BorderRadius.circular(edge),
          child: Hero(
            tag: playerBackgroundHeroTag,
            createRectTween: playerBackgroundRectTween,
            transitionOnUserGestures: true,
            flightShuttleBuilder: playerBackgroundFlightShuttleBuilder,
            child: backdrop,
          ),
        ),
        // A fully faded header may still own the active dismiss gesture.
        if (header != null && (holdHeader || headerOpacity > 0))
          Positioned(
            top: math.min(safe.top * chrome, y - _headerHeight),
            left: safe.left,
            right: safe.right,
            height: _headerHeight,
            child: EchoGlassFade(opacity: headerOpacity, child: header),
          ),
        PositionedDirectional(
          key: ValueKey(
            wide ? 'full_player_artwork_pane' : 'full_player_artwork_slot',
          ),
          start: x,
          top: wide && stage ? top : y,
          width: size,
          height: wide && stage ? fullHeight : size,
          child: Center(
            child: SizedBox.square(
              dimension: size,
              child:
                  artwork?.call(size, t, thumb / 2) ??
                  PlayerCoverArt(
                    song: song,
                    size: size,
                    useHero: false,
                    expansion: t,
                    compactRadius: thumb / 2,
                    presence: playing ? 1 : 0,
                  ),
            ),
          ),
        ),
        if (lyricHint != null && hint * chrome >= 24)
          PositionedDirectional(
            start: left,
            end: right,
            top: labelTop - gap - hint * chrome - 4,
            height: 48,
            child: Opacity(opacity: headerOpacity, child: lyricHint),
          ),
        // Inserting/removing the optional lyric line must not recycle the
        // identity and the complete transport as another Positioned child.
        PositionedDirectional(
          key: const ValueKey('player-stage-details'),
          start: wide ? labelStart : 0,
          end: wide ? labelEnd : 0,
          top: wide && stage ? top : labelTop,
          height: wide && stage ? fullHeight : null,
          child: _StageDetails(
            wide: wide && stage,
            identity: wide
                ? identity
                : Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: labelStart,
                      end: labelEnd,
                    ),
                    child: identity,
                  ),
            // The panel is transparent below the start of its fade. Leave
            // the first frame to the artwork and the mini-player glyphs.
            panel: t <= .08
                ? null
                : controls?.call(
                    compact,
                    stage ? panelHeight + 24 : visiblePanelHeight,
                  ),
            panelWidth: panelWidth,
            progress: t,
            panelHeight: panelHeight,
          ),
        ),
        if (fade > 0) ...[
          PositionedDirectional(
            end: onCover ? null : endInset,
            // The compact layout puts the play glyph directly on the cover.
            // Follow its painted bounds instead of the bottom of the card.
            start: onCover ? x : null,
            top: onCover ? y : null,
            bottom: onCover ? null : (home.height - actionSize) / 2,
            child: Opacity(
              opacity: fade,
              child: Row(
                spacing: miniGap,
                children: [
                  Container(
                    alignment: Alignment.center,
                    width: onCover ? size : actionSize,
                    height: onCover ? size : actionSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: onCover
                          ? const Color(0x82000000)
                          : context.echoColors.ink.withValues(alpha: .09),
                    ),
                    child: EchoIcon(
                      playing ? AppIcons.pause : AppIcons.play,
                      color: onCover ? Colors.white : context.echoColors.ink,
                      size: 22,
                    ),
                  ),
                  if (!condensed)
                    SizedBox.square(
                      dimension: actionSize,
                      child: Icon(
                        AppIcons.more,
                        size: 22,
                        color: context.echoColors.ink,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
    return EchoGlassMotion(
      token: stage ? null : (t, card.topLeft),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!stage)
            ColoredBox(
              color: Colors.black.withValues(
                alpha: .33 * Curves.easeOutSine.transform(t),
              ),
            ),
          Positioned.fromRect(
            rect: card,
            child: ClipRect(
              key: const ValueKey('player-background-flight'),
              clipBehavior: stage ? Clip.none : Clip.hardEdge,
              child: PlayerAtmosphereScope(
                enabled: playing && !preview && stage,
                child: content,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StageDetails extends StatelessWidget {
  const _StageDetails({
    required this.wide,
    required this.identity,
    required this.panel,
    required this.panelWidth,
    required this.progress,
    required this.panelHeight,
  });

  final bool wide;
  final Widget identity;
  final Widget? panel;
  final double panelWidth;
  final double progress;
  final double panelHeight;

  @override
  Widget build(BuildContext context) {
    final details = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        identity,
        if (panel != null)
          SizedBox(
            height: panelHeight,
            child: OverflowBox(
              minWidth: panelWidth,
              maxWidth: panelWidth,
              child: PlayerStage._buildForegroundTransition(
                context,
                progress,
                panel!,
              ),
            ),
          ),
      ],
    );
    if (!wide) return details;
    return LayoutBuilder(
      builder: (context, bounds) => SingleChildScrollView(
        key: const ValueKey('full_player_details_pane'),
        primary: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: bounds.maxHeight),
          child: details,
        ),
      ),
    );
  }
}

/// The same single line advances from the thumbnail to the large left-aligned
/// title. Keep previous tracks out of Hero discovery and accessibility.
class PlayerIdentity extends StatelessWidget {
  const PlayerIdentity({
    super.key,
    required this.song,
    required this.useHero,
    required this.showSubtitle,
    this.allowMarquee = true,
    this.expansion = 0,
    this.direction = 1,
  });

  final Song song;
  final bool useHero;
  final bool showSubtitle;
  final bool allowMarquee;
  final double expansion;
  final int direction;

  @override
  Widget build(BuildContext context) {
    final artist = song.artist?.trim() ?? '';
    final album = song.album?.trim() ?? '';
    final subtitle = [
      if (artist.isNotEmpty) artist,
      if (album.isNotEmpty && (artist.isEmpty || expansion > .38)) album,
    ].join(' · ');
    final type = context.echoTypography;
    final compact = expansion < .5;
    final largeTitle = type.headline.copyWith(
      fontSize: 24,
      height: 1.20,
      letterSpacing: -.5,
    );
    final largeSubtitle = type.body.copyWith(height: 1.34);
    final titleStyle = compact ? type.title : largeTitle;
    final subStyle = (compact ? type.metadata : largeSubtitle).copyWith(
      color: context.echoColors.muted,
    );

    Widget line(Widget text, String tag, TextStyle small, TextStyle large) {
      // Shape at the two real type sizes. Fractional font sizes/weights
      // otherwise add fresh glyphs to Impeller's atlas on every drag tick.
      // Lay out long lines at their visible width before scaling the pixels.
      if (expansion > 0 && expansion < 1) {
        final scaler = MediaQuery.textScalerOf(context);
        final start = scaler.scale(small.fontSize!);
        final end = scaler.scale(large.fontSize!);
        final scale =
            lerpDouble(start, end, expansion)! / (compact ? start : end);
        const anchor = AlignmentDirectional.centerStart;
        text = FractionallySizedBox(
          widthFactor: 1 / scale,
          alignment: anchor,
          child: Align(
            alignment: anchor,
            heightFactor: scale,
            child: Transform.scale(
              scale: scale,
              alignment: anchor,
              filterQuality: FilterQuality.low,
              child: text,
            ),
          ),
        );
      }
      final label = Material(type: MaterialType.transparency, child: text);
      if (!useHero) return label;
      return Hero(
        tag: tag,
        placeholderBuilder: miniPlayerTextPlaceholder,
        transitionOnUserGestures: true,
        createRectTween: playerLinearRectTween,
        flightShuttleBuilder: playerTextFlightShuttleBuilder,
        child: label,
      );
    }

    final title = song.title.replaceAll(RegExp(r'[\r\n]+'), ' ');
    final identity = Column(
      key: ValueKey(song.id),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line(
          expansion == 1 && allowMarquee
              ? PlayerTitle(
                  title,
                  style: titleStyle,
                  textAlign: TextAlign.start,
                )
              : Text(
                  title,
                  style: titleStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
          playerTitleHeroTag,
          type.title,
          largeTitle,
        ),
        if (showSubtitle && subtitle.isNotEmpty) ...[
          if (expansion > 0) SizedBox(height: 4 * expansion),
          line(
            Text(
              subtitle,
              style: subStyle,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.start,
            ),
            playerSubtitleHeroTag,
            type.metadata,
            largeSubtitle,
          ),
        ],
      ],
    );
    if (expansion == 0) return identity;
    return EchoKeyedSwitcher(
      token: song.id,
      duration: context.echoMotion.resolve(context, context.echoMotion.state),
      layoutBuilder: (current, outgoing) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          for (final child in outgoing)
            ExcludeSemantics(child: HeroMode(enabled: false, child: child)),
          if (current != null) current,
        ],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: Offset(.085 * direction, 0),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: identity,
    );
  }
}
