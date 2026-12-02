import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../providers/replay_gain_provider.dart';
import 'echo_settings_components.dart';

extension ReplayGainModeLabel on ReplayGainMode {
  String get label => switch (this) {
    ReplayGainMode.off => '关闭',
    ReplayGainMode.smart => '智能（推荐）',
    ReplayGainMode.track => '曲目模式',
    ReplayGainMode.album => '专辑模式',
  };
}

class ReplayGainSheet extends ConsumerWidget {
  const ReplayGainSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(replayGainSettingsProvider);
    final notifier = ref.read(replayGainSettingsProvider.notifier);
    return EchoBottomSheet(
      title: '音量均衡（ReplayGain）',
      constrainToAvailableHeight: true,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final mode in ReplayGainMode.values)
              EchoChoiceRow(
                title: mode.label,
                description: switch (mode) {
                  ReplayGainMode.off => '按录音原有音量播放',
                  ReplayGainMode.smart => '顺序听专辑时保留曲间强弱，混排时逐曲均衡',
                  ReplayGainMode.track => '优先使用曲目增益，减小切歌时的音量差',
                  ReplayGainMode.album => '优先使用专辑增益，保留同一张专辑的强弱变化',
                },
                selected: settings.mode == mode,
                onPressed: () => notifier.update(mode: mode),
              ),
            if (settings.mode != ReplayGainMode.off) ...[
              SizedBox(height: context.echoSpacing.md),
              _GainSlider(
                label: '预放大偏移',
                value: settings.preAmpDb,
                min: ReplayGainSettings.minPreAmpDb,
                max: ReplayGainSettings.maxPreAmpDb,
                onChanged: (db) => notifier.update(preAmpDb: db),
              ),
              _GainSlider(
                label: '无标签曲目增益',
                value: settings.untaggedGainDb,
                min: ReplayGainSettings.minUntaggedGainDb,
                max: ReplayGainSettings.maxUntaggedGainDb,
                onChanged: (db) => notifier.update(untaggedGainDb: db),
              ),
              EchoToggleSettingRow(
                icon: AppIcons.shield,
                title: '防削波',
                description: '根据峰值标签限制音量，避免失真',
                value: settings.peakProtection,
                onChanged: (value) => notifier.update(peakProtection: value),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GainSlider extends StatelessWidget {
  const _GainSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final formatted = '${value > 0 ? '+' : ''}$value dB';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: context.echoTypography.label)),
            Text(formatted, style: context.echoTypography.metadata),
          ],
        ),
        EchoSlider(
          semanticLabel: label,
          semanticValue: formatted,
          min: min.toDouble(),
          max: max.toDouble(),
          value: value.toDouble(),
          onChanged: (next) => onChanged(next.round()),
        ),
      ],
    );
  }
}
