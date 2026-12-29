import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/services/update_checker.dart';
import '../../../core/utils/logger.dart';
import '../../../data/models/audio_quality.dart';
import '../../../data/models/music_library.dart';
import '../../../data/models/server_address.dart';
import '../../../providers/api_provider.dart';
import '../../../providers/app_update_provider.dart';
import '../../../providers/audio_quality_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/control_center_lyrics_settings_provider.dart';
import '../../../providers/crossfade_provider.dart';
import '../../../providers/home_layout_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/playlist_provider.dart';
import '../../../providers/replay_gain_provider.dart';
import '../../../providers/theme_provider.dart';
import '../../discover/pages/home_layout_editor_page.dart';
import '../widgets/auto_fallback_setting_row.dart';
import '../widgets/control_center_lyrics_sheet.dart';
import '../widgets/echo_settings_components.dart';
import '../widgets/replay_gain_sheet.dart';
import 'audio_quality_page.dart';
import 'cache_management_page.dart';
import 'cover_providers_page.dart';
import 'lyrics_providers_page.dart';
import 'playback_stats_page.dart';
import 'theme_settings_page.dart';

final appVersionLabelProvider = FutureProvider<String?>((ref) async {
  try {
    final version = await UpdateChecker.installedVersion();
    if (version.isEmpty) return null;
    return 'v$version';
  } catch (_) {
    return null;
  }
});

/// 顶栏设置快捷按钮
class AppSettingsButton extends ConsumerWidget {
  const AppSettingsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(
      availableUpdateProvider.select((update) => update?.latestVersion),
    );
    return EchoIconButton(
      icon: AppIcons.settings,
      glass: true,
      label: version == null ? '设置' : '设置，有新版本 $version',
      iconBuilder: version == null
          ? null
          : (icon) => Badge(
              backgroundColor: context.echoColors.error,
              smallSize: 8,
              child: icon,
            ),
      onPressed: () => Navigator.of(context).push<void>(
        EchoPageRoute<void>(
          context: context,
          builder: (_) => const AppSettingsPage(),
        ),
      ),
    );
  }
}

/// 全屏设置页
class AppSettingsPage extends ConsumerStatefulWidget {
  const AppSettingsPage({super.key});

  @override
  ConsumerState<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends ConsumerState<AppSettingsPage> {
  static const _officialWebsiteUrl = 'https://echoesmusic.app/';
  static const _docsUrl =
      'https://github.com/Azincc/echo/blob/main/gitbook/README.md';
  static const _githubRepoUrl = 'https://github.com/Azincc/echo';

  bool _isExportingLogs = false;
  bool _isCheckingUpdate = false;

  Future<void> _exportLogs() async {
    setState(() => _isExportingLogs = true);

    try {
      final lineCount = Logger.bufferedLineCount;
      final logContent = Logger.exportLogs();
      if (logContent.isEmpty) {
        _showMessage('暂无日志可导出');
        return;
      }

      final timestamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final filename = 'echoes_log_$timestamp.txt';
      await Share.shareXFiles(
        [
          XFile.fromData(
            utf8.encode(logContent),
            mimeType: 'text/plain',
            name: filename,
          ),
        ],
        fileNameOverrides: [filename],
        subject: 'echoes 日志导出 $timestamp',
      );

      Logger.infoWithTag(
        'LOG_EXPORT',
        'exported $lineCount lines to share payload'
            '${kIsWeb ? " (web)" : ""}',
      );
    } catch (error) {
      Logger.errorWithTag('LOG_EXPORT', 'export failed', error);
      _showMessage('日志导出失败: $error', kind: EchoMessageKind.error);
    } finally {
      if (mounted) setState(() => _isExportingLogs = false);
    }
  }

  Future<void> _checkForUpdates() async {
    var development = false;
    if (UpdateChecker.supportsChannels) {
      final isDev =
          ref.read(appVersionLabelProvider).valueOrNull?.contains('-dev.') ??
          false;
      final selected = await showEchoBottomSheet<bool>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        builder: (context) => EchoBottomSheet(
          title: '检查更新',
          subtitle: isDev
              ? '每天自动检查正式版和开发版。手动检查也会显示已忽略的版本。'
              : '每天自动检查正式版。手动检查开发版不会改变提醒范围。',
          constrainToAvailableHeight: true,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                EchoActionRow(
                  icon: AppIcons.shield,
                  title: '正式版',
                  subtitle: '适合日常使用',
                  onPressed: () => Navigator.pop(context, false),
                ),
                EchoActionRow(
                  icon: AppIcons.discover,
                  title: '开发版',
                  subtitle: '提前体验新功能，可能不稳定',
                  onPressed: () => Navigator.pop(context, true),
                ),
              ],
            ),
          ),
        ),
      );
      if (selected == null || !mounted) return;
      development = selected;
    }
    setState(() => _isCheckingUpdate = true);

    try {
      final result = await ref
          .read(availableUpdateProvider.notifier)
          .check(development: development);
      if (!mounted) return;

      if (result.hasUpdate) {
        _showUpdateSheet(result);
      } else {
        _showMessage(
          '暂无比 ${result.currentVersion} 更新的${development ? '开发版' : '正式版'}',
          kind: EchoMessageKind.success,
        );
      }
    } catch (error, stack) {
      Logger.errorWithTag('UPDATE', 'Update check failed', error, stack);
      _showMessage('暂时无法获取版本信息，请稍后重试', kind: EchoMessageKind.error);
    } finally {
      if (mounted) setState(() => _isCheckingUpdate = false);
    }
  }

  void _showUpdateSheet(UpdateCheckResult result) {
    final development = result.isDevelopment;
    showEchoBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: development ? '发现新开发版' : '发现新正式版',
        subtitle: 'v${result.currentVersion} → v${result.latestVersion}',
        constrainToAvailableHeight: true,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (result.releaseNotes != null &&
                  result.releaseNotes!.trim().isNotEmpty) ...<Widget>[
                const EchoSectionHeader(title: '更新说明'),
                SizedBox(height: sheetContext.echoSpacing.xs),
                EchoSurface(
                  level: EchoSurfaceLevel.raised,
                  borderColor: sheetContext.echoColors.controlBoundary,
                  padding: EdgeInsets.all(sheetContext.echoSpacing.md),
                  child: SelectableText(
                    result.releaseNotes!.trim(),
                    style: sheetContext.echoTypography.body.copyWith(
                      color: sheetContext.echoColors.ink,
                    ),
                    contextMenuBuilder: buildEchoEditingMenu,
                  ),
                ),
              ],
              if (result.assets.isNotEmpty) ...<Widget>[
                SizedBox(height: sheetContext.echoSpacing.md),
                const EchoSectionHeader(
                  title: '安装包下载',
                  description: '选择适合当前设备的安装文件。',
                ),
                SizedBox(height: sheetContext.echoSpacing.xs),
                for (final asset in result.assets)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: sheetContext.echoSpacing.xs,
                    ),
                    child: EchoActionRow(
                      icon: AppIcons.downloadOutline,
                      title: asset.name,
                      subtitle:
                          '${(asset.size / (1024 * 1024)).toStringAsFixed(1)} MB',
                      trailing: Icon(
                        AppIcons.chevronRight,
                        size: 20,
                        color: sheetContext.echoColors.muted,
                      ),
                      onPressed: () => _openUrl(asset.downloadUrl),
                    ),
                  ),
              ],
              SizedBox(height: sheetContext.echoSpacing.lg),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: sheetContext.echoSpacing.xs,
                runSpacing: sheetContext.echoSpacing.xs,
                children: <Widget>[
                  if (!development)
                    EchoButton.primary(
                      label: '去官网下载',
                      leadingIcon: AppIcons.downloadOutline,
                      onPressed: () =>
                          _openUrl(UpdateChecker.officialDownloadsUrl),
                    ),
                  EchoButton.secondary(
                    label: '去GitHub下载',
                    onPressed: () => _openUrl(result.githubReleaseUrl),
                  ),
                  if (UpdateChecker.supportsChannels &&
                      (!development ||
                          UpdateChecker.isDevelopment(result.currentVersion)))
                    EchoButton.ghost(
                      label: '忽略此版本',
                      onPressed: () async {
                        final notifier = ref.read(
                          availableUpdateProvider.notifier,
                        );
                        Navigator.of(sheetContext).pop();
                        final saved = await notifier.ignore(result);
                        if (!mounted) return;
                        _showMessage(
                          saved
                              ? '已忽略 v${result.latestVersion}，仍可手动检查'
                              : '未能保存忽略设置',
                          kind: saved
                              ? EchoMessageKind.success
                              : EchoMessageKind.error,
                        );
                      },
                    ),
                  EchoButton.ghost(
                    label: '稍后再说',
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openUrl(String url) async {
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (error) {
      Logger.warnWithTag('SETTINGS', 'Failed to open link: $error');
    }
    _showMessage('无法在浏览器中打开链接', kind: EchoMessageKind.error);
  }

  void _showMessage(
    String message, {
    EchoMessageKind kind = EchoMessageKind.info,
  }) {
    if (!mounted) return;
    showEchoMessage(context, message, kind: kind);
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final library = authState.currentLibrary;
    final librariesAsync = ref.watch(librariesProvider);
    final activeAddress = ref.watch(activeAddressProvider);
    final (themeMode, colorTheme) = ref.watch(
      themeSettingsProvider.select((s) => (s.mode, s.colorTheme)),
    );
    final homeLayout = ref.watch(homeLayoutProvider);
    final qualitySettings = ref.watch(audioQualitySettingsProvider);
    final crossfadeMs = ref.watch(crossfadeDurationMsProvider);
    final replayGainMode = ref.watch(
      replayGainSettingsProvider.select((settings) => settings.mode),
    );
    final controlCenterLyrics = supportsControlCenterLyrics
        ? ref.watch(controlCenterLyricsSettingsProvider)
        : null;
    final versionLabel = ref.watch(appVersionLabelProvider).valueOrNull;
    final available = ref.watch(availableUpdateProvider);

    final availableLibraries = librariesAsync.valueOrNull;
    final hasMultipleLibraries =
        availableLibraries != null && availableLibraries.length > 1;
    final qualitySummary = qualitySettings.autoSwitch
        ? '${qualitySettings.wifiQuality.displayName} / ${qualitySettings.mobileQuality.displayName}'
        : qualitySettings.wifiQuality.displayName;

    return EchoScaffold(
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: EchoPageList(
            header: EchoTopBar.back(context: context, title: '设置'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              context.echoPageHorizontalPadding,
              context.echoSpacing.sm,
              context.echoPageHorizontalPadding,
              context.echoSpacing.xxl + context.echoShellBottomObstruction,
            ),
            children: <Widget>[
              if (available != null) ...[
                EchoCanvasGroup(
                  child: EchoSettingRow(
                    icon: AppIcons.downloadCloud,
                    title: available.isDevelopment ? '发现新开发版' : '发现新正式版',
                    description: 'v${available.latestVersion} · 查看更新说明和安装包',
                    onPressed: () => _showUpdateSheet(available),
                  ),
                ),
                SizedBox(height: context.echoSpacing.lg),
              ],
              EchoSettingsSection(
                title: '服务器与连接',
                grouped: true,
                children: <Widget>[
                  _ServerCard(
                    library: library,
                    activeAddress: activeAddress?.libraryId == library?.id
                        ? activeAddress
                        : null,
                    onEdit: library == null
                        ? null
                        : () => context.push('/library/edit/${library.id}'),
                    onConnect: library == null
                        ? () => context.push('/login?add=true')
                        : null,
                  ),
                  const EchoDivider(),
                  const AutoFallbackSettingRow(),
                  if (librariesAsync.hasError && !librariesAsync.hasValue)
                    EchoSettingRow(
                      icon: AppIcons.refresh,
                      title: '音乐库列表读取失败',
                      description: '点击重新读取已保存的音乐库',
                      trailing: Icon(
                        AppIcons.refresh,
                        size: 20,
                        color: context.echoColors.error,
                      ),
                      onPressed: () => ref.invalidate(librariesProvider),
                    )
                  else if (hasMultipleLibraries)
                    EchoSettingRow(
                      icon: AppIcons.library,
                      title: '切换或添加音乐库',
                      value: '已存 ${availableLibraries.length} 个',
                      trailing: Icon(
                        AppIcons.chevronDown,
                        size: 20,
                        color: context.echoColors.muted,
                      ),
                      onPressed: () =>
                          _showLibrarySheet(availableLibraries, library),
                    )
                  else
                    EchoSettingRow(
                      icon: AppIcons.add,
                      title: '添加新音乐库',
                      description: '连接其他服务器或账户',
                      onPressed: () => context.push('/login?add=true'),
                    ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '界面与外观',
                grouped: true,
                children: <Widget>[
                  EchoSettingRow(
                    icon: AppIcons.appearance,
                    title: '外观与触觉',
                    value: '${colorTheme.label} · ${_themeModeText(themeMode)}',
                    onPressed: () => _pushPage(const ThemeSettingsPage()),
                  ),
                  EchoSettingRow(
                    icon: AppIcons.tune,
                    title: '首页布局',
                    value: homeLayout.libraryMerged ? '单页合并' : '双栏导航',
                    description: '调整栏目顺序，或合并「我的」',
                    onPressed: () => _pushPage(const HomeLayoutEditorPage()),
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '音频与播放',
                grouped: true,
                children: <Widget>[
                  EchoSettingRow(
                    icon: AppIcons.quality,
                    title: '音质设置',
                    value: qualitySummary,
                    description: qualitySettings.autoSwitch
                        ? '随网络切换音质'
                        : '所有网络使用相同音质',
                    onPressed: () => _pushPage(const AudioQualityPage()),
                  ),
                  EchoSettingRow(
                    icon: AppIcons.equalizer,
                    title: '音量均衡（ReplayGain）',
                    value: replayGainMode.label,
                    onPressed: () => showEchoBottomSheet<void>(
                      context: context,
                      useRootNavigator: true,
                      isScrollControlled: true,
                      builder: (_) => const ReplayGainSheet(),
                    ),
                  ),
                  EchoSettingRow(
                    icon: AppIcons.timer,
                    title: '切歌淡入淡出',
                    value: _crossfadeLabel(crossfadeMs),
                    onPressed: () => _showCrossfadeSheet(crossfadeMs),
                  ),
                  if (controlCenterLyrics != null)
                    EchoSettingRow(
                      icon: AppIcons.lyrics,
                      title: '控制中心歌词',
                      value: _controlCenterLyricsLabel(controlCenterLyrics),
                      description: '在锁屏和兼容的蓝牙屏上显示同步歌词',
                      onPressed: () => showEchoBottomSheet<void>(
                        context: context,
                        useRootNavigator: true,
                        isScrollControlled: true,
                        builder: (_) => const ControlCenterLyricsSheet(),
                      ),
                    ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '元数据来源',
                grouped: true,
                description: '选择歌词与高清封面的查找顺序。',
                children: <Widget>[
                  EchoSettingRow(
                    icon: AppIcons.lyrics,
                    title: '歌词提供商',
                    description: '服务端、LRCLIB、网易云与自定义 API',
                    onPressed: () => _pushPage(const LyricsProvidersPage()),
                  ),
                  EchoSettingRow(
                    icon: AppIcons.image,
                    title: '封面提供商',
                    description: '服务端、Fanart.tv、MusicBrainz 与自定义 API',
                    onPressed: () => _pushPage(const CoverProvidersPage()),
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '存储与统计',
                grouped: true,
                children: <Widget>[
                  EchoSettingRow(
                    icon: AppIcons.storage,
                    title: '缓存管理',
                    description: '音频缓存上限、图片与歌词缓存清理',
                    onPressed: () => _pushPage(const CacheManagementPage()),
                  ),
                  EchoSettingRow(
                    icon: AppIcons.analytics,
                    title: '统计信息',
                    description: '曲库规模、常听排行与流量节省统计',
                    onPressed: () => _pushPage(const PlaybackStatsPage()),
                  ),
                ],
              ),
              SizedBox(height: context.echoSpacing.lg),
              EchoSettingsSection(
                title: '关于与支持',
                grouped: true,
                children: [
                  EchoSettingRow(
                    icon: AppIcons.refresh,
                    title: '检查更新',
                    value: _isCheckingUpdate ? '检查中…' : versionLabel,
                    semanticLabel: _isCheckingUpdate ? '检查更新，正在获取最新版本' : null,
                    trailing: _isCheckingUpdate
                        ? const EchoSpinningIcon()
                        : null,
                    onPressed: _isCheckingUpdate ? null : _checkForUpdates,
                  ),
                  StreamBuilder<int>(
                    stream: Logger.lineCountChanges,
                    builder: (context, snapshot) => EchoSettingRow(
                      icon: AppIcons.fileText,
                      title: '导出诊断日志',
                      description: '仅保留本次运行的最近 ${Logger.capacity} 条记录',
                      value: '${snapshot.data ?? Logger.bufferedLineCount} 条',
                      semanticLabel: _isExportingLogs
                          ? '导出诊断日志，正在准备分享文件'
                          : null,
                      trailing: _isExportingLogs
                          ? const EchoSpinningIcon()
                          : null,
                      onPressed: _isExportingLogs ? null : _exportLogs,
                    ),
                  ),
                  EchoSettingRow(
                    icon: AppIcons.info,
                    title: '关于 Echoes',
                    value: versionLabel,
                    onPressed: () => _showAboutSheet(versionLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _pushPage(Widget page) {
    Navigator.of(
      context,
    ).push(EchoPageRoute<void>(context: context, builder: (context) => page));
  }

  Future<void> _showLibrarySheet(
    List<MusicLibrary> libraries,
    MusicLibrary? currentLibrary,
  ) async {
    final routeToPush = await showEchoBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '管理音乐库',
        subtitle: '切换当前连接的服务器，或添加新的音乐库。',
        constrainToAvailableHeight: true,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final library in libraries)
                Row(
                  children: <Widget>[
                    Expanded(
                      child: EchoChoiceRow(
                        title: library.name,
                        description:
                            library.addresses.firstOrNull?.url ?? '未配置服务器地址',
                        selected: library.id == currentLibrary?.id,
                        icon: AppIcons.library,
                        onPressed: () {
                          final alreadySelected =
                              library.id == currentLibrary?.id;
                          Navigator.of(sheetContext).pop();
                          if (!alreadySelected) _switchLibrary(library);
                        },
                      ),
                    ),
                    SizedBox(width: sheetContext.echoSpacing.xxs),
                    EchoIconButton(
                      icon: AppIcons.edit,
                      label: '编辑 ${library.name}',
                      onPressed: () => Navigator.of(
                        sheetContext,
                      ).pop('/library/edit/${library.id}'),
                    ),
                  ],
                ),
              Padding(
                padding: EdgeInsets.symmetric(
                  vertical: sheetContext.echoSpacing.xs,
                ),
                child: const EchoDivider(),
              ),
              EchoActionRow(
                icon: AppIcons.add,
                title: '添加新音乐库',
                subtitle: '连接另一台服务器或另一个账户',
                onPressed: () =>
                    Navigator.of(sheetContext).pop('/login?add=true'),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && routeToPush != null) {
      context.push(routeToPush);
    }
  }

  Future<void> _switchLibrary(MusicLibrary library) async {
    try {
      final repository = ref.read(libraryRepositoryProvider);
      await repository.setActiveLibrary(library.id);
      ref.read(authStateProvider.notifier).switchLibrary(library);
      ref.invalidate(randomSongsProvider);
      ref.invalidate(recentAlbumsProvider);
      ref.invalidate(frequentAlbumsProvider);
      ref.invalidate(playlistsProvider);
      ref.invalidate(starredProvider);
      _showMessage('已切换到“${library.name}”', kind: EchoMessageKind.success);
    } catch (error) {
      _showMessage('切换音乐库失败: $error', kind: EchoMessageKind.error);
    }
  }

  Future<void> _showCrossfadeSheet(int currentValue) async {
    const values = <int>[0, 500, 1000, 1500, 2000, 2500, 3000];
    final selected = await showEchoBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '切歌淡入淡出',
        subtitle: '选择相邻曲目同时播放的交叉衰减时长。',
        constrainToAvailableHeight: true,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final value in values)
                EchoChoiceRow(
                  title: _crossfadeLabel(value),
                  description: value == 0
                      ? '关闭交叉衰减'
                      : '用 ${_crossfadeLabel(value)} 平滑衔接相邻曲目',
                  selected: value == currentValue,
                  icon: AppIcons.timer,
                  onPressed: () => Navigator.of(sheetContext).pop(value),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null) return;
    ref.read(crossfadeDurationMsProvider.notifier).setDuration(selected);
  }

  void _showAboutSheet(String? versionLabel) {
    showEchoBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (sheetContext) => EchoBottomSheet(
        title: '关于 Echoes',
        subtitle: versionLabel == null
            ? '自托管音乐流媒体客户端'
            : '$versionLabel · MIT 开源许可',
        constrainToAvailableHeight: true,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoSurface(
                level: EchoSurfaceLevel.raised,
                borderColor: sheetContext.echoColors.controlBoundary,
                padding: EdgeInsets.all(sheetContext.echoSpacing.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: sheetContext.echoColors.accent.withValues(
                          alpha: 0.12,
                        ),
                        borderRadius: sheetContext.echoRadii.control,
                      ),
                      child: SizedBox.square(
                        dimension: 48,
                        child: Center(
                          child: Icon(
                            AppIcons.musicFilled,
                            size: 24,
                            color: sheetContext.echoColors.accent,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: sheetContext.echoSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '让自己的音乐库，随时回响',
                            style: sheetContext.echoTypography.title,
                          ),
                          SizedBox(height: sheetContext.echoSpacing.xxs),
                          Text(
                            '面向 Navidrome、Subsonic 与 OpenSubsonic 服务的跨平台客户端。',
                            style: sheetContext.echoTypography.metadata
                                .copyWith(color: sheetContext.echoColors.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: sheetContext.echoSpacing.sm),
              EchoActionRow(
                icon: AppIcons.discover,
                title: '访问产品官网',
                subtitle: 'echoesmusic.app',
                trailing: Icon(
                  AppIcons.chevronRight,
                  size: 20,
                  color: sheetContext.echoColors.muted,
                ),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  _openUrl(_officialWebsiteUrl);
                },
              ),
              EchoActionRow(
                icon: AppIcons.fileText,
                title: '使用与部署文档',
                subtitle: '音乐库连接、Navidrome 推荐配置与离线导入',
                trailing: Icon(
                  AppIcons.chevronRight,
                  size: 20,
                  color: sheetContext.echoColors.muted,
                ),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  _openUrl(_docsUrl);
                },
              ),
              EchoActionRow(
                icon: AppIcons.route,
                title: 'GitHub 开源仓库',
                subtitle: 'github.com/Azincc/echo',
                trailing: Icon(
                  AppIcons.chevronRight,
                  size: 20,
                  color: sheetContext.echoColors.muted,
                ),
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  _openUrl(_githubRepoUrl);
                },
              ),
              EchoActionRow(
                icon: AppIcons.info,
                title: '开源许可',
                trailing: Icon(
                  AppIcons.chevronRight,
                  size: 20,
                  color: sheetContext.echoColors.muted,
                ),
                onPressed: () => Navigator.of(sheetContext).push(
                  EchoPageRoute<void>(
                    context: sheetContext,
                    builder: (_) => ActionIconTheme(
                      data: ActionIconThemeData(
                        backButtonIconBuilder: (_) =>
                            const EchoIcon(AppIcons.back, size: 24),
                      ),
                      child: LicensePage(
                        applicationName: 'Echoes',
                        applicationVersion: versionLabel,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: sheetContext.echoSpacing.sm),
              Text(
                '© 2026 Echoes · Released under the MIT License',
                textAlign: TextAlign.center,
                style: sheetContext.echoTypography.metadata.copyWith(
                  color: sheetContext.echoColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _themeModeText(ThemeMode mode) => switch (mode) {
    ThemeMode.system => '跟随系统',
    ThemeMode.light => '浅色',
    ThemeMode.dark => '深色',
  };
}

class _ServerCard extends StatelessWidget {
  const _ServerCard({
    required this.library,
    required this.activeAddress,
    this.onEdit,
    this.onConnect,
  });

  final MusicLibrary? library;
  final ServerAddress? activeAddress;
  final VoidCallback? onEdit;
  final VoidCallback? onConnect;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final spacing = context.echoSpacing;

    if (library == null) {
      return EchoPressable(
        semanticLabel: '尚未连接音乐库，点击添加服务器',
        onPressed: onConnect,
        borderRadius:
            EchoCanvasGroupSlot.borderRadiusOf(context) ??
            context.echoRadii.surface,
        child: Padding(
          padding: EdgeInsets.all(spacing.md),
          child: Row(
            children: <Widget>[
              Icon(AppIcons.router, size: 24, color: colors.accent),
              SizedBox(width: spacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('尚未选择音乐库', style: context.echoTypography.title),
                    SizedBox(height: spacing.xxs),
                    Text(
                      '连接一台 Navidrome 或 Subsonic 服务器开始使用',
                      style: context.echoTypography.metadata.copyWith(
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(AppIcons.chevronRight, size: 20, color: colors.muted),
            ],
          ),
        ),
      );
    }

    final current = library!;
    final address = activeAddress ?? current.addresses.firstOrNull;
    final urlText = address?.url ?? '未配置服务器地址';
    final authLabel = current.authType == MusicLibraryAuthType.apiKey
        ? 'API Key'
        : '密码认证';
    final userPart = (current.username ?? '').trim();
    final identityLine = <String>[
      if (userPart.isNotEmpty) userPart,
      authLabel,
    ].join(' · ');

    final isConnected = activeAddress?.status == ServerAddressStatus.ok;
    final isFailed = activeAddress?.status == ServerAddressStatus.failed;
    final statusColor = isConnected
        ? colors.accent
        : isFailed
        ? colors.error
        : colors.muted;
    final routeSummary = <String>[
      activeAddress?.label.trim().isNotEmpty == true
          ? activeAddress!.label.trim()
          : (isConnected
                ? '已连接'
                : isFailed
                ? '连接失败'
                : '未连接'),
      if (isConnected && activeAddress?.lastLatencyMs != null)
        '${activeAddress!.lastLatencyMs}ms',
    ].join(' · ');

    return EchoPressable(
      semanticLabel:
          '当前音乐库 ${current.name}，$identityLine，$routeSummary，$urlText，点击编辑服务器与认证信息',
      onPressed: onEdit,
      borderRadius:
          EchoCanvasGroupSlot.borderRadiusOf(context) ??
          context.echoRadii.surface,
      child: Padding(
        padding: EdgeInsets.all(spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Icon(AppIcons.router, size: 30, color: context.echoColors.ink),
                SizedBox(width: spacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(current.name, style: context.echoTypography.title),
                      SizedBox(height: spacing.xxs),
                      Text(
                        identityLine,
                        style: context.echoTypography.metadata.copyWith(
                          color: colors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: spacing.xs),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      '编辑',
                      style: context.echoTypography.label.copyWith(
                        color: colors.accent,
                      ),
                    ),
                    SizedBox(width: spacing.xxs),
                    Icon(AppIcons.edit, size: 16, color: colors.accent),
                  ],
                ),
              ],
            ),
            SizedBox(height: spacing.sm),
            const EchoDivider(),
            SizedBox(height: spacing.xs),
            Row(
              children: <Widget>[
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 7),
                ),
                SizedBox(width: spacing.xs),
                Text(
                  routeSummary,
                  style: context.echoTypography.metadata.copyWith(
                    color: isFailed ? colors.error : colors.ink,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                SizedBox(width: spacing.xs),
                Text(
                  '·',
                  style: context.echoTypography.metadata.copyWith(
                    color: colors.muted,
                  ),
                ),
                SizedBox(width: spacing.xs),
                Expanded(
                  child: Text(
                    urlText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.echoTypography.metadata.copyWith(
                      color: colors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _crossfadeLabel(int milliseconds) {
  if (milliseconds <= 0) return '关闭';
  return '${(milliseconds / 1000).toStringAsFixed(1)} 秒';
}

String _controlCenterLyricsLabel(ControlCenterLyricsSettings settings) {
  if (!settings.enabled) return '关闭';
  if (settings.language.isBilingual) return '双语';
  return settings.useSubtitle ? '副标题' : '标题';
}
