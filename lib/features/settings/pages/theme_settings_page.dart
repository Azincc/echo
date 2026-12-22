import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/theme/color_scheme.dart';
import '../../../data/models/appearance_settings.dart';
import '../../../providers/theme_provider.dart';
import '../widgets/echo_settings_components.dart';

class ThemeSettingsPage extends ConsumerWidget {
  const ThemeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(themeSettingsProvider);
    final notifier = ref.read(themeSettingsProvider.notifier);
    final appearance = settings.appearance;

    return EchoScaffold(
      topBar: EchoTopBar.back(context: context, title: '主题设置'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              context.echoPageHorizontalPadding,
              context.echoSpacing.sm,
              context.echoPageHorizontalPadding,
              context.echoSpacing.xxl + context.echoShellBottomObstruction,
            ),
            children: <Widget>[
              EchoSettingsSection(
                title: '外观模式',
                children: [
                  _ModePicker(
                    settings: settings,
                    onChanged: notifier.setThemeMode,
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              _AppearanceSelector(
                title: '玻璃效果',
                options: _glassOptions,
                value: appearance.glassMode,
                note:
                    MediaQuery.highContrastOf(context) ||
                        context.echoReduceMotion
                    ? '已跟随系统使用纯色，方便阅读。'
                    : null,
                onSelected: (value) {
                  if (appearance.glassMode == value) return;
                  notifier.setGlassMode(value);
                },
              ),
              SizedBox(height: context.echoSpacing.lg),
              _AppearanceSelector(
                title: '触觉反馈',
                options: _hapticOptions,
                value: appearance.hapticLevel,
                onSelected: (value) {
                  EchoHaptics.preview(value);
                  notifier.setHapticLevel(value);
                },
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '强调色',
                grouped: true,
                children: [
                  Padding(
                    padding: EdgeInsets.all(context.echoSpacing.xs),
                    child: Wrap(
                      spacing: context.echoSpacing.xs,
                      runSpacing: context.echoSpacing.xs,
                      children: <Widget>[
                        for (final color in _presetColors)
                          _PresetColorButton(
                            color: color,
                            selected:
                                settings.seedColor.toARGB32() ==
                                color.toARGB32(),
                            onPressed: () {
                              if (color == settings.seedColor) return;
                              EchoHaptics.play(context, EchoHaptic.selection);
                              notifier.setSeedColor(color);
                            },
                          ),
                      ],
                    ),
                  ),
                  const EchoDivider(),
                  EchoSettingRow(
                    title: '精细调整',
                    value: _toHex(settings.seedColor),
                    trailing: _ColorSwatch(color: settings.seedColor, size: 28),
                    onPressed: () =>
                        _openColorPicker(context, ref, settings.seedColor),
                  ),
                  if (settings.seedColor != AppColorScheme.defaultSeedColor)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: EchoButton.ghost(
                        label: '恢复默认强调色',
                        onPressed: notifier.resetSeedColor,
                      ),
                    ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '配色方案',
                grouped: true,
                children: [
                  for (final entry in _paletteOptions)
                    _AppearanceChoiceRow(
                      title: entry.label,
                      description: entry.description,
                      selected: appearance.palette == entry.value,
                      onPressed: () {
                        if (appearance.palette == entry.value) return;
                        EchoHaptics.play(context, EchoHaptic.selection);
                        notifier.setPalette(entry.value);
                      },
                      preview: _PalettePreview(palette: entry.value),
                    ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              _AppearanceSelector(
                title: '圆角风格',
                options: _cornerOptions,
                value: appearance.cornerStyle,
                onSelected: notifier.setCornerStyle,
              ),
              SizedBox(height: context.echoSpacing.lg),
              _AppearanceSelector(
                title: '界面密度',
                options: _densityOptions,
                value: appearance.density,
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
                      value: appearance.textScale,
                      onCommitted: notifier.setTextScale,
                    ),
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              _AppearanceSelector(
                title: '歌曲行',
                options: _songRowOptions,
                value: appearance.songRowStyle,
                onSelected: notifier.setSongRowStyle,
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '恢复默认',
                description: '保留外观模式和强调色，重置其他选项。',
                children: <Widget>[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: EchoButton.secondary(
                      label: '恢复默认外观',
                      leadingIcon: AppIcons.refresh,
                      onPressed: appearance.isDefault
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

  Future<void> _openColorPicker(
    BuildContext context,
    WidgetRef ref,
    Color initialColor,
  ) async {
    final selected = await showEchoBottomSheet<Color>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => _ColorPickerSheet(initialColor: initialColor),
    );
    if (selected != null) {
      ref.read(themeSettingsProvider.notifier).setSeedColor(selected);
    }
  }
}

const List<Color> _presetColors = <Color>[
  AppColorScheme.defaultSeedColor,
  Color(0xFF3D7188),
  Color(0xFF6B6F9A),
  Color(0xFF8A633D),
  Color(0xFF8B4F53),
  Color(0xFF7A5576),
  Color(0xFF39796F),
  Color(0xFF626A72),
];

class _ColorPickerSheet extends StatefulWidget {
  const _ColorPickerSheet({required this.initialColor});

  final Color initialColor;

  @override
  State<_ColorPickerSheet> createState() => _ColorPickerSheetState();
}

class _ColorPickerSheetState extends State<_ColorPickerSheet> {
  late HSVColor _hsv;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initialColor);
  }

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();

    return EchoBottomSheet(
      title: '调整强调色',
      subtitle: '系统会在保存时校准对比度和色度。',
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Align(child: _ColorSwatch(color: color, size: 72)),
              SizedBox(height: context.echoSpacing.sm),
              Text(
                _toHex(color),
                textAlign: TextAlign.center,
                style: context.echoTypography.title.copyWith(
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              SizedBox(height: context.echoSpacing.lg),
              _ColorSliderLine(
                label: '色相',
                valueLabel: '${_hsv.hue.round()}°',
                value: _hsv.hue,
                min: 0,
                max: 360,
                activeColor: HSVColor.fromAHSV(
                  1,
                  _hsv.hue,
                  0.72,
                  0.78,
                ).toColor(),
                onChanged: (value) =>
                    setState(() => _hsv = _hsv.withHue(value)),
              ),
              _ColorSliderLine(
                label: '饱和度',
                valueLabel: '${(_hsv.saturation * 100).round()}%',
                value: _hsv.saturation,
                min: 0,
                max: 1,
                activeColor: color,
                onChanged: (value) =>
                    setState(() => _hsv = _hsv.withSaturation(value)),
              ),
              _ColorSliderLine(
                label: '明度',
                valueLabel: '${(_hsv.value * 100).round()}%',
                value: _hsv.value,
                min: 0,
                max: 1,
                activeColor: color,
                onChanged: (value) =>
                    setState(() => _hsv = _hsv.withValue(value)),
              ),
              SizedBox(height: context.echoSpacing.lg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: EchoButton.secondary(
                      label: '取消',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  SizedBox(width: context.echoSpacing.sm),
                  Expanded(
                    child: EchoButton.primary(
                      label: '应用',
                      onPressed: () => Navigator.of(context).pop(color),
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

class _ColorSliderLine extends StatelessWidget {
  const _ColorSliderLine({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.activeColor,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final Color activeColor;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: context.echoSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(child: Text(label, style: context.echoTypography.label)),
              Text(
                valueLabel,
                style: context.echoTypography.metadata.copyWith(
                  color: context.echoColors.muted,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          EchoSlider(
            value: value,
            min: min,
            max: max,
            activeColor: activeColor,
            thumbColor: activeColor,
            semanticLabel: label,
            semanticValue: valueLabel,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _PresetColorButton extends StatelessWidget {
  const _PresetColorButton({
    required this.color,
    required this.selected,
    required this.onPressed,
  });

  final Color color;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final hex = _toHex(color);
    return EchoPressable(
      semanticLabel: '强调色 $hex${selected ? '，已选择' : ''}',
      selected: selected,
      onPressed: onPressed,
      minimumSize: const Size.square(48),
      borderRadius: context.echoRadii.pill,
      // Shrink-wrap horizontally so the presets share one row inside the Wrap.
      child: Center(
        widthFactor: 1,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            _ColorSwatch(color: color, size: 36, selected: selected),
            if (selected)
              Icon(
                AppIcons.check,
                size: 18,
                color: EchoColors.readableOn(color),
              ),
          ],
        ),
      ),
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.size,
    this.selected = false,
  });

  final Color color;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected
              ? context.echoColors.ink
              : context.echoColors.controlBoundary,
          width: selected ? 3 : 1,
        ),
      ),
      child: SizedBox.square(dimension: size),
    );
  }
}

String _toHex(Color color) {
  final value = color
      .toARGB32()
      .toRadixString(16)
      .padLeft(8, '0')
      .toUpperCase();
  return '#${value.substring(2)}';
}

/// The three previews use the actual neutral and accent choices. A split
/// sample represents system mode and updates with either palette or accent.
class _ModePicker extends StatelessWidget {
  const _ModePicker({required this.settings, required this.onChanged});

  final ThemeSettings settings;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final light = AppColorScheme.lightColors(
      settings.seedColor,
      settings.appearance.palette,
    );
    final dark = AppColorScheme.darkColors(
      settings.seedColor,
      settings.appearance.palette,
    );
    final colors = context.echoColors;
    final spacing = context.echoSpacing;
    const modes = {
      ThemeMode.system: '跟随系统',
      ThemeMode.light: '浅色',
      ThemeMode.dark: '深色',
    };

    Widget choice(ThemeMode mode) {
      final selected = settings.mode == mode;
      return EchoPressable(
        semanticLabel: modes[mode],
        selected: selected,
        scaleOnPress: true,
        borderRadius: context.echoRadii.surface,
        onPressed: () {
          if (selected) return;
          EchoHaptics.play(context, EchoHaptic.selection);
          onChanged(mode);
        },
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
      return Column(
        children: [
          for (final mode in modes.keys)
            EchoChoiceRow(
              title: modes[mode]!,
              selected: settings.mode == mode,
              onPressed: () => onChanged(mode),
            ),
        ],
      );
    }
    return EchoCanvasGroup(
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
        colors.accent,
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

class _AppearanceOption<T> {
  const _AppearanceOption(this.value, this.label, this.description);

  final T value;
  final String label;
  final String description;
}

class _AppearanceSelector<T> extends StatelessWidget {
  const _AppearanceSelector({
    required this.title,
    required this.options,
    required this.value,
    this.note,
    required this.onSelected,
  });

  final String title;
  final List<_AppearanceOption<T>> options;
  final T value;
  final String? note;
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
      grouped: large,
      description: note,
      children: [
        if (large)
          for (final option in options)
            _AppearanceChoiceRow(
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

const _glassOptions = [
  _AppearanceOption(EchoGlassMode.adaptive, '自动调节', '自动平衡通透感与流畅度。'),
  _AppearanceOption(EchoGlassMode.light, '轻量模糊', '轻轻虚化背景，滑动更流畅。'),
  _AppearanceOption(EchoGlassMode.solid, '纯色', '关闭透明效果，让文字更清晰。'),
];

const _hapticOptions = [
  _AppearanceOption(EchoHapticLevel.off, '关闭', '操作时不振动。'),
  _AppearanceOption(EchoHapticLevel.soft, '轻柔', '只在切歌等关键操作时轻轻一振。'),
  _AppearanceOption(EchoHapticLevel.standard, '标准', '选择、切歌和拖动到位时轻振。'),
  _AppearanceOption(EchoHapticLevel.strong, '增强', '切歌和拖动的反馈更明显。'),
];

const List<_AppearanceOption<EchoPaletteId>> _paletteOptions =
    <_AppearanceOption<EchoPaletteId>>[
      _AppearanceOption(EchoPaletteId.neutral, '中性灰', '浅色用雾白，深色用墨灰'),
      _AppearanceOption(EchoPaletteId.warm, '暖砂', '偏暖的纸感底色，适合长时间浏览'),
      _AppearanceOption(EchoPaletteId.cool, '墨蓝', '偏蓝的冷色背景'),
      _AppearanceOption(EchoPaletteId.contrast, '高对比', '纯白与纯黑两端，文字对比最强'),
      _AppearanceOption(EchoPaletteId.amoled, '纯黑', '深色模式下使用纯黑背景，更省电也更沉浸'),
    ];

const List<_AppearanceOption<EchoCornerStyle>> _cornerOptions =
    <_AppearanceOption<EchoCornerStyle>>[
      _AppearanceOption(EchoCornerStyle.sharp, '硬朗', '接近直角，边界最明确'),
      _AppearanceOption(EchoCornerStyle.standard, '标准', '封面、控件与面板使用不同大小的圆角'),
      _AppearanceOption(EchoCornerStyle.soft, '柔和', '更大的圆角，界面更松弛'),
      _AppearanceOption(EchoCornerStyle.pill, '胶囊', '按钮、输入框与容器接近胶囊形'),
    ];

const List<_AppearanceOption<EchoDensity>> _densityOptions =
    <_AppearanceOption<EchoDensity>>[
      _AppearanceOption(EchoDensity.compact, '紧凑', '更小的留白与行高，一屏容纳更多内容'),
      _AppearanceOption(EchoDensity.standard, '标准', 'Echo 默认的间距节奏'),
      _AppearanceOption(EchoDensity.comfortable, '宽松', '更大的留白、行高与图标'),
    ];

const List<_AppearanceOption<EchoSongRowStyle>> _songRowOptions =
    <_AppearanceOption<EchoSongRowStyle>>[
      _AppearanceOption(EchoSongRowStyle.minimal, '精简', '隐藏封面，标题与歌手单行显示'),
      _AppearanceOption(EchoSongRowStyle.standard, '标准', '封面、歌手与时长'),
      _AppearanceOption(EchoSongRowStyle.detailed, '详细', '在标准之上追加专辑与音质信息'),
    ];

/// A single-choice row with an optional live preview next to the radio mark.
class _AppearanceChoiceRow extends StatelessWidget {
  const _AppearanceChoiceRow({
    required this.title,
    required this.description,
    required this.selected,
    required this.onPressed,
    this.preview,
  });

  final String title;
  final String description;
  final bool selected;
  final VoidCallback onPressed;
  final Widget? preview;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    return EchoSettingRow(
      title: title,
      description: description,
      selected: selected,
      highlightSelected: true,
      onPressed: onPressed,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (preview != null) ...<Widget>[
            preview!,
            SizedBox(width: context.echoSpacing.sm),
          ],
          Icon(
            selected ? AppIcons.radioSelected : AppIcons.radio,
            size: 22,
            color: selected ? colors.accent : colors.muted,
          ),
        ],
      ),
    );
  }
}

/// Canvas, raised, and ink chips for one neutral family.
class _PalettePreview extends StatelessWidget {
  const _PalettePreview({required this.palette});

  final EchoPaletteId palette;

  @override
  Widget build(BuildContext context) {
    final family = EchoNeutralPalette.forId(palette);
    final colors = Theme.of(context).brightness == Brightness.dark
        ? EchoColors.dark(palette: family)
        : EchoColors.light(palette: family);

    return SizedBox(
      width: 44,
      height: 24,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.canvas,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: colors.divider),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 5),
              child: SizedBox.square(
                dimension: 14,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.raised,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: SizedBox.square(
                dimension: 10,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.ink,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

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
