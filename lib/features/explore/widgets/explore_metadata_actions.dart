import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../providers/explore_provider.dart';

typedef ExploreMetadataSearch =
    void Function(String name, ExploreSearchType type);

List<String> exploreArtistNames(Song song) => (song.artist ?? '')
    .split(' / ')
    .map((name) => name.trim())
    .where((name) => name.isNotEmpty && name != '未知歌手')
    .toSet()
    .toList();

String? exploreAlbumName(Song song) {
  final name = song.album?.trim();
  return name == null || name.isEmpty || name == '未知专辑' ? null : name;
}

enum _MetadataAction { copy, search }

Future<void> showExploreMetadataActions(
  BuildContext context, {
  required String name,
  required ExploreSearchType type,
  required ExploreMetadataSearch onSearch,
}) async {
  assert(type == ExploreSearchType.album || type == ExploreSearchType.artist);
  final label = type == ExploreSearchType.artist ? '歌手' : '专辑';
  final action = await showEchoBottomSheet<_MetadataAction>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheetContext) => EchoBottomSheet(
      title: '$label操作',
      constrainToAvailableHeight: true,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name, style: context.echoTypography.body),
            SizedBox(height: context.echoSpacing.sm),
            EchoActionRow(
              icon: AppIcons.copy,
              title: '复制到剪贴板',
              onPressed: () =>
                  Navigator.pop(sheetContext, _MetadataAction.copy),
            ),
            EchoActionRow(
              icon: AppIcons.search,
              title: '搜索$label',
              onPressed: () =>
                  Navigator.pop(sheetContext, _MetadataAction.search),
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || action == null) return;
  if (action == _MetadataAction.search) {
    onSearch(name, type);
    return;
  }
  try {
    await Clipboard.setData(ClipboardData(text: name));
  } catch (_) {
    if (context.mounted) {
      showEchoMessage(context, '复制失败，请重试', kind: EchoMessageKind.error);
    }
    return;
  }
  if (context.mounted) {
    showEchoMessage(context, '已复制$label名称', kind: EchoMessageKind.success);
  }
}
