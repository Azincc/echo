import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../providers/home_layout_provider.dart';
import '../../settings/widgets/echo_settings_components.dart';

class HomeLayoutEditorPage extends ConsumerWidget {
  const HomeLayoutEditorPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(homeLayoutProvider);
    final editor = ref.read(homeLayoutProvider.notifier);
    final rows = layout.editableSections;
    final spacing = context.echoSpacing;

    return EchoScaffold(
      topBar: EchoTopBar.back(context: context, title: '调整首页'),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ReorderableListView.builder(
              padding: EdgeInsets.fromLTRB(
                spacing.md,
                spacing.sm,
                spacing.md,
                spacing.xl + context.echoShellBottomObstruction,
              ),
              header: Padding(
                padding: EdgeInsets.only(bottom: spacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    EchoToggleSettingRow(
                      icon: AppIcons.library,
                      title: '将「我的」合并到首页',
                      description: '聆听统计、下载、收藏和曲库入口可与其他栏目一起排列。',
                      value: layout.libraryMerged,
                      onChanged: editor.setLibraryMerged,
                    ),
                    SizedBox(height: spacing.md),
                    const EchoSectionHeader(
                      title: '首页栏目',
                      description: '点栏目名可显示或隐藏，拖动手柄或点箭头可调整顺序。',
                    ),
                  ],
                ),
              ),
              footer: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: EdgeInsets.only(top: spacing.lg),
                  child: EchoButton.ghost(
                    label: '恢复默认布局',
                    leadingIcon: AppIcons.refresh,
                    onPressed: editor.reset,
                  ),
                ),
              ),
              itemCount: rows.length,
              buildDefaultDragHandles: false,
              proxyDecorator: (child, index, animation) => EchoSurface(
                level: EchoSurfaceLevel.raised,
                child: child,
              ),
              onReorder: (from, to) {
                editor.move(rows[from], to > from ? to - 1 : to);
              },
              itemBuilder: (context, index) {
                final section = rows[index];
                final visible = !layout.hidden.contains(section);
                return _HomeSectionRow(
                  key: ValueKey(section),
                  section: section,
                  index: index,
                  visible: visible,
                  onToggle: () => editor.setVisible(section, !visible),
                  onUp: index > 0
                      ? () => editor.move(section, index - 1)
                      : null,
                  onDown: index + 1 < rows.length
                      ? () => editor.move(section, index + 1)
                      : null,
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeSectionRow extends StatelessWidget {
  const _HomeSectionRow({
    super.key,
    required this.section,
    required this.index,
    required this.visible,
    required this.onToggle,
    required this.onUp,
    required this.onDown,
  });

  final HomeSection section;
  final int index;
  final bool visible;
  final VoidCallback onToggle;
  final VoidCallback? onUp;
  final VoidCallback? onDown;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final label = section.label;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(vertical: context.echoSpacing.xs),
          child: Row(
            children: [
              ExcludeSemantics(
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: ReorderableDragStartListener(
                    index: index,
                    child: SizedBox.square(
                      dimension: context.echoInteraction.minimumTouchTarget,
                      child: Icon(
                        AppIcons.dragHandle,
                        color: colors.muted,
                        size: 20,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: EchoPressable(
                  semanticLabel: label,
                  toggled: visible,
                  onPressed: onToggle,
                  child: Row(
                    children: [
                      Icon(
                        visible ? AppIcons.checkCircle : AppIcons.radio,
                        color: visible ? colors.accent : colors.muted,
                        size: 20,
                      ),
                      SizedBox(width: context.echoSpacing.xs),
                      Expanded(
                        child: Text(label, style: context.echoTypography.title),
                      ),
                    ],
                  ),
                ),
              ),
              EchoIconButton(
                icon: AppIcons.chevronUp,
                label: '上移$label',
                onPressed: onUp,
              ),
              EchoIconButton(
                icon: AppIcons.chevronDown,
                label: '下移$label',
                onPressed: onDown,
              ),
            ],
          ),
        ),
        const EchoDivider(),
      ],
    );
  }
}
