import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../providers/api_provider.dart';
import 'echo_settings_components.dart';

class AutoFallbackSettingRow extends ConsumerWidget {
  const AutoFallbackSettingRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => EchoToggleSettingRow(
    icon: AppIcons.route,
    title: '线路自动回退',
    description: '手动线路不可用时，自动切换到其他可用线路。',
    value: ref.watch(autoFallbackProvider),
    onChanged: ref.read(autoFallbackProvider.notifier).setEnabled,
  );
}
