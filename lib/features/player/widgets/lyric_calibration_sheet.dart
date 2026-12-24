import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../providers/lyric_calibration_provider.dart';

Future<void> showLyricCalibrationSheet({
  required BuildContext context,
  required String timingKey,
  required EchoMediaVisuals visuals,
}) => showEchoBottomSheet<void>(
  context: context,
  diagnosticName: 'lyric_calibration',
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => EchoMediaColorScope(
    visuals: visuals,
    role: EchoMediaSurfaceRole.panel,
    child: _CalibrationSheet(timingKey: timingKey),
  ),
);

class _CalibrationSheet extends ConsumerWidget {
  const _CalibrationSheet({required this.timingKey});
  final String timingKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(currentLyricCalibrationKeyProvider) == timingKey;
    final timing = ref.watch(lyricCalibrationProvider(timingKey));
    final ms = timing.asData?.value;
    final enabled = active && ms != null;
    final spacing = context.echoSpacing;
    Future<void> adjust([int? delta]) async {
      if (ref.read(currentLyricCalibrationKeyProvider) != timingKey) return;
      final controller = ref.read(lyricCalibrationProvider(timingKey).notifier);
      if (!await controller.adjust(deltaMs: delta)) {
        ToastNotifier.show('未能保存歌词校准', kind: EchoMessageKind.error);
      }
    }

    return EchoBottomSheet(
      title: '歌词时间校准',
      compactHeader: true,
      constrainToAvailableHeight: true,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!active)
              const Text('曲目或歌词已更换，请重新打开校准。')
            else if (timing.hasError)
              EchoButton.ghost(
                label: '读取失败，重试',
                onPressed: () =>
                    ref.invalidate(lyricCalibrationProvider(timingKey)),
              )
            else ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  ms == null
                      ? '正在读取…'
                      : ms == 0
                      ? '原始时间'
                      : '${ms < 0 ? '提前' : '延后'} ${(ms.abs() / 1000).toStringAsFixed(1)} 秒',
                  style: context.echoTypography.headline,
                ),
              ),
              SizedBox(height: spacing.sm),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: spacing.sm,
                runSpacing: spacing.xs,
                children: [
                  EchoButton.secondary(
                    label: '提前 0.5 秒',
                    onPressed: enabled ? () => adjust(-500) : null,
                  ),
                  EchoButton.secondary(
                    label: '延后 0.5 秒',
                    onPressed: enabled ? () => adjust(500) : null,
                  ),
                ],
              ),
              EchoButton.ghost(
                label: '恢复默认',
                onPressed: enabled && ms != 0 ? () => adjust() : null,
              ),
              Text(
                '只调整这首歌的歌词，在本机自动保存。',
                style: context.echoTypography.label.copyWith(
                  color: context.echoColors.muted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
