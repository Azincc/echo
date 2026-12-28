import 'package:flutter/material.dart';

import '../../../core/design/echo_design.dart';
import '../../../providers/home_layout_provider.dart';
import '../../settings/widgets/echo_settings_components.dart';

/// Edits are local until Done. In particular, trying the merged layout must not
/// remove the library navigation destination underneath the editor.
class HomeInlineEditor extends StatefulWidget {
  const HomeInlineEditor({
    super.key,
    required this.initial,
    required this.preview,
    required this.onCancel,
    required this.onDone,
  });

  final HomeLayout initial;
  final Widget Function(HomeLayout, HomeSection, HomeDisplay) preview;
  final VoidCallback onCancel;
  final ValueChanged<HomeLayout> onDone;

  @override
  State<HomeInlineEditor> createState() => _HomeInlineEditorState();
}

class _HomeInlineEditorState extends State<HomeInlineEditor> {
  late HomeLayout _draft = widget.initial;
  final _expanded = <HomeSection>{};
  int _revealedPreviews = 1;
  bool _revealingScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.echoReduceMotion) {
      _revealedPreviews = _draft.editableSections.length;
    } else {
      _scheduleNextPreview();
    }
  }

  void _scheduleNextPreview() {
    final total = _draft.editableSections.length;
    if (_revealingScheduled || _revealedPreviews >= total) return;
    _revealingScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealingScheduled = false;
      if (!mounted) return;
      final currentTotal = _draft.editableSections.length;
      if (_revealedPreviews < currentTotal) {
        setState(() => _revealedPreviews++);
        _scheduleNextPreview();
      }
    });
  }

  void _change(HomeLayout next) {
    setState(() => _draft = next);
    _scheduleNextPreview();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _draft.editableSections;
    final gap = context.echoSpacing;
    final inset = context.echoPageHorizontalPadding;
    return EchoScaffold(
      topBar: EchoTopBar(
        title: '编辑首页',
        leading: EchoIconButton(
          icon: AppIcons.close,
          label: '取消编辑',
          onPressed: widget.onCancel,
        ),
        actions: [
          EchoButton.ghost(
            pill: true,
            label: '完成',
            onPressed: () => widget.onDone(_draft),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1400),
          child: EchoScrollBody(
            builder: (context, view) => ReorderableListView.builder(
              cacheExtent: 120,
              padding: EdgeInsets.fromLTRB(
                inset,
                view.top,
                inset,
                gap.xxl + context.echoShellBottomObstruction,
              ),
              header: Padding(
                padding: EdgeInsets.only(bottom: gap.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '拖动左侧手柄排序，点栏目名调整样式和数量。',
                      style: context.echoTypography.metadata,
                    ),
                    EchoToggleSettingRow(
                      icon: AppIcons.library,
                      title: '将「我的」合并到首页',
                      value: _draft.libraryMerged,
                      onChanged: (value) =>
                          _change(_draft.withLibraryMerged(value)),
                    ),
                  ],
                ),
              ),
              footer: Center(
                child: EchoButton.ghost(
                  label: '恢复默认布局',
                  leadingIcon: AppIcons.refresh,
                  onPressed: () => setState(() {
                    _expanded.clear();
                    _draft = HomeLayout.defaults;
                  }),
                ),
              ),
              buildDefaultDragHandles: false,
              proxyDecorator: (child, _, _) =>
                  EchoSurface(level: EchoSurfaceLevel.raised, child: child),
              onReorderStart: (_) =>
                  EchoHaptics.play(context, EchoHaptic.pickup),
              onReorder: (from, to) {
                final target = to > from ? to - 1 : to;
                if (from == target) return;
                EchoHaptics.play(context, EchoHaptic.detent);
                _change(_draft.move(rows[from], target));
              },
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final section = rows[index];
                final feed = _draft.feedFor(section);
                final visible = !_draft.hidden.contains(section);
                final expanded = _expanded.contains(section);
                return Padding(
                  key: ValueKey(section),
                  padding: EdgeInsets.only(bottom: gap.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionBar(section, index, feed, visible, expanded),
                      if (visible && feed != null) ...[
                        if (expanded)
                          HomeDisplayChoices(
                            layout: _draft,
                            section: section,
                            onChanged: _change,
                          ),
                        SizedBox(height: gap.xs),
                        if (expanded || index < _revealedPreviews)
                          _preview(section, feed, expanded)
                        else
                          const SizedBox(height: 112),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionBar(
    HomeSection section,
    int index,
    HomeFeed? feed,
    bool visible,
    bool expanded,
  ) {
    final label = section.label;
    final colors = context.echoColors;
    final type = context.echoTypography;
    final title = Text(
      visible ? label : '$label · 已隐藏',
      style: visible ? type.title : type.metadata,
    );
    final canEdit = visible && feed != null;
    return EchoSurface(
      color: canEdit && expanded ? colors.raised : colors.surface,
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: SizedBox.square(
                dimension: context.echoInteraction.minimumTouchTarget,
                child: Icon(AppIcons.dragHandle, color: colors.muted, size: 20),
              ),
            ),
          ),
          Expanded(
            child: !canEdit
                ? title
                : EchoPressable(
                    semanticLabel: '调整$label',
                    toggled: expanded,
                    onPressed: () => setState(() {
                      if (!_expanded.remove(section)) {
                        _expanded.add(section);
                      }
                    }),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.echoSpacing.xs,
                        vertical: context.echoSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                title,
                                Text(_summary(feed), style: type.metadata),
                              ],
                            ),
                          ),
                          Icon(
                            expanded
                                ? AppIcons.chevronUp
                                : AppIcons.chevronDown,
                            size: 20,
                            color: colors.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          EchoIconButton(
            icon: visible ? AppIcons.removeCircle : AppIcons.addCircle,
            label: visible ? '隐藏$label' : '显示$label',
            onPressed: () => _change(_draft.withVisibility(section, !visible)),
          ),
        ],
      ),
    );
  }

  // Sample whole items instead of clipping a title or building an entire
  // playlist library behind a short viewport. Expand to preview the selection.
  Widget _preview(HomeSection section, HomeFeed feed, bool expanded) {
    final display = _draft.displayFor(feed);
    final sample = expanded ? display : (style: display.style, count: 2);
    return HeroMode(
      enabled: false,
      child: ExcludeFocus(
        child: ExcludeSemantics(
          child: IgnorePointer(child: widget.preview(_draft, section, sample)),
        ),
      ),
    );
  }

  String _summary(HomeFeed feed) {
    final display = _draft.displayFor(feed);
    final kind = switch (feed) {
      HomeFeed.recentAlbums => '专辑 · ',
      HomeFeed.recentSongs => '单曲 · ',
      _ => '',
    };
    return '$kind${display.style.label} · ${feed.countLabel(display.count)}';
  }
}

class HomeDisplayChoices extends StatelessWidget {
  const HomeDisplayChoices({
    super.key,
    required this.layout,
    required this.section,
    required this.onChanged,
  });

  final HomeLayout layout;
  final HomeSection section;
  final ValueChanged<HomeLayout> onChanged;

  @override
  Widget build(BuildContext context) {
    final feed = layout.feedFor(section)!;
    final display = layout.displayFor(feed);
    final gap = context.echoSpacing;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: gap.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (section == HomeSection.recentAlbums)
            _choices(context, '内容', [
              for (final songs in [false, true])
                _choice(
                  context,
                  songs ? '单曲' : '专辑',
                  layout.recentSongs == songs,
                  () => onChanged(layout.withRecentSongs(songs)),
                ),
            ]),
          _choices(context, '样式', [
            for (final style in feed.styles)
              _choice(
                context,
                style.label,
                display.style == style,
                () => onChanged(layout.withDisplay(feed, style: style)),
              ),
          ]),
          _choices(context, '最多显示', [
            for (final count in feed.counts)
              _choice(
                context,
                feed.countLabel(count),
                display.count == count,
                () => onChanged(layout.withDisplay(feed, count: count)),
              ),
          ]),
        ],
      ),
    );
  }

  Widget _choices(BuildContext context, String title, List<Widget> options) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: context.echoSpacing.xxs,
      children: [
        SizedBox(
          width: 72,
          child: Text(title, style: context.echoTypography.metadata),
        ),
        ...options,
      ],
    );
  }

  Widget _choice(
    BuildContext context,
    String label,
    bool selected,
    VoidCallback onTap,
  ) {
    final colors = context.echoColors;
    return EchoPressable(
      semanticLabel: '${section.label}：$label',
      selected: selected,
      onPressed: onTap,
      borderRadius: context.echoRadii.pill,
      feedbackAlignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? colors.selectionFill : colors.raised,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.echoSpacing.sm,
          vertical: context.echoSpacing.xs,
        ),
        child: Text(
          label,
          style: context.echoTypography.label.copyWith(
            color: selected ? colors.accent : colors.ink,
          ),
        ),
      ),
    );
  }
}
