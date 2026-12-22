import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassSwitch;

import '../../../core/design/echo_design.dart';

class EchoSettingsSection extends StatelessWidget {
  const EchoSettingsSection({
    super.key,
    required this.title,
    required this.children,
    this.description,
    this.grouped = false,
  });

  final String title;
  final String? description;
  final bool grouped;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EchoSectionHeader(title: title, description: description),
        SizedBox(height: context.echoSpacing.xs),
        if (grouped)
          EchoCanvasGroup(
            padding: EdgeInsets.symmetric(vertical: context.echoSpacing.xxs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          )
        else
          ...children,
      ],
    );
  }
}

class EchoSettingRow extends StatelessWidget {
  const EchoSettingRow({
    super.key,
    this.icon,
    required this.title,
    this.description,
    this.value,
    this.valueLeading,
    this.trailing,
    this.onPressed,
    this.selected = false,
    this.toggled,
    this.highlightSelected = false,
    this.destructive = false,
    this.semanticLabel,
  });

  /// Optional leading glyph. Rows whose trailing control already states the
  /// state, such as single-choice rows, leave this null.
  final IconData? icon;
  final String title;
  final String? description;
  final String? value;
  final Widget? valueLeading;
  final Widget? trailing;
  final VoidCallback? onPressed;
  final bool selected;
  final bool? toggled;
  final bool highlightSelected;
  final bool destructive;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final accent = destructive ? colors.error : context.echoColors.ink;
    final trimmedValue = value?.trim();
    final hasValue = trimmedValue != null && trimmedValue.isNotEmpty;
    final trimmedDescription = description?.trim();
    final hasDescription =
        trimmedDescription != null && trimmedDescription.isNotEmpty;
    final label =
        semanticLabel ??
        <String>[
          title,
          if (hasValue) trimmedValue,
          if (hasDescription) trimmedDescription,
          if (selected) '已选择',
        ].join('，');

    return Padding(
      padding: EdgeInsets.only(bottom: spacing.xxs),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final inlineTrailingValue =
              hasValue &&
              constraints.maxWidth >= 340 &&
              textScale < 1.35 &&
              trimmedValue.length <= 18;
          final subtitleParts = <String>[
            if (hasValue && !inlineTrailingValue) trimmedValue,
            if (hasDescription) trimmedDescription,
          ];
          final minHeight = subtitleParts.isEmpty ? 56.0 : 68.0;

          return EchoPressable(
            semanticLabel: label,
            selected: selected ? true : null,
            toggled: toggled,
            onPressed: onPressed,
            minimumSize: Size(double.infinity, minHeight),
            child: AnimatedContainer(
              duration: context.echoMotion.resolve(
                context,
                context.echoMotion.state,
              ),
              curve: context.echoMotion.easeOut,
              padding: EdgeInsets.symmetric(
                horizontal: spacing.sm,
                vertical: spacing.xs,
              ),
              decoration: BoxDecoration(
                color: selected && highlightSelected
                    ? accent.withValues(alpha: 0.1)
                    : Colors.transparent,
                borderRadius: context.echoRadii.control,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    SizedBox.square(
                      dimension: 34,
                      child: Center(
                        child: Icon(icon!, size: 23, color: accent),
                      ),
                    ),
                    SizedBox(width: spacing.sm),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: context.echoTypography.title.copyWith(
                            color: destructive ? colors.error : colors.ink,
                          ),
                        ),
                        if (subtitleParts.isNotEmpty) ...<Widget>[
                          SizedBox(height: spacing.xxs),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              if (!inlineTrailingValue &&
                                  valueLeading != null) ...<Widget>[
                                valueLeading!,
                                SizedBox(width: spacing.xxs),
                              ],
                              Flexible(
                                child: Text(
                                  subtitleParts.join(' · '),
                                  style: context.echoTypography.metadata
                                      .copyWith(color: colors.muted),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (inlineTrailingValue) ...<Widget>[
                    SizedBox(width: spacing.sm),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * 0.36,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (valueLeading != null) ...<Widget>[
                            valueLeading!,
                            SizedBox(width: spacing.xs),
                          ],
                          Flexible(
                            child: Text(
                              trimmedValue,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: context.echoTypography.metadata.copyWith(
                                color: colors.muted,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(width: spacing.xs),
                  trailing ??
                      Icon(
                        AppIcons.chevronRight,
                        size: 20,
                        color: colors.muted,
                      ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class EchoToggleSettingRow extends StatelessWidget {
  const EchoToggleSettingRow({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.description,
  });

  final IconData icon;
  final String title;
  final String? description;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    void change(bool next) {
      if (next == value) return;
      EchoHaptics.play(context, EchoHaptic.control);
      onChanged(next);
    }

    return EchoSettingRow(
      icon: icon,
      title: title,
      description: description,
      toggled: value,
      semanticLabel:
          '$title，${value ? '已开启' : '已关闭'}${description == null ? '' : '，$description'}',
      onPressed: () => change(!value),
      trailing: EchoToggleIndicator(value: value, onChanged: change),
    );
  }
}

class EchoChoiceRow extends StatelessWidget {
  const EchoChoiceRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onPressed,
    this.description,
    this.icon,
  });

  final String title;
  final String? description;
  final bool selected;
  final VoidCallback onPressed;

  /// Optional leading glyph. The trailing radio already states selection, so
  /// single-choice rows stay icon-free unless a caller names one.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return EchoSettingRow(
      icon: icon,
      title: title,
      description: description,
      selected: selected,
      highlightSelected: true,
      onPressed: onPressed,
      trailing: Icon(
        selected ? AppIcons.radioSelected : AppIcons.radio,
        size: 22,
        color: selected ? context.echoColors.accent : context.echoColors.muted,
      ),
    );
  }
}

class EchoProviderSettingRow extends StatelessWidget {
  const EchoProviderSettingRow({
    super.key,
    required this.index,
    required this.title,
    required this.description,
    required this.enabled,
    required this.onChanged,
    this.onConfigure,
    this.configureLabel = '配置',
  });

  final int index;
  final String title;
  final String description;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onConfigure;
  final String configureLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;

    return Padding(
      padding: EdgeInsets.only(bottom: spacing.xs),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: context.echoRadii.control,
          border: Border.all(color: colors.divider),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: spacing.xs,
            vertical: spacing.xs,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final dragHandle = MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: ReorderableDragStartListener(
                  index: index,
                  child: Semantics(
                    button: true,
                    label: '按住并拖动$title，调整优先顺序',
                    child: SizedBox.square(
                      dimension: context.echoInteraction.minimumTouchTarget,
                      child: Center(
                        child: Icon(
                          AppIcons.dragHandle,
                          size: 20,
                          color: colors.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              );
              final details = Padding(
                padding: EdgeInsets.symmetric(vertical: spacing.xxs),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: context.echoTypography.title),
                    if (description.trim().isNotEmpty) ...<Widget>[
                      SizedBox(height: spacing.xxs),
                      Text(
                        description,
                        style: context.echoTypography.metadata.copyWith(
                          color: colors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              );
              final configureButton = onConfigure == null
                  ? null
                  : EchoIconButton(
                      icon: AppIcons.tune,
                      label: '$configureLabel$title',
                      onPressed: onConfigure,
                    );
              void change(bool next) {
                if (next == enabled) return;
                EchoHaptics.play(context, EchoHaptic.control);
                onChanged(next);
              }

              final toggle = EchoPressable(
                semanticLabel: '${enabled ? '停用' : '启用'}$title',
                selected: enabled,
                toggled: enabled,
                onPressed: () => change(!enabled),
                minimumSize: const Size(60, 48),
                borderRadius: context.echoRadii.pill,
                child: Center(
                  child: EchoToggleIndicator(value: enabled, onChanged: change),
                ),
              );
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final stackActions =
                  constraints.maxWidth < 300 || textScale >= 1.4;

              if (stackActions) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        dragHandle,
                        SizedBox(width: spacing.xs),
                        Expanded(child: details),
                      ],
                    ),
                    SizedBox(height: spacing.xs),
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        start:
                            context.echoInteraction.minimumTouchTarget +
                            spacing.xs,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: <Widget>[
                          if (configureButton != null) ...<Widget>[
                            configureButton,
                            SizedBox(width: spacing.xs),
                          ],
                          toggle,
                        ],
                      ),
                    ),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  dragHandle,
                  SizedBox(width: spacing.xs),
                  Expanded(child: details),
                  if (configureButton != null) ...<Widget>[
                    SizedBox(width: spacing.xxs),
                    configureButton,
                  ],
                  SizedBox(width: spacing.xxs),
                  toggle,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class EchoProviderListSkeleton extends StatelessWidget {
  const EchoProviderListSkeleton({super.key, this.count = 4, this.padding});

  final int count;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding:
          padding ??
          EdgeInsets.fromLTRB(
            context.echoPageHorizontalPadding,
            context.echoSpacing.sm,
            context.echoPageHorizontalPadding,
            context.echoSpacing.xxl,
          ),
      itemCount: count + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: EdgeInsets.only(bottom: context.echoSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const EchoSkeleton.line(width: 120, height: 22),
                SizedBox(height: context.echoSpacing.xs),
                const EchoSkeleton.line(width: 260),
              ],
            ),
          );
        }

        return Padding(
          padding: EdgeInsets.only(bottom: context.echoSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const EchoSkeleton.circle(size: 48),
              SizedBox(width: context.echoSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const EchoSkeleton.line(height: 17),
                    SizedBox(height: context.echoSpacing.xs),
                    const EchoSkeleton.line(),
                    SizedBox(height: context.echoSpacing.xs),
                    const EchoSkeleton.line(width: 72, height: 10),
                  ],
                ),
              ),
              SizedBox(width: context.echoSpacing.sm),
              const EchoSkeleton(width: 60, height: 30),
            ],
          ),
        );
      },
    );
  }
}

class EchoMetricBlock extends StatelessWidget {
  const EchoMetricBlock({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.detail,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: <String>[label, value, if (detail != null) detail!].join('，'),
      child: ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: context.echoSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox.square(
                dimension: context.echoInteraction.minimumTouchTarget,
                child: Center(
                  child: Icon(icon, size: 22, color: context.echoColors.accent),
                ),
              ),
              SizedBox(width: context.echoSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      value,
                      style: context.echoTypography.headline.copyWith(
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    SizedBox(height: context.echoSpacing.xxs),
                    Text(label, style: context.echoTypography.label),
                    if (detail != null) ...<Widget>[
                      SizedBox(height: context.echoSpacing.xxs),
                      Text(
                        detail!,
                        style: context.echoTypography.metadata.copyWith(
                          color: context.echoColors.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EchoToggleIndicator extends StatelessWidget {
  const EchoToggleIndicator({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final motion = context.echoMotion;
    final quality = EchoGlass.qualityOf(context);
    if (quality != null && onChanged != null) {
      // The enclosing row owns the full 48dp target, keyboard and semantics.
      return ExcludeFocus(
        child: ExcludeSemantics(
          child: GlassSwitch(
            value: value,
            onChanged: onChanged!,
            activeColor: colors.accent,
            inactiveColor: colors.controlBoundary.withValues(alpha: .55),
            width: 54,
            height: 30,
            quality: quality,
            enableHaptics: false,
          ),
        ),
      );
    }

    return AnimatedContainer(
      duration: motion.resolve(context, motion.state),
      curve: motion.easeOut,
      width: 52,
      height: 30,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: value ? colors.accent : colors.raised,
        borderRadius: context.echoRadii.pill,
        border: Border.all(
          color: value ? colors.accent : colors.controlBoundary,
        ),
      ),
      child: AnimatedAlign(
        duration: motion.resolve(context, motion.state),
        curve: motion.easeOut,
        alignment: value
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: value ? colors.onAccent : colors.muted,
            shape: BoxShape.circle,
          ),
          child: const SizedBox.square(dimension: 22),
        ),
      ),
    );
  }
}

class EchoSpinningIcon extends StatefulWidget {
  const EchoSpinningIcon({
    super.key,
    this.icon = AppIcons.refresh,
    this.size = 20,
    this.color,
  });

  final IconData icon;
  final double size;
  final Color? color;

  @override
  State<EchoSpinningIcon> createState() => _EchoSpinningIconState();
}

class _EchoSpinningIconState extends State<EchoSpinningIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.echoReduceMotion) {
      _controller
        ..stop()
        ..value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(
      widget.icon,
      size: widget.size,
      color: widget.color ?? context.echoColors.accent,
    );
    if (context.echoReduceMotion) return glyph;
    return RotationTransition(turns: _controller, child: glyph);
  }
}
