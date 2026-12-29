import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/network/connectivity_monitor.dart';
import '../../../data/models/audio_quality.dart';
import '../../../providers/audio_quality_provider.dart';
import '../widgets/echo_settings_components.dart';

class AudioQualityPage extends ConsumerWidget {
  const AudioQualityPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(audioQualitySettingsProvider);
    final networkType =
        ref.watch(currentNetworkTypeProvider).valueOrNull ?? NetworkType.none;
    final effectiveQuality = ref.watch(effectiveQualityProvider);
    final notifier = ref.read(audioQualitySettingsProvider.notifier);

    return EchoScaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: EchoPageList(
            header: EchoTopBar.back(context: context, title: '音质设置'),
            padding: EdgeInsets.fromLTRB(
              context.echoPageHorizontalPadding,
              context.echoSpacing.sm,
              context.echoPageHorizontalPadding,
              context.echoSpacing.xxl + context.echoShellBottomObstruction,
            ),
            children: <Widget>[
              EchoSurface(
                level: EchoSurfaceLevel.surface,
                padding: EdgeInsets.all(context.echoSpacing.md),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final stackStatus =
                        constraints.maxWidth < 340 ||
                        MediaQuery.textScalerOf(context).scale(1) > 1.35;
                    final networkStatus = _StatusLine(
                      icon: _networkIcon(networkType),
                      label: '当前网络',
                      value: _networkName(networkType),
                    );
                    final qualityStatus = _StatusLine(
                      icon: AppIcons.quality,
                      label: '生效音质',
                      value: effectiveQuality.displayName,
                    );
                    if (stackStatus) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          networkStatus,
                          SizedBox(height: context.echoSpacing.xs),
                          qualityStatus,
                        ],
                      );
                    }
                    return Row(
                      children: <Widget>[
                        Expanded(child: networkStatus),
                        SizedBox(width: context.echoSpacing.sm),
                        Expanded(child: qualityStatus),
                      ],
                    );
                  },
                ),
              ),
              SizedBox(height: context.echoSpacing.xl),
              EchoSettingsSection(
                title: '网络策略',
                description: '在 Wi-Fi 与移动数据之间自动使用不同码率。',
                children: <Widget>[
                  EchoToggleSettingRow(
                    icon: AppIcons.route,
                    title: '按网络自动切换',
                    description: settings.autoSwitch
                        ? 'Wi-Fi 与移动数据分别保存音质。'
                        : '所有网络都使用同一音质。',
                    value: settings.autoSwitch,
                    onChanged: notifier.setAutoSwitch,
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.xl),
              _QualitySlider(
                title: settings.autoSwitch ? 'Wi-Fi 音质' : '全局音质',
                value: settings.wifiQuality,
                onChanged: notifier.setWifiQuality,
              ),
              if (settings.autoSwitch) ...<Widget>[
                SizedBox(height: context.echoSpacing.xl),
                _QualitySlider(
                  title: '移动数据音质',
                  value: settings.mobileQuality,
                  onChanged: notifier.setMobileQuality,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QualitySlider extends StatelessWidget {
  const _QualitySlider({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final AudioQualityLevel value;
  final ValueChanged<AudioQualityLevel> onChanged;

  static const _options = [
    (AudioQualityLevel.dataSaver, '省流'),
    (AudioQualityLevel.standard, '标准'),
    (AudioQualityLevel.high, '高品质'),
    (AudioQualityLevel.original, '原始'),
  ];

  @override
  Widget build(BuildContext context) {
    final rate = value.maxBitRate;
    final description = _qualityDescription(value);
    return EchoSettingsSection(
      title: title,
      children: [
        EchoSegments(
          labels: [for (final (_, label) in _options) label],
          semanticLabels: [
            for (final (quality, _) in _options)
              '$title，${quality.displayName}',
          ],
          selected: _options.indexWhere((option) => option.$1 == value),
          onSelected: (index) {
            EchoHaptics.play(context, EchoHaptic.selection);
            onChanged(_options[index].$1);
          },
        ),
        SizedBox(height: context.echoSpacing.xs),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: context.echoSpacing.xs),
          child: Text(
            rate == null ? description : '$rate kbps · $description',
            style: context.echoTypography.metadata,
          ),
        ),
      ],
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label，$value',
      child: ExcludeSemantics(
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
                    label,
                    style: context.echoTypography.metadata.copyWith(
                      color: context.echoColors.muted,
                    ),
                  ),
                  SizedBox(height: context.echoSpacing.xxs),
                  Text(value, style: context.echoTypography.title),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _networkIcon(NetworkType type) => switch (type) {
  NetworkType.wifi => AppIcons.wifi,
  NetworkType.mobile => AppIcons.signal,
  NetworkType.none => AppIcons.wifiOff,
};

String _networkName(NetworkType type) => switch (type) {
  NetworkType.wifi => 'Wi-Fi',
  NetworkType.mobile => '移动数据',
  NetworkType.none => '无网络',
};

String _qualityDescription(AudioQualityLevel quality) => switch (quality) {
  AudioQualityLevel.original => '不限制码率，直接播放服务器原始文件',
  AudioQualityLevel.high => '高保真听感，适合稳定网络',
  AudioQualityLevel.standard => '兼顾听感、启动速度与流量',
  AudioQualityLevel.dataSaver => '减少流量消耗，适合信号波动时使用',
};
