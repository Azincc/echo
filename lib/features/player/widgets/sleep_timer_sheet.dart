import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../providers/player_provider.dart';

Future<void> showSleepTimerSheet({
  required BuildContext context,
  required EchoMediaVisuals visuals,
}) => showEchoBottomSheet<void>(
  context: context,
  diagnosticName: 'sleep_timer',
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (context) => EchoMediaColorScope(
    visuals: visuals,
    role: EchoMediaSurfaceRole.panel,
    child: const _SleepTimerSheet(),
  ),
);

class _SleepTimerSheet extends ConsumerStatefulWidget {
  const _SleepTimerSheet();

  @override
  ConsumerState<_SleepTimerSheet> createState() => _SleepTimerSheetState();
}

class _SleepTimerSheetState extends ConsumerState<_SleepTimerSheet> {
  final _minutes = TextEditingController();

  @override
  void dispose() {
    _minutes.dispose();
    super.dispose();
  }

  void _start(int minutes) {
    ref.read(playerProvider.notifier).setSleepTimer(Duration(minutes: minutes));
    Navigator.pop(context);
  }

  int? _customMinutes(String text) {
    final minutes = int.tryParse(text);
    return minutes != null && minutes >= 1 && minutes <= 180 ? minutes : null;
  }

  @override
  Widget build(BuildContext context) {
    final timer = ref.watch(sleepTimerProvider);
    final player = ref.read(playerProvider.notifier);
    final spacing = context.echoSpacing;
    final minutes = _customMinutes(_minutes.text);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: EchoBottomSheet(
        title: '睡眠定时器',
        constrainToAvailableHeight: true,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: spacing.xs,
                runSpacing: spacing.xs,
                children: [
                  for (final minutes in [15, 30, 45, 60])
                    EchoButton.secondary(
                      label: '$minutes 分钟',
                      onPressed: () => _start(minutes),
                    ),
                ],
              ),
              SizedBox(height: spacing.md),
              EchoTextField(
                label: '自定义时长（分钟）',
                hintText: '1–180',
                controller: _minutes,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                autovalidateMode: AutovalidateMode.onUserInteraction,
                validator: (text) {
                  if (text == null || text.isEmpty) return null;
                  return _customMinutes(text) == null
                      ? '请输入 1 到 180 之间的分钟数'
                      : null;
                },
                onChanged: (_) => setState(() {}),
                onSubmitted: (text) {
                  final value = _customMinutes(text);
                  if (value != null) _start(value);
                },
                trailing: EchoButton.ghost(
                  label: '开始',
                  semanticLabel: '开始自定义定时',
                  onPressed: minutes == null ? null : () => _start(minutes),
                ),
              ),
              SizedBox(height: spacing.xs),
              EchoActionRow(
                icon: AppIcons.music,
                title: '本曲结束时',
                selected: timer.endOfTrack,
                onPressed: () {
                  player.setSleepTimerEndOfTrack();
                  Navigator.pop(context);
                },
              ),
              if (timer.isActive) ...[
                const EchoDivider(),
                if (timer.deadlineAt != null)
                  EchoActionRow(
                    icon: AppIcons.add,
                    title: '延长 15 分钟',
                    onPressed: () {
                      player.extendSleepTimer();
                      Navigator.pop(context);
                    },
                  ),
                EchoActionRow(
                  icon: AppIcons.close,
                  title: '取消定时',
                  onPressed: () {
                    player.cancelSleepTimer();
                    Navigator.pop(context);
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class SleepTimerPlayerStatus extends ConsumerWidget {
  const SleepTimerPlayerStatus({
    super.key,
    required this.inactive,
    required this.onPressed,
  });

  final Widget inactive;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    if (!timer.isActive) return inactive;
    return Center(
      child: _TimerChip(deadline: timer.deadlineAt, onPressed: onPressed),
    );
  }
}

class _TimerChip extends StatefulWidget {
  const _TimerChip({required this.deadline, required this.onPressed});

  final DateTime? deadline;
  final VoidCallback onPressed;

  @override
  State<_TimerChip> createState() => _TimerChipState();
}

class _TimerChipState extends State<_TimerChip> {
  Timer? _tick;

  void _syncTicker() {
    _tick?.cancel();
    if (widget.deadline != null) {
      _tick = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(_TimerChip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.deadline != widget.deadline) _syncTicker();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final deadline = widget.deadline;
    String label = '本曲后暂停';
    String spoken = label;
    if (deadline != null) {
      final ms = deadline.difference(DateTime.now()).inMilliseconds;
      final seconds = ms > 0 ? (ms + 999) ~/ 1000 : 0;
      final minutes = seconds ~/ 60;
      final remainder = seconds % 60;
      label = '$minutes:${remainder.toString().padLeft(2, '0')}';
      spoken = seconds == 0 ? '即将暂停' : '剩余 $minutes 分 $remainder 秒';
    }
    final colors = context.echoColors;
    return EchoPressable(
      semanticLabel: '睡眠定时器，$spoken，调整定时',
      onPressed: widget.onPressed,
      borderRadius: context.echoRadii.pill,
      feedbackAlignment: Alignment.center,
      decoration: BoxDecoration(color: colors.raised),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight:
              context.echoInteraction.minimumTouchTarget -
              2 * context.echoSpacing.xxs,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: context.echoSpacing.sm),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.timer, size: 18, color: colors.ink),
              SizedBox(width: context.echoSpacing.xs),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.echoTypography.label.copyWith(
                    color: colors.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
