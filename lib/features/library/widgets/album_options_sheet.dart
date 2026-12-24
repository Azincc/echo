import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/network_error_notifier.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/album.dart';
import '../../../data/models/song.dart';
import '../../../providers/api_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../discover/widgets/home_pins.dart';
import 'add_to_playlist_sheet.dart';

Future<void> showAlbumOptionsSheet({
  required BuildContext context,
  required WidgetRef ref,
  required Album album,
  bool useRootNavigator = true,
}) async {
  await showEchoBottomSheet<void>(
    context: context,
    diagnosticName: 'album_options',
    useRootNavigator: useRootNavigator,
    isScrollControlled: true,
    builder: (_) =>
        _AlbumOptionsSheet(hostContext: context, hostRef: ref, album: album),
  );
}

class _AlbumOptionsSheet extends ConsumerWidget {
  const _AlbumOptionsSheet({
    required this.hostContext,
    required this.hostRef,
    required this.album,
  });

  final BuildContext hostContext;
  final WidgetRef hostRef;
  final Album album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraryId = ref.watch(
      authStateProvider.select((state) => state.currentLibrary?.id ?? ''),
    );
    final canDownload = libraryId.isNotEmpty;
    final artistName = album.artist?.trim().isNotEmpty == true
        ? album.artist!.trim()
        : '未知歌手';

    return EchoBottomSheet(
      title: album.name,
      subtitle: artistName,
      constrainToAvailableHeight: true,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            EchoActionRow(
              icon: album.starred ? AppIcons.heart : AppIcons.heartOutline,
              title: album.starred ? '取消收藏专辑' : '收藏专辑',
              selected: album.starred,
              onPressed: () => _closeAndRun(context, () async {
                final repository = hostRef.read(musicRepositoryProvider);
                if (repository == null) {
                  NetworkErrorNotifier.show('未选择音乐库');
                  return;
                }

                try {
                  await hostRef.read(ensureActiveAddressProvider)();
                  final nextStarred = !album.starred;
                  await repository.setAlbumStarred(album.id, nextStarred);
                  _invalidateAlbumQueries();
                  _showMessage(nextStarred ? '已收藏专辑' : '已取消收藏');
                } catch (_) {
                  NetworkErrorNotifier.show('网络异常，操作失败');
                }
              }),
            ),
            HomePinAction(pin: HomePin.album(album)),
            EchoActionRow(
              icon: AppIcons.downloadOutline,
              title: '保存专辑到本机',
              subtitle: canDownload ? null : '请先选择音乐库',
              onPressed: canDownload
                  ? () => _closeAndRun(context, () async {
                      final songs = await _loadAlbumSongs();
                      if (songs == null || songs.isEmpty) return;

                      final currentLibraryId =
                          hostRef.read(authStateProvider).currentLibrary?.id ??
                          '';
                      if (currentLibraryId.isEmpty) {
                        NetworkErrorNotifier.show('未选择音乐库');
                        return;
                      }

                      await hostRef
                          .read(downloadServiceProvider)
                          .enqueueAlbum(
                            songs,
                            libraryId: currentLibraryId,
                            albumId: album.id,
                            name: album.name,
                          );
                      _showMessage('已添加 ${songs.length} 首到本机下载队列');
                    })
                  : null,
            ),
            EchoActionRow(
              icon: AppIcons.queueAdd,
              title: '加入队尾',
              onPressed: () => _closeAndRun(context, () async {
                final songs = await _loadAlbumSongs();
                if (songs == null || songs.isEmpty) return;
                hostRef
                    .read(playerProvider.notifier)
                    .addAllToQueue(songs, albumQueue: true);
                _showMessage('已添加 ${songs.length} 首到播放队尾');
              }),
            ),
            EchoActionRow(
              icon: AppIcons.playlistAdd,
              title: '添加到歌单',
              onPressed: () => openAfterEchoSheet(
                context,
                hostContext,
                () async {
                  final songs = await _loadAlbumSongs();
                  if (songs == null || songs.isEmpty || !hostContext.mounted) {
                    return;
                  }

                  await showAddToPlaylistSheet(
                    context: hostContext,
                    songs: songs,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<List<Song>?> _loadAlbumSongs() async {
    if (album.songCount <= 0) {
      NetworkErrorNotifier.show('专辑暂无可用歌曲');
      return null;
    }

    final repository = hostRef.read(musicRepositoryProvider);
    if (repository == null) {
      NetworkErrorNotifier.show('未选择音乐库');
      return null;
    }

    try {
      await hostRef.read(ensureActiveAddressProvider)();
      final detail = await repository.getAlbum(album.id);
      final songs = detail?.songs ?? const <Song>[];
      if (songs.isEmpty) {
        NetworkErrorNotifier.show('专辑暂无可用歌曲');
        return null;
      }
      return songs;
    } catch (_) {
      NetworkErrorNotifier.show('网络异常，专辑加载失败');
      return null;
    }
  }

  void _invalidateAlbumQueries() {
    hostRef.invalidate(starredProvider);
    hostRef.invalidate(allAlbumsProvider);
    hostRef.invalidate(recentAlbumsProvider);
    hostRef.invalidate(frequentAlbumsProvider);
    hostRef.invalidate(newestAlbumsProvider);
    hostRef.invalidate(albumDetailProvider(album.id));
    final artistId = album.artistId;
    if (artistId != null && artistId.trim().isNotEmpty) {
      hostRef.invalidate(artistDetailProvider(artistId));
    }
  }

  void _closeAndRun(BuildContext sheetContext, Future<void> Function() action) {
    if (ModalRoute.isCurrentOf(sheetContext) != true) return;
    Navigator.of(sheetContext).pop();
    Future<void>.microtask(() async {
      if (!hostContext.mounted) return;
      await action();
    });
  }

  void _showMessage(String message) {
    if (!hostContext.mounted) return;
    ToastNotifier.show(message, kind: EchoMessageKind.success);
  }
}
