import 'package:flutter/material.dart';

import '../core/design/echo_design.dart';

@immutable
class EchoMediaAction {
  const EchoMediaAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.iconBuilder,
    this.enableHaptics = true,
  });

  // The repository callback confirms a successful favorite with its own
  // detent. Don't add an immediate second pulse on pointer down.
  const EchoMediaAction.favorite({
    required this.selected,
    required this.label,
    required this.onPressed,
  }) : icon = selected ? AppIcons.heart : AppIcons.heartOutline,
       iconBuilder = EchoAnimatedIconSwitcher.favorite,
       enableHaptics = false;

  final IconData icon;
  final Widget Function(Icon icon)? iconBuilder;
  final bool enableHaptics;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;
}

/// Shared action hierarchy for albums, artists, and playlists.
///
/// A single play capsule and its secondary icons share a wrapping row.
/// When shuffle is present, the two labeled actions get a row of their own.
class EchoMediaActions extends StatelessWidget {
  const EchoMediaActions({
    super.key,
    required this.onPlay,
    this.onShuffle,
    this.showShuffle = false,
    this.alignment = WrapAlignment.start,
    this.playLabel = '播放',
    this.shuffleLabel = '随机播放',
    this.playIcon = AppIcons.play,
    this.shuffleIcon = AppIcons.shuffle,
    this.secondaryActions = const <EchoMediaAction>[],
  });

  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  /// Keeps the shuffle action in the hierarchy when [onShuffle] is null.
  final bool showShuffle;
  final WrapAlignment alignment;
  final String playLabel;
  final String shuffleLabel;
  final IconData playIcon;
  final IconData shuffleIcon;
  final List<EchoMediaAction> secondaryActions;

  @override
  Widget build(BuildContext context) {
    final withShuffle = showShuffle || onShuffle != null;
    final play = EchoButton.primary(
      label: playLabel,
      leadingIcon: playIcon,
      onPressed: onPlay,
      expand: withShuffle,
      enableHaptics: true,
    );
    final icons = [
      for (final action in secondaryActions)
        EchoIconButton(
          embedded: true,
          icon: action.icon,
          iconBuilder: action.iconBuilder,
          label: action.label,
          selected: action.selected,
          onPressed: action.onPressed,
          enableHaptics: action.enableHaptics,
        ),
    ];
    if (!withShuffle) {
      return Wrap(
        alignment: alignment,
        spacing: context.echoSpacing.xs,
        runSpacing: context.echoSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [play, ...icons],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final scaledLabelSize = MediaQuery.textScalerOf(
          context,
        ).scale(context.echoTypography.label.fontSize ?? 13);
        final stackPrimaryActions =
            constraints.maxWidth < 340 || scaledLabelSize >= 20;

        final shuffle = EchoButton.secondary(
          label: shuffleLabel,
          leadingIcon: shuffleIcon,
          onPressed: onShuffle,
          expand: true,
          enableHaptics: true,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (stackPrimaryActions) ...<Widget>[
              play,
              SizedBox(height: context.echoSpacing.xs),
              shuffle,
            ] else
              Row(
                children: <Widget>[
                  Expanded(child: play),
                  SizedBox(width: context.echoSpacing.sm),
                  Expanded(child: shuffle),
                ],
              ),
            if (secondaryActions.isNotEmpty) ...<Widget>[
              SizedBox(height: context.echoSpacing.sm),
              Wrap(
                alignment: alignment,
                spacing: context.echoSpacing.xs,
                runSpacing: context.echoSpacing.xs,
                children: icons,
              ),
            ],
          ],
        );
      },
    );
  }
}
