import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/provider_config.dart';
import '../../../data/sources/database/database_provider.dart';
import '../../../providers/lyrics_cover_provider.dart';
import '../widgets/echo_settings_components.dart';

class CoverProvidersPage extends ConsumerStatefulWidget {
  const CoverProvidersPage({super.key});

  @override
  ConsumerState<CoverProvidersPage> createState() => _CoverProvidersPageState();
}

class _CoverProvidersPageState extends ConsumerState<CoverProvidersPage> {
  @override
  Widget build(BuildContext context) {
    final configsAsync = ref.watch(coverProviderConfigsProvider);

    return EchoScaffold(
      topBar: EchoTopBar.back(context: context, title: '封面提供商'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: configsAsync.whenEchoContent(
            data: _buildProviderList,
            loading: () => const EchoProviderListSkeleton(),
            error: (error, stackTrace) => EchoErrorState(
              title: '无法读取封面提供商',
              description: '提供商顺序、启用状态和配置暂时不可用。\n$error',
              actionLabel: '重试',
              onAction: () => ref.invalidate(coverProviderConfigsProvider),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProviderList(List<ProviderConfig> configs) {
    if (configs.isEmpty) {
      return const EchoEmptyState(
        title: '没有可用的封面提供商',
        description: '提供商配置为空，请稍后重试或检查应用数据。',
        icon: AppIcons.image,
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
            description: '查找封面时会从上到下依次尝试，按住左侧手柄可调整优先级。',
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
          updateCoverProviderOrder(db, currentConfigs);
          ref.invalidate(coverProviderConfigsProvider);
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
            onConfigure: _isConfigurable(config.sourceId)
                ? () => _openProviderConfigSheet(config)
                : null,
            onChanged: (value) {
              final db = ref.read(appDatabaseProvider);
              toggleCoverProvider(db, config.id, value);
              ref.invalidate(coverProviderConfigsProvider);
            },
          );
        },
      ),
    );
  }

  String _fanartApiKey(ProviderConfig config) {
    return (config.config?['apiKey'] as String? ?? '').trim();
  }

  String _customUrlTemplate(ProviderConfig config) {
    return (config.config?['url'] as String? ?? '').trim();
  }

  bool _isConfigurable(String sourceId) =>
      sourceId == 'fanart' || sourceId == 'custom';

  String _buildProviderSubtitle(ProviderConfig config) {
    final description = _getProviderDescription(config.sourceId);
    if (config.sourceId == 'fanart') {
      final hasKey = _fanartApiKey(config).isNotEmpty;
      return '$description · ${hasKey ? '已配置 Key' : '未配置 Key'}';
    }
    if (config.sourceId == 'custom') {
      final hasUrl = _customUrlTemplate(config).isNotEmpty;
      return '$description · ${hasUrl ? '已配置' : '未配置地址'}';
    }
    return description;
  }

  Future<void> _openProviderConfigSheet(ProviderConfig config) async {
    if (config.sourceId == 'fanart') {
      await _editFanartApiKey(config);
    } else if (config.sourceId == 'custom') {
      await _editCustomUrlTemplate(config);
    }
  }

  Future<void> _editFanartApiKey(ProviderConfig config) async {
    final controller = TextEditingController(text: _fanartApiKey(config));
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
          title: '配置 Fanart.tv',
          subtitle: 'Fanart.tv 高清封面需要单独的 API Key。',
          constrainToAvailableHeight: true,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                EchoTextField(
                  controller: controller,
                  label: 'API Key',
                  hintText: '输入 Fanart.tv API Key',
                  helperText: '选择“清空”会移除本机保存的 Key。',
                  leadingIcon: AppIcons.key,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (value) =>
                      Navigator.of(sheetContext).pop(value.trim()),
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
                      onPressed: () => Navigator.of(
                        sheetContext,
                      ).pop(controller.text.trim()),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    controller.dispose();

    if (result == null) return;

    final db = ref.read(appDatabaseProvider);
    await updateCoverProviderConfig(db, config.id, {'apiKey': result});
    ref.invalidate(coverProviderConfigsProvider);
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
          title: '配置自定义封面源',
          subtitle: '目标地址需直接指向可访问的图片资源（支持 HEAD 探测）。',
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
                    label: '图片 URL 模板',
                    hintText:
                        'https://example.com/cover?artist={artist}&album={album}',
                    helperText: '可用变量：{artist}、{album}、{mbid}。点击“清空”可移除已保存的地址。',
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
    await updateCoverProviderConfig(db, config.id, {'url': result});
    ref.invalidate(coverProviderConfigsProvider);
  }

  static String? _validateOptionalHttpUrl(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return null;
    final sanitized = value
        .replaceAll('{artist}', 'a')
        .replaceAll('{album}', 'b')
        .replaceAll('{mbid}', 'm');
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
      case 'fanart':
        return 'Fanart.tv';
      case 'musicbrainz':
        return 'MusicBrainz';
      case 'custom':
        return '自定义源';
      default:
        return sourceId;
    }
  }

  String _getProviderDescription(String sourceId) {
    switch (sourceId) {
      case 'subsonic':
        return 'Subsonic 服务端封面';
      case 'fanart':
        return 'Fanart.tv 高清封面';
      case 'musicbrainz':
        return 'MusicBrainz Cover Art Archive';
      case 'custom':
        return '自定义图片接口模板';
      default:
        return '';
    }
  }
}
