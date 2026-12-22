import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/provider_config.dart';
import '../../../data/sources/database/database_provider.dart';
import '../../../providers/lyrics_cover_provider.dart';
import '../widgets/echo_settings_components.dart';

class LyricsProvidersPage extends ConsumerStatefulWidget {
  const LyricsProvidersPage({super.key});

  @override
  ConsumerState<LyricsProvidersPage> createState() =>
      _LyricsProvidersPageState();
}

class _LyricsProvidersPageState extends ConsumerState<LyricsProvidersPage> {
  @override
  Widget build(BuildContext context) {
    final configsAsync = ref.watch(lyricsProviderConfigsProvider);

    return EchoScaffold(
      topBar: EchoTopBar.back(context: context, title: '歌词提供商'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: configsAsync.whenEchoContent(
            data: _buildProviderList,
            loading: () => const EchoProviderListSkeleton(),
            error: (error, stackTrace) => EchoErrorState(
              title: '无法读取歌词提供商',
              description: '提供商顺序和启用状态暂时不可用。\n$error',
              actionLabel: '重试',
              onAction: () => ref.invalidate(lyricsProviderConfigsProvider),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProviderList(List<ProviderConfig> configs) {
    if (configs.isEmpty) {
      return const EchoEmptyState(
        title: '没有可用的歌词提供商',
        description: '提供商配置为空，请稍后重试或检查应用数据。',
        icon: AppIcons.lyrics,
      );
    }

    final currentConfigs = List<ProviderConfig>.from(configs);

    return EchoScrollBody(
      builder: (context, view) => ReorderableListView.builder(
        buildDefaultDragHandles: false,
        padding: EdgeInsets.fromLTRB(
          context.echoPageHorizontalPadding,
          view.top + context.echoSpacing.sm,
          context.echoPageHorizontalPadding,
          context.echoSpacing.xxl + context.echoShellBottomObstruction,
        ),
        header: Padding(
          padding: EdgeInsets.only(bottom: context.echoSpacing.md),
          child: const EchoSectionHeader(
            title: '优先顺序',
            description: '播放时会按顺序依次尝试获取同步歌词，按住左侧手柄可调整优先级。',
          ),
        ),
        itemCount: currentConfigs.length,
        onReorderStart: (_) => EchoHaptics.play(context, EchoHaptic.pickup),
        proxyDecorator: (child, index, animation) => EchoSurface(
          level: EchoSurfaceLevel.raised,
          borderRadius: context.echoRadii.control,
          child: child,
        ),
        onReorder: (oldIndex, newIndex) {
          if (oldIndex < newIndex) newIndex -= 1;
          final item = currentConfigs.removeAt(oldIndex);
          currentConfigs.insert(newIndex, item);

          final db = ref.read(appDatabaseProvider);
          updateLyricsProviderOrder(db, currentConfigs);
          ref.invalidate(lyricsProviderConfigsProvider);
        },
        itemBuilder: (context, index) {
          final config = currentConfigs[index];
          return EchoProviderSettingRow(
            key: ValueKey(config.id),
            index: index,
            isLast: index == currentConfigs.length - 1,
            title: _getProviderName(config.sourceId),
            description: _buildProviderSubtitle(config),
            enabled: config.enabled,
            onConfigure: config.sourceId == 'custom'
                ? () => _editCustomUrlTemplate(config)
                : null,
            onChanged: (value) {
              final db = ref.read(appDatabaseProvider);
              toggleLyricsProvider(db, config.id, value);
              ref.invalidate(lyricsProviderConfigsProvider);
            },
          );
        },
      ),
    );
  }

  String _customUrlTemplate(ProviderConfig config) {
    return (config.config?['url'] as String? ?? '').trim();
  }

  String _buildProviderSubtitle(ProviderConfig config) {
    final description = _getProviderDescription(config.sourceId);
    if (config.sourceId != 'custom') return description;
    final configured = _customUrlTemplate(config).isNotEmpty;
    return '$description · ${configured ? '已配置' : '未配置地址'}';
  }

  Future<void> _editCustomUrlTemplate(ProviderConfig config) async {
    final formKey = GlobalKey<FormState>();
    final controller = TextEditingController(text: _customUrlTemplate(config));
    final result = await showEchoBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => AnimatedPadding(
        duration: sheetContext.echoMotion.resolve(
          sheetContext,
          sheetContext.echoMotion.state,
        ),
        curve: sheetContext.echoMotion.easeOut,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: EchoBottomSheet(
          title: '配置自定义歌词源',
          subtitle: '请求需返回标准 LRC 文本内容。',
          constrainToAvailableHeight: true,
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  EchoTextField(
                    controller: controller,
                    label: 'API URL 模板',
                    hintText:
                        'https://example.com/lyrics?title={title}&artist={artist}',
                    helperText:
                        '可用变量：{title}、{artist}、{album}。点击“清空”可移除已保存的地址。',
                    leadingIcon: AppIcons.cloudOutline,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.done,
                    validator: _validateOptionalHttpUrl,
                    onSubmitted: (_) {
                      if (formKey.currentState?.validate() ?? false) {
                        Navigator.of(sheetContext).pop(controller.text.trim());
                      }
                    },
                  ),
                  SizedBox(height: sheetContext.echoSpacing.lg),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: sheetContext.echoSpacing.xs,
                    runSpacing: sheetContext.echoSpacing.xs,
                    children: <Widget>[
                      EchoButton.ghost(
                        label: '取消',
                        onPressed: () => Navigator.of(sheetContext).pop(),
                      ),
                      EchoButton.secondary(
                        label: '清空',
                        onPressed: () => Navigator.of(sheetContext).pop(''),
                      ),
                      EchoButton.primary(
                        label: '保存',
                        onPressed: () {
                          if (formKey.currentState?.validate() ?? false) {
                            Navigator.of(
                              sheetContext,
                            ).pop(controller.text.trim());
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    controller.dispose();

    if (result == null) return;

    final db = ref.read(appDatabaseProvider);
    await updateLyricsProviderConfig(db, config.id, {'url': result});
    ref.invalidate(lyricsProviderConfigsProvider);
  }

  static String? _validateOptionalHttpUrl(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return null;
    final sanitized = value
        .replaceAll('{title}', 't')
        .replaceAll('{artist}', 'a')
        .replaceAll('{album}', 'b');
    final uri = Uri.tryParse(sanitized);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '请输入以 http:// 或 https:// 开头的有效地址';
    }
    return null;
  }

  String _getProviderName(String sourceId) {
    switch (sourceId) {
      case 'subsonic':
        return '服务端';
      case 'lrclib':
        return 'LRCLIB';
      case 'netease':
        return '网易云音乐';
      case 'custom':
        return '自定义源';
      default:
        return sourceId;
    }
  }

  String _getProviderDescription(String sourceId) {
    switch (sourceId) {
      case 'subsonic':
        return 'OpenSubsonic / Subsonic 内嵌歌词';
      case 'lrclib':
        return '公共同步歌词 API';
      case 'netease':
        return '网易云音乐歌词';
      case 'custom':
        return '自定义 LRC 接口模板';
      default:
        return '';
    }
  }
}
