import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/appearance_settings.dart';
import '../../../providers/theme_provider.dart';
import '../widgets/echo_settings_components.dart';

class ThemeSettingsPage extends ConsumerWidget {
  const ThemeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeSettingsProvider);
    final notifier = ref.read(themeSettingsProvider.notifier);
    final solid =
        MediaQuery.highContrastOf(context) || context.echoReduceMotion;

    return EchoScaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: EchoPageList(
            header: EchoTopBar.back(context: context, title: '外观与触觉'),
            padding: EdgeInsets.fromLTRB(
              context.echoPageHorizontalPadding,
              context.echoSpacing.sm,
              context.echoPageHorizontalPadding,
              context.echoSpacing.xxl + context.echoShellBottomObstruction,
            ),
            children: <Widget>[
              EchoSettingsSection(
                title: '外观模式',
                grouped: true,
                children: [
                  _ModePicker(
                    settings: settings,
                    onChanged: notifier.setThemeMode,
                  ),
                  const EchoDivider(),
                  EchoToggleSettingRow(
                    icon: AppIcons.darkMode,
                    title: '纯黑背景',
                    description: '深色模式下使用 OLED 纯黑底色。',
                    value: settings.oled,
                    onChanged: notifier.setOled,
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              _ColorThemePicker(
                settings: settings,
                onSelected: notifier.setColorTheme,
              ),
              SizedBox(height: context.echoSpacing.lg),
              _AppearanceSelector<EchoGlassQuality>(
                title: '液态玻璃',
                description: solid ? '已按系统辅助功能设置暂时使用纯色。' : null,
                options: _glassQualityOptions,
                value: settings.glassQuality,
                onSelected: notifier.setGlassQuality,
              ),
              SizedBox(height: context.echoSpacing.lg),
              _AppearanceSelector(
                title: '触觉反馈',
                options: _hapticOptions,
                value: settings.hapticLevel,
                onSelected: (value) {
                  EchoHaptics.preview(value);
                  notifier.setHapticLevel(value);
                },
              ),
              SizedBox(height: context.echoSpacing.lg),
              _AppearanceSelector(
                title: '界面密度',
                options: _densityOptions,
                value: settings.density,
                onSelected: notifier.setDensity,
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '文字大小',
                description: '在系统字号的基础上调整。',
                children: <Widget>[
                  EchoCanvasGroup(
                    padding: EdgeInsets.all(context.echoSpacing.md),
                    child: _TextScaleSetting(
                      value: settings.textScale,
                      onCommitted: notifier.setTextScale,
                    ),
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              _AppearanceSelector(
                title: '歌曲行',
                options: _songRowOptions,
                value: settings.songRowStyle,
                onSelected: notifier.setSongRowStyle,
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '恢复默认',
                description: '保留外观模式，重置其余选项。',
                children: <Widget>[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: EchoButton.secondary(
                      label: '恢复默认外观',
                      leadingIcon: AppIcons.refresh,
                      onPressed:
                          settings == AppearanceSettings(mode: settings.mode)
                          ? null
                          : notifier.resetAppearance,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModePicker extends StatelessWidget {
  const _ModePicker({required this.settings, required this.onChanged});

  final AppearanceSettings settings;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final light = EchoColors.light(theme: settings.colorTheme);
    final dark = EchoColors.dark(
      theme: settings.colorTheme,
      oled: settings.oled,
    );
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    const modes = {
      ThemeMode.system: '跟随系统',
      ThemeMode.light: '浅色',
      ThemeMode.dark: '深色',
    };

    void select(ThemeMode mode) {
      if (settings.mode == mode) return;
      EchoHaptics.play(context, EchoHaptic.selection);
      onChanged(mode);
    }

    Widget choice(ThemeMode mode) {
      final selected = settings.mode == mode;
      return EchoPressable(
        semanticLabel: modes[mode],
        selected: selected,
        scaleOnPress: true,
        borderRadius: context.echoRadii.surface,
        onPressed: () => select(mode),
        child: Column(
          children: [
            AnimatedContainer(
              duration: context.echoMotion.resolve(
                context,
                context.echoMotion.state,
              ),
              curve: context.echoMotion.easeOut,
              height: 116,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: context.echoRadii.surface,
                border: Border.all(
                  color: selected ? context.echoColors.ink : Colors.transparent,
                  width: 2,
                ),
              ),
              child: ClipRRect(
                borderRadius: context.echoRadii.control,
                child: _ThemeSample(mode: mode, light: light, dark: dark),
              ),
            ),
            SizedBox(height: spacing.xs),
            Text(
              modes[mode]!,
              textAlign: TextAlign.center,
              style: context.echoTypography.label.copyWith(
                color: selected ? context.echoColors.ink : colors.muted,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    if (MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
        MediaQuery.sizeOf(context).width < 330) {
      final slot = EchoCanvasGroupSlot.maybeOf(context);
      final entries = modes.entries.toList(growable: false);
      return Column(
        children: [
          for (var i = 0; i < entries.length; i++)
            EchoCanvasGroupSlot(
              isFirst: i == 0 && (slot?.isFirst ?? true),
              isLast: i == entries.length - 1 && (slot?.isLast ?? true),
              child: EchoChoiceRow(
                title: entries[i].value,
                selected: settings.mode == entries[i].key,
                onPressed: () => select(entries[i].key),
              ),
            ),
        ],
      );
    }
    return Padding(
      padding: EdgeInsets.all(spacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final mode in modes.keys) ...[
            if (mode != ThemeMode.system) SizedBox(width: spacing.xs),
            Expanded(child: choice(mode)),
          ],
        ],
      ),
    );
  }
}

/// Miniature list and transport. The system option shows both appearances,
/// with the one currently selected by the OS in front.
class _ThemeSample extends StatelessWidget {
  const _ThemeSample({
    required this.mode,
    required this.light,
    required this.dark,
  });
  final ThemeMode mode;
  final EchoColors light;
  final EchoColors dark;

  @override
  Widget build(BuildContext context) {
    final automatic = mode == ThemeMode.system;
    final useDark =
        mode == ThemeMode.dark ||
        (automatic &&
            MediaQuery.platformBrightnessOf(context) == Brightness.dark);
    Widget page(EchoColors colors) {
      Widget line(double width, double height, Color color) =>
          FractionallySizedBox(
            widthFactor: width,
            child: Container(
              height: height,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          );
      final covers = [
        colors.primaryFill,
        const Color(0xffbd826b),
        const Color(0xff758cb1),
      ];
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.canvas,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.divider),
        ),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              line(.52, 5, colors.ink),
              const Spacer(),
              for (var i = 0; i < covers.length; i++) ...[
                Row(
                  children: [
                    Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: covers[i],
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Icon(
                        i == 0 ? AppIcons.album : AppIcons.music,
                        size: 8,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          line(
                            i == 1 ? .6 : .88,
                            3,
                            colors.ink.withValues(alpha: .82),
                          ),
                          const SizedBox(height: 2),
                          line(.46, 2, colors.muted.withValues(alpha: .56)),
                        ],
                      ),
                    ),
                  ],
                ),
                const Spacer(),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                height: 18,
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    colors.accent.withValues(alpha: .16),
                    colors.surface,
                  ),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  children: [
                    Icon(AppIcons.album, size: 10, color: colors.ink),
                    const SizedBox(width: 3),
                    Expanded(child: line(.88, 2, colors.ink)),
                    const SizedBox(width: 3),
                    EchoIcon(AppIcons.play, size: 9, color: colors.ink),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final current = page(useDark ? dark : light);
    if (!automatic) return current;
    return Stack(
      children: [
        Positioned.fill(
          left: 11,
          bottom: 12,
          child: page(useDark ? light : dark),
        ),
        Positioned.fill(right: 11, top: 12, child: current),
      ],
    );
  }
}

class _ColorThemePicker extends StatelessWidget {
  const _ColorThemePicker({required this.settings, required this.onSelected});

  final AppearanceSettings settings;
  final ValueChanged<EchoColorTheme> onSelected;

  @override
  Widget build(BuildContext context) {
    final selected = settings.colorTheme;
    final spacing = context.echoSpacing;
    final colors = context.echoColors;
    final useDarkPreview = switch (settings.mode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };

    void select(EchoColorTheme theme) {
      if (theme == selected) return;
      EchoHaptics.play(context, EchoHaptic.selection);
      onSelected(theme);
    }

    final large =
        MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
        MediaQuery.sizeOf(context).width < 340;

    if (large) {
      return EchoSettingsSection(
        title: '主题配色',
        grouped: true,
        children: <Widget>[
          for (final option in EchoColorTheme.values)
            EchoChoiceRow(
              title: option == EchoColorTheme.celadon
                  ? '${option.label}（默认）'
                  : option.label,
              description: option.description,
              selected: selected == option,
              onPressed: () => select(option),
            ),
        ],
      );
    }

    const themes = EchoColorTheme.values;
    return EchoSettingsSection(
      title: '主题配色',
      children: <Widget>[
        EchoCanvasGroup(
          padding: EdgeInsets.all(spacing.xs),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 520) {
                return Row(
                  children: <Widget>[
                    for (var i = 0; i < themes.length; i++) ...<Widget>[
                      if (i > 0) SizedBox(width: spacing.xs),
                      Expanded(
                        child: _ColorThemeTile(
                          theme: themes[i],
                          isDefault: i == 0,
                          compact: true,
                          selected: selected == themes[i],
                          useDarkPreview: useDarkPreview,
                          oled: settings.oled,
                          onPressed: () => select(themes[i]),
                        ),
                      ),
                    ],
                  ],
                );
              }
              return Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _ColorThemeTile(
                          theme: themes[0],
                          isDefault: true,
                          selected: selected == themes[0],
                          useDarkPreview: useDarkPreview,
                          oled: settings.oled,
                          onPressed: () => select(themes[0]),
                        ),
                      ),
                      SizedBox(width: spacing.xs),
                      Expanded(
                        child: _ColorThemeTile(
                          theme: themes[1],
                          selected: selected == themes[1],
                          useDarkPreview: useDarkPreview,
                          oled: settings.oled,
                          onPressed: () => select(themes[1]),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: spacing.xs),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _ColorThemeTile(
                          theme: themes[2],
                          selected: selected == themes[2],
                          useDarkPreview: useDarkPreview,
                          oled: settings.oled,
                          onPressed: () => select(themes[2]),
                        ),
                      ),
                      SizedBox(width: spacing.xs),
                      Expanded(
                        child: _ColorThemeTile(
                          theme: themes[3],
                          selected: selected == themes[3],
                          useDarkPreview: useDarkPreview,
                          oled: settings.oled,
                          onPressed: () => select(themes[3]),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        SizedBox(height: spacing.xs),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: spacing.xs),
          child: Text(
            selected.description,
            style: context.echoTypography.metadata.copyWith(
              color: colors.muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _ColorThemeTile extends StatelessWidget {
  const _ColorThemeTile({
    required this.theme,
    required this.selected,
    required this.useDarkPreview,
    required this.oled,
    required this.onPressed,
    this.isDefault = false,
    this.compact = false,
  });

  final EchoColorTheme theme;
  final bool selected;
  final bool useDarkPreview;
  final bool oled;
  final bool isDefault;
  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    final sample = useDarkPreview
        ? EchoColors.dark(theme: theme, oled: oled)
        : EchoColors.light(theme: theme);

    return EchoPressable(
      key: ValueKey<String>('color-theme-${theme.name}'),
      semanticLabel: '主题配色，${theme.label}${isDefault ? '，默认' : ''}',
      selected: selected,
      scaleOnPress: true,
      borderRadius: context.echoRadii.surface,
      onPressed: onPressed,
      child: AnimatedContainer(
        duration: context.echoMotion.resolve(context, context.echoMotion.state),
        curve: context.echoMotion.easeOut,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? spacing.xs : spacing.sm,
          vertical: compact ? spacing.xs : spacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: selected
              ? colors.selectionFill
              : colors.raised.withValues(alpha: 0.45),
          borderRadius: context.echoRadii.surface,
          border: Border.all(
            color: selected ? colors.ink : colors.divider,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: <Widget>[
            _OpticalThemeSwatch(sample: sample),
            SizedBox(width: spacing.xs + 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    theme.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.echoTypography.label.copyWith(
                      color: selected ? colors.ink : colors.muted,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  if (isDefault && !compact)
                    Text(
                      '默认',
                      style: context.echoTypography.metadata.copyWith(
                        fontSize: 11,
                        color: colors.muted,
                      ),
                    ),
                ],
              ),
            ),
            if (selected) Icon(AppIcons.check, size: 16, color: colors.accent),
          ],
        ),
      ),
    );
  }
}

class _OpticalThemeSwatch extends StatelessWidget {
  const _OpticalThemeSwatch({required this.sample});

  final EchoColors sample;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 34,
        height: 34,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: sample.canvas,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: sample.divider),
        ),
        child: Stack(
          children: <Widget>[
            Align(
              alignment: AlignmentDirectional.bottomStart,
              child: Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  color: sample.primaryFill.withValues(
                    alpha: sample.primaryGlassAlpha,
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.topEnd,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: sample.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppearanceOption<T> {
  const _AppearanceOption(this.value, this.label, this.description);

  final T value;
  final String label;
  final String description;
}

class _AppearanceSelector<T> extends StatelessWidget {
  const _AppearanceSelector({
    required this.title,
    this.description,
    required this.options,
    required this.value,
    required this.onSelected,
  });

  final String title;
  final String? description;
  final List<_AppearanceOption<T>> options;
  final T value;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final selected = options.indexWhere((o) => o.value == value);
    void select(T next) {
      if (next is! EchoHapticLevel) {
        if (next == value) return;
        EchoHaptics.play(context, EchoHaptic.selection);
      }
      onSelected(next);
    }

    final large =
        MediaQuery.textScalerOf(context).scale(1) > 1.3 ||
        MediaQuery.sizeOf(context).width < 350;
    return EchoSettingsSection(
      title: title,
      description: description,
      grouped: large,
      children: [
        if (large)
          for (final option in options)
            EchoChoiceRow(
              title: option.label,
              description: option.description,
              selected: value == option.value,
              onPressed: () => select(option.value),
            )
        else ...[
          EchoSegments(
            labels: [for (final option in options) option.label],
            semanticLabels: [
              for (final option in options) '$title，${option.label}',
            ],
            selected: selected,
            onSelected: (index) => select(options[index].value),
          ),
          SizedBox(height: context.echoSpacing.xs),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.echoSpacing.xs),
            child: Text(
              options[selected].description,
              style: context.echoTypography.metadata,
            ),
          ),
        ],
      ],
    );
  }
}

const List<_AppearanceOption<EchoGlassQuality>>
_glassQualityOptions = <_AppearanceOption<EchoGlassQuality>>[
  _AppearanceOption(EchoGlassQuality.auto, '自动', '根据设备算力与帧率自动调整液态玻璃渲染质量。'),
  _AppearanceOption(EchoGlassQuality.minimal, '静态', '停用实时玻璃着色器与模糊，适合低算力与省电场景。'),
  _AppearanceOption(EchoGlassQuality.standard, '标准', '使用轻量二维玻璃效果，兼顾流畅与通透感。'),
  _AppearanceOption(EchoGlassQuality.premium, '精细', '启用完整实时折射与高光质感（需硬件支持）。'),
];

const _hapticOptions = [
  _AppearanceOption(EchoHapticLevel.off, '关闭', '操作时不振动。'),
  _AppearanceOption(EchoHapticLevel.soft, '轻柔', '只在切歌等关键操作时轻轻一振。'),
  _AppearanceOption(EchoHapticLevel.standard, '标准', '选择、切歌和拖动到位时轻振。'),
  _AppearanceOption(EchoHapticLevel.strong, '增强', '切歌和拖动的反馈更明显。'),
];

const List<_AppearanceOption<EchoDensity>> _densityOptions =
    <_AppearanceOption<EchoDensity>>[
      _AppearanceOption(EchoDensity.compact, '紧凑', '减少间距，一屏显示更多内容。'),
      _AppearanceOption(EchoDensity.standard, '标准', '使用默认间距。'),
      _AppearanceOption(EchoDensity.comfortable, '宽松', '加大间距和图标。'),
    ];

const List<_AppearanceOption<EchoSongRowStyle>> _songRowOptions =
    <_AppearanceOption<EchoSongRowStyle>>[
      _AppearanceOption(EchoSongRowStyle.minimal, '精简', '隐藏封面，歌名与歌手并排显示。'),
      _AppearanceOption(EchoSongRowStyle.standard, '标准', '显示封面、歌手与时长。'),
      _AppearanceOption(EchoSongRowStyle.detailed, '详细', '同时显示专辑与音质。'),
    ];

/// Drags the in-app text scale without writing storage on every tick.
class _TextScaleSetting extends StatefulWidget {
  const _TextScaleSetting({required this.value, required this.onCommitted});

  final double value;
  final ValueChanged<double> onCommitted;

  @override
  State<_TextScaleSetting> createState() => _TextScaleSettingState();
}

class _TextScaleSettingState extends State<_TextScaleSetting> {
  double? _draft;

  @override
  void didUpdateWidget(covariant _TextScaleSetting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _draft = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = _draft ?? widget.value;
    String percent(double scale) => '${(scale * 100).round()}%';
    void commit(double next) {
      setState(() => _draft = null);
      widget.onCommitted(next);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: Text('当前倍率', style: context.echoTypography.label)),
            Text(
              percent(value),
              style: context.echoTypography.metadata.copyWith(
                color: context.echoColors.muted,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        EchoSlider(
          value: value,
          min: AppearanceSettings.minTextScale,
          max: AppearanceSettings.maxTextScale,
          semanticLabel: '文字大小',
          semanticValueFormatter: percent,
          onChanged: (next) => setState(() => _draft = next),
          onChangeEnd: commit,
          onChangeCancel: () => setState(() => _draft = null),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: EchoButton.ghost(
            label: '恢复 100%',
            onPressed: value == 1.0 ? null : () => commit(1.0),
          ),
        ),
      ],
    );
  }
}
