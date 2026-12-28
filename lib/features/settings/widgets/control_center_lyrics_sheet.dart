import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../providers/control_center_lyrics_settings_provider.dart';
import 'echo_settings_components.dart';

extension _LanguageLabel on ControlCenterLyricsLanguage {
  String get label => switch (this) {
    ControlCenterLyricsLanguage.original => '仅原文',
    ControlCenterLyricsLanguage.translation => '优先译文',
    ControlCenterLyricsLanguage.originalFirst => '双语 · 原文优先',
    ControlCenterLyricsLanguage.translationFirst => '双语 · 译文优先',
  };

  String? get description => switch (this) {
    ControlCenterLyricsLanguage.original => null,
    ControlCenterLyricsLanguage.translation => '没有译文时显示原文',
    ControlCenterLyricsLanguage.originalFirst => '标题显示原文，副标题显示译文',
    ControlCenterLyricsLanguage.translationFirst => '标题显示译文，副标题显示原文',
  };
}

class ControlCenterLyricsSheet extends ConsumerWidget {
  const ControlCenterLyricsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(controlCenterLyricsSettingsProvider);
    final notifier = ref.read(controlCenterLyricsSettingsProvider.notifier);
    const step = ControlCenterLyricsSettings.leadStepMs;
    final lead = settings.leadMs;
    final spacing = context.echoSpacing;

    return EchoBottomSheet(
      title: '控制中心歌词',
      constrainToAvailableHeight: true,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            EchoToggleSettingRow(
              icon: AppIcons.lyrics,
              title: '显示同步歌词',
              description: '在控制中心和锁屏上逐句显示歌词。部分蓝牙屏和车机可能无法同步更新。',
              value: settings.enabled,
              onChanged: (value) => notifier.update(enabled: value),
            ),
            if (settings.enabled) ...[
              SizedBox(height: spacing.sm),
              EchoSettingRow(
                title: '歌词语言',
                value: settings.language.label,
                description: settings.language.isBilingual
                    ? '没有译文时，标题显示原文，副标题显示歌名和歌手'
                    : settings.language.description,
                onPressed: () async {
                  final selected = await _selectLanguage(
                    context,
                    settings.language,
                  );
                  if (selected != null && context.mounted) {
                    await notifier.update(language: selected);
                  }
                },
              ),
              if (!settings.language.isBilingual) ...[
                EchoChoiceRow(
                  title: '在标题显示歌词',
                  description: '副标题显示歌名和歌手，适合只显示一行的蓝牙屏',
                  selected: !settings.useSubtitle,
                  onPressed: () => notifier.update(useSubtitle: false),
                ),
                EchoChoiceRow(
                  title: '在副标题显示歌词',
                  description: '保留歌名，用歌词替换歌手',
                  selected: settings.useSubtitle,
                  onPressed: () => notifier.update(useSubtitle: true),
                ),
              ],
              SizedBox(height: spacing.md),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('歌词提前量', style: context.echoTypography.label),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EchoIconButton(
                        icon: AppIcons.removeCircle,
                        label: '减少 0.5 秒',
                        onPressed: lead > 0
                            ? () => notifier.update(leadMs: lead - step)
                            : null,
                      ),
                      Flexible(
                        child: Text(
                          '${(lead / 1000).toStringAsFixed(1)} 秒',
                          style: context.echoTypography.label,
                        ),
                      ),
                      EchoIconButton(
                        icon: AppIcons.addCircle,
                        label: '增加 0.5 秒',
                        onPressed: lead < ControlCenterLyricsSettings.maxLeadMs
                            ? () => notifier.update(leadMs: lead + step)
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
              Text(
                '蓝牙屏显示滞后时，可将歌词最多提前 5 秒。应用内歌词时间不变。',
                style: context.echoTypography.metadata.copyWith(
                  color: context.echoColors.muted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<ControlCenterLyricsLanguage?> _selectLanguage(
    BuildContext context,
    ControlCenterLyricsLanguage current,
  ) {
    return showEchoBottomSheet<ControlCenterLyricsLanguage>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '歌词语言',
        compactHeader: true,
        constrainToAvailableHeight: true,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final language in ControlCenterLyricsLanguage.values)
                EchoChoiceRow(
                  title: language.label,
                  description: language.description,
                  selected: current == language,
                  onPressed: () => Navigator.of(sheetContext).pop(language),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
