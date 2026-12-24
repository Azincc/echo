import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/network_error_notifier.dart';
import '../../../data/models/playlist.dart';
import '../../../data/models/song.dart';
import '../../../providers/api_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/library_recents_provider.dart';
import '../../../providers/playlist_provider.dart';
import 'playlist_manage_dialogs.dart';

/// One picker for a single song, an album, or the current playback order.
Future<void> showAddToPlaylistSheet({
  required BuildContext context,
  required List<Song> songs,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final libraryId = container.read(activeLibraryProvider)?.id;
  final repository = container.read(playlistRepositoryProvider);
  if (libraryId == null || repository == null) {
    NetworkErrorNotifier.show('未选择音乐库');
    return;
  }
  final ids = [
    for (final song in songs)
      if (!song.isPreview && song.id.isNotEmpty) song.id,
  ];
  if (ids.isEmpty) {
    showEchoMessage(context, '请先将试听歌曲导入曲库');
    return;
  }
  bool isCurrentLibrary() =>
      container.read(activeLibraryProvider)?.id == libraryId;
  final recent = libraryRecentsProvider((libraryId, LibraryRecents.playlist));
  final destination = await showEchoBottomSheet<_Destination>(
    context: context,
    diagnosticName: 'add_to_playlist',
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _PlaylistPicker(
      libraryId: libraryId,
      subtitle: songs.length == 1
          ? songs.single.title
          : ids.length == songs.length
          ? '${ids.length} 首歌曲'
          : '仅添加本库的 ${ids.length} 首歌曲',
    ),
  );
  if (destination == null || !context.mounted || !isCurrentLibrary()) return;
  var playlist = destination.playlist;
  final form = playlist == null
      ? await showPlaylistFormDialog(
          context: context,
          title: '新建歌单',
          confirmText: '创建并加入',
        )
      : null;
  if ((playlist == null && form == null) ||
      !context.mounted ||
      !isCurrentLibrary()) {
    return;
  }

  var added = 0;
  try {
    await container.read(ensureActiveAddressProvider)();
    if (!context.mounted || !isCurrentLibrary()) return;
    // Re-read the selected playlist, not the potentially stale summary cache.
    final existing = playlist == null
        ? null
        : await repository.getPlaylist(playlist.id);
    if (!context.mounted || !isCurrentLibrary()) return;
    if (playlist != null && existing == null) {
      container.invalidate(playlistsProvider);
      NetworkErrorNotifier.show('歌单不存在，请重新选择');
      return;
    }
    final seen = {
      for (final song in existing?.songs ?? const <Song>[]) song.id,
    };
    final unique = ids.where(seen.add).toList();
    var selected = ids;
    if (unique.length != ids.length) {
      final keepDuplicates = await _confirmDuplicates(
        context,
        ids.length - unique.length,
        unique.length,
      );
      if (keepDuplicates == null || !context.mounted || !isCurrentLibrary()) {
        return;
      }
      if (!keepDuplicates) selected = unique;
    }
    // Bound GET request length for long queues. Each write is non-retryable.
    const batchSize = 80;
    if (playlist == null) {
      final first = selected.take(batchSize).toList();
      playlist = await repository.createPlaylist(
        name: form!.name,
        songIds: first,
      );
      if (playlist == null) {
        NetworkErrorNotifier.show('未能确认歌单是否创建，请刷新后检查');
        return;
      }
      added = first.length;
      if (!isCurrentLibrary()) return;
      if (form.comment.isNotEmpty || form.isPublic != playlist.public) {
        await repository.updatePlaylist(
          playlistId: playlist.id,
          comment: form.comment,
          public: form.isPublic,
        );
      }
    }
    while (added < selected.length && isCurrentLibrary()) {
      final batch = selected.skip(added).take(batchSize).toList();
      await repository.updatePlaylist(
        playlistId: playlist.id,
        songIdsToAdd: batch,
      );
      added += batch.length;
    }
    if (context.mounted && isCurrentLibrary()) {
      showEchoMessage(
        context,
        '已添加到歌单「${playlist.name}」',
        kind: EchoMessageKind.success,
      );
    }
  } catch (_) {
    NetworkErrorNotifier.show(
      added == 0 ? '添加失败，请检查网络或歌单权限' : '已添加 $added 首，部分操作未完成，请刷新歌单检查',
    );
  } finally {
    if (added > 0 && playlist != null && isCurrentLibrary()) {
      unawaited(container.read(recent.notifier).record(playlist.id));
      container.invalidate(playlistsProvider);
      container.invalidate(playlistDetailProvider(playlist.id));
    }
  }
}

Future<bool?> _confirmDuplicates(
  BuildContext context,
  int repeated,
  int remaining,
) => showEchoBottomSheet<bool>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (context) => EchoBottomSheet(
    title: '歌曲重复',
    subtitle: repeated == 1 && remaining == 0
        ? '歌单中已有这首歌曲。'
        : '有 $repeated 首歌曲与歌单或本次选择重复。',
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (remaining > 0)
            EchoButton.primary(
              expand: true,
              label: '仅添加不重复的 $remaining 首',
              onPressed: () => Navigator.pop(context, false),
            ),
          EchoButton.secondary(
            expand: true,
            label: remaining == 0 ? '仍然添加' : '全部添加',
            onPressed: () => Navigator.pop(context, true),
          ),
          EchoButton.ghost(
            expand: true,
            label: '取消',
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    ),
  ),
);

class _Destination {
  const _Destination([this.playlist]);
  final Playlist? playlist;
}

class _PlaylistPicker extends ConsumerWidget {
  const _PlaylistPicker({required this.libraryId, required this.subtitle});
  final String libraryId;
  final String subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);
    final loadFailed = ref.watch(playlistsLoadFailedProvider);
    final recent =
        ref
            .watch(libraryRecentsProvider((libraryId, LibraryRecents.playlist)))
            .valueOrNull ??
        const <String>[];
    final error = EchoErrorState(
      title: '歌单加载失败',
      description: '请检查网络或服务器状态后重试。',
      actionLabel: '重试',
      onAction: () => ref.invalidate(playlistsProvider),
    );
    return EchoBottomSheet(
      title: '添加到歌单',
      subtitle: subtitle,
      constrainToAvailableHeight: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.62,
        ),
        child: playlists.whenEchoContent(
          data: (playlists) {
            if (playlists.isEmpty && loadFailed) return error;
            final others = {for (final p in playlists) p.id: p};
            final ordered = [
              for (final id in recent) ?others.remove(id),
              ...others.values,
            ];
            return ListView.builder(
              shrinkWrap: true,
              itemCount: ordered.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return EchoActionRow(
                    title: '新建歌单并加入',
                    icon: AppIcons.playlistAdd,
                    onPressed: () =>
                        Navigator.pop(context, const _Destination()),
                  );
                }
                final playlist = ordered[index - 1];
                return EchoActionRow(
                  title: playlist.name,
                  icon: AppIcons.playlist,
                  subtitle:
                      '${playlist.songCount} 首${recent.contains(playlist.id) ? ' · 最近使用' : ''}',
                  onPressed: () =>
                      Navigator.pop(context, _Destination(playlist)),
                );
              },
            );
          },
          loading: () => const EchoSkeleton.line(width: 160, height: 48),
          error: (_, _) => error,
        ),
      ),
    );
  }
}
