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
                description: '跟随设备，或固定使用浅色与深色界面。',
                children: <Widget>[
                  EchoChoiceRow(
                    title: '跟随系统',
                    description: '自动匹配设备的外观设置',
                    selected: settings.mode == ThemeMode.system,
                    onPressed: () => notifier.setThemeMode(ThemeMode.system),
                    icon: AppIcons.settings,
                  ),
                  EchoChoiceRow(
                    title: '浅色',
                    description: '使用明亮、中性的试听空间',
                    selected: settings.mode == ThemeMode.light,
                    onPressed: () => notifier.setThemeMode(ThemeMode.light),
                    icon: AppIcons.image,
                  ),
                  EchoChoiceRow(
                    title: '深色',
                    description: '使用低亮度的夜间试听空间',
                    selected: settings.mode == ThemeMode.dark,
                    onPressed: () => notifier.setThemeMode(ThemeMode.dark),
                    icon: AppIcons.album,
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.xl),
              EchoSettingsSection(
                title: '强调色',
                description: '只用于主要操作、当前选择与键盘焦点。专辑颜色不会扩散到普通页面。',
                children: <Widget>[
                  EchoSurface(
                    level: EchoSurfaceLevel.raised,
                    borderColor: context.echoColors.controlBoundary,
                    padding: EdgeInsets.all(context.echoSpacing.md),
                    child: Row(
                      children: <Widget>[
                        _ColorSwatch(color: settings.seedColor, size: 48),
                        SizedBox(width: context.echoSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '当前强调色',
                                style: context.echoTypography.label,
                              ),
                              SizedBox(height: context.echoSpacing.xxs),
                              Text(
                                _toHex(settings.seedColor),
                                style: context.echoTypography.body.copyWith(
                                  color: context.echoColors.muted,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: context.echoSpacing.md),
                  Wrap(
                    spacing: context.echoSpacing.xs,
                    runSpacing: context.echoSpacing.xs,
                    children: <Widget>[
                      for (final color in _presetColors)
                        _PresetColorButton(
                          color: color,
                          selected:
                              settings.seedColor.toARGB32() == color.toARGB32(),
                          onPressed: () => notifier.setSeedColor(color),
                        ),
                    ],
                  ),
                  SizedBox(height: context.echoSpacing.md),
                  Wrap(
                    spacing: context.echoSpacing.sm,
                    runSpacing: context.echoSpacing.sm,
                    children: <Widget>[
                      EchoButton.primary(
                        label: '精细调整',
                        leadingIcon: AppIcons.palette,
                        onPressed: () =>
                            _openColorPicker(context, ref, settings.seedColor),
                      ),
                      EchoButton.secondary(
                        label: '恢复 Echo Moss',
                        onPressed: notifier.resetSeedColor,
                      ),
                    ],
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.xl),
              EchoSettingsSection(
                title: '配色方案',
                description: '决定页面底色、表面与文字的中性色。强调色与状态色保持不变。',
                children: <Widget>[
                  for (final entry in _paletteOptions)
                    _AppearanceChoiceRow(
                      title: entry.label,
                      description: entry.description,
                      selected: appearance.palette == entry.value,
                      onPressed: () => notifier.setPalette(entry.value),
                      preview: _PalettePreview(palette: entry.value),
                    ),
                ],
              ),
              SizedBox(height: context.echoSpacing.xl),
              EchoSettingsSection(
                title: '圆角风格',
                description: '作用于按钮、输入框、弹层与卡片容器。',
                children: <Widget>[
                  for (final entry in _cornerOptions)
                    _AppearanceChoiceRow(
                      title: entry.label,
                      description: entry.description,
                      selected: appearance.cornerStyle == entry.value,
                      onPressed: () => notifier.setCornerStyle(entry.value),
                      preview: _RadiusPreview(style: entry.value),
                    ),
                ],
              ),
              SizedBox(height: context.echoSpacing.xl),
              EchoSettingsSection(
                title: '界面密度',
                description: '调整留白与列表行高。触控目标始终不小于 48dp。',
                children: <Widget>[
                  for (final entry in _densityOptions)
                    _AppearanceChoiceRow(
                      title: entry.label,
                      description: entry.description,
                      selected: appearance.density == entry.value,
                      onPressed: () => notifier.setDensity(entry.value),
                    ),
                ],
              ),
              SizedBox(height: context.echoSpacing.xl),
              EchoSettingsSection(
                title: '文字大小',
                description: '在系统字体缩放之外再乘一个系数，范围 85%–130%。',
                children: <Widget>[
                  _TextScaleSetting(
                    value: appearance.textScale,
                    onCommitted: notifier.setTextScale,
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.xl),
              EchoSettingsSection(
                title: '歌曲行',
                description: '决定列表里每首歌曲携带的信息量。',
                children: <Widget>[
                  for (final entry in _songRowOptions)
                    _AppearanceChoiceRow(
                      title: entry.label,
                      description: entry.description,
                      selected: appearance.songRowStyle == entry.value,
                      onPressed: () => notifier.setSongRowStyle(entry.value),
                    ),
                ],
              ),
              SizedBox(height: context.echoSpacing.xl),
              EchoSettingsSection(
                title: '恢复默认',
                description: '把圆角、密度、配色方案、文字大小与歌曲行恢复到出厂外观。外观模式与强调色保持不变。',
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

class _AppearanceOption<T> {
  const _AppearanceOption(this.value, this.label, this.description);

  final T value;
  final String label;
  final String description;
}

const List<_AppearanceOption<EchoPaletteId>> _paletteOptions =
    <_AppearanceOption<EchoPaletteId>>[
      _AppearanceOption(
        EchoPaletteId.neutral,
        '中性灰',
        'Echo 默认的冷中性壳层',
      ),
      _AppearanceOption(
        EchoPaletteId.warm,
        '暖砂',
        '偏暖的纸感底色，适合长时间浏览',
      ),
      _AppearanceOption(EchoPaletteId.cool, '墨蓝', '带一点蓝的冷色壳层'),
      _AppearanceOption(
        EchoPaletteId.contrast,
        '高对比',
        '纯白与纯黑两端，文字对比最强',
      ),
      _AppearanceOption(
        EchoPaletteId.amoled,
        '纯黑',
        '深色模式下使用纯黑背景，更省电也更沉浸',
      ),
    ];

const List<_AppearanceOption<EchoCornerStyle>> _cornerOptions =
    <_AppearanceOption<EchoCornerStyle>>[
      _AppearanceOption(EchoCornerStyle.sharp, '硬朗', '接近直角，边界最明确'),
      _AppearanceOption(
        EchoCornerStyle.standard,
        '标准',
        'Echo 默认的 4 / 12 / 16 / 24dp 圆角',
      ),
      _AppearanceOption(EchoCornerStyle.soft, '柔和', '更大的圆角，界面更松弛'),
      _AppearanceOption(
        EchoCornerStyle.pill,
        '胶囊',
        '按钮、输入框与容器接近胶囊形',
      ),
    ];

const List<_AppearanceOption<EchoDensity>> _densityOptions =
    <_AppearanceOption<EchoDensity>>[
      _AppearanceOption(
        EchoDensity.compact,
        '紧凑',
        '更小的留白与行高，一屏容纳更多内容',
      ),
      _AppearanceOption(EchoDensity.standard, '标准', 'Echo 默认的间距节奏'),
      _AppearanceOption(
        EchoDensity.comfortable,
        '宽松',
        '更大的留白、行高与图标',
      ),
    ];

const List<_AppearanceOption<EchoSongRowStyle>> _songRowOptions =
    <_AppearanceOption<EchoSongRowStyle>>[
      _AppearanceOption(
        EchoSongRowStyle.minimal,
        '精简',
        '隐藏封面，标题与歌手单行显示',
      ),
      _AppearanceOption(EchoSongRowStyle.standard, '标准', '封面、歌手与时长'),
      _AppearanceOption(
        EchoSongRowStyle.detailed,
        '详细',
        '在标准之上追加专辑与音质信息',
      ),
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

/// One control-shaped chip showing the selected corner language.
class _RadiusPreview extends StatelessWidget {
  const _RadiusPreview({required this.style});

  final EchoCornerStyle style;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 24,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.echoColors.raised,
          borderRadius: EchoRadii.forStyle(style).control,
          border: Border.all(color: context.echoColors.controlBoundary),
        ),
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
