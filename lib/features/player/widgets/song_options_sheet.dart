import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/logger.dart';
import '../../../core/utils/network_error_notifier.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/embed_service_config.dart';
import '../../../data/models/song.dart';
import '../../../data/sources/remote/embed_service_client.dart';
import '../../../providers/explore_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/offline_download_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/echo_artwork.dart';
import '../../explore/widgets/explore_metadata_actions.dart';
import '../../library/pages/album_detail_page.dart';
import '../../library/pages/artist_detail_page.dart';
import '../../library/pages/song_metadata_edit_page.dart';
import '../../library/widgets/add_to_playlist_sheet.dart';
import '../../offline/widgets/import_match_sheet.dart';

class SongOptionsExtraAction {
  const SongOptionsExtraAction({
    required this.icon,
    required this.title,
    required this.onPressed,
    this.isDestructive = false,
    this.opensRoute = false,
  });

  final IconData icon;
  final String title;
  final bool isDestructive;
  final bool opensRoute;
  final FutureOr<void> Function() onPressed;
}

enum SongOptionsSheetMode { full, offlineOnly }

Future<void> showSongOptionsSheet({
  required BuildContext context,
  required Song song,
  bool useRootNavigator = true,
  List<SongOptionsExtraAction> extraActions = const <SongOptionsExtraAction>[],
  SongOptionsSheetMode mode = SongOptionsSheetMode.full,
  EchoMediaVisuals? mediaVisuals,
  ExploreMetadataSearch? onExploreMetadataSearch,
}) async {
  await showEchoBottomSheet<void>(
    context: context,
    diagnosticName: 'song_options',
    useRootNavigator: useRootNavigator,
    isScrollControlled: true,
    builder: (_) {
      final sheet = _SongOptionsSheet(
        hostContext: context,
        mediaVisuals: mediaVisuals,
        song: song,
        extraActions: extraActions,
        mode: mode,
        onExploreMetadataSearch: onExploreMetadataSearch,
      );
      if (mediaVisuals == null) return sheet;
      return EchoMediaColorScope(
        visuals: mediaVisuals,
        role: EchoMediaSurfaceRole.panel,
        child: sheet,
      );
    },
  );
}

class _SongOptionsSheet extends ConsumerWidget {
  const _SongOptionsSheet({
    required this.hostContext,
    required this.mediaVisuals,
    required this.song,
    required this.extraActions,
    required this.mode,
    required this.onExploreMetadataSearch,
  });

  static const _logTag = 'METADATA_EDIT';

  final BuildContext hostContext;
  final EchoMediaVisuals? mediaVisuals;
  final Song song;
  final List<SongOptionsExtraAction> extraActions;
  final SongOptionsSheetMode mode;
  final ExploreMetadataSearch? onExploreMetadataSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Actions run after the sheet closes. Its WidgetRef may already be disposed
    // when the user has disabled animations.
    final container = ProviderScope.containerOf(hostContext, listen: false);
    final currentSongId = ref.watch(
      playerProvider.select((state) => state.currentSong?.id),
    );
    final isCurrentSong = currentSongId != null && currentSongId == song.id;
    final artistName = song.artist?.trim().isNotEmpty == true
        ? song.artist!.trim()
        : '未知歌手';
    final albumName = song.album?.trim().isNotEmpty == true
        ? song.album!.trim()
        : '未知专辑';
    final canOpenArtist = song.artistId?.trim().isNotEmpty == true;
    final canOpenAlbum = song.albumId?.trim().isNotEmpty == true;
    final libraryId = ref.watch(
      authStateProvider.select((state) => state.currentLibrary?.id ?? ''),
    );
    final canDownload = libraryId.isNotEmpty;
    final embedConfig = ref.watch(activeEmbedServiceConfigProvider);
    final previewLibraryId = song.isPreview
        ? ref.watch(activeLibraryProvider.select((library) => library?.id))
        : null;
    final canEditMetadata =
        embedConfig.isEnabledAndConfigured &&
        !song.isPreview &&
        (song.path?.trim().isNotEmpty ?? false);

    final searchMetadata = song.isPreview && mode == SongOptionsSheetMode.full
        ? onExploreMetadataSearch
        : null;
    Widget previewDownloadAction() => _SongOptionRow(
      icon: AppIcons.downloadOutline,
      title: '导入到我的曲库',
      onPressed: previewLibraryId == null || !embedConfig.isEnabledAndConfigured
          ? null
          : () => unawaited(
              _closeAndRun(
                context,
                () => _enqueuePreview(previewLibraryId, embedConfig),
              ),
            ),
    );
    final actions = <Widget>[];
    if (mode == SongOptionsSheetMode.offlineOnly) {
      if (song.isPreview) actions.add(previewDownloadAction());
      for (final action in extraActions) {
        actions.add(
          _SongOptionRow(
            icon: action.icon,
            title: action.title,
            destructive: action.isDestructive,
            onPressed: () => unawaited(
              action.opensRoute
                  ? openAfterEchoSheet(context, hostContext, action.onPressed)
                  : _closeAndRun(context, () async => action.onPressed()),
            ),
          ),
        );
      }
      if (actions.isEmpty) {
        actions.add(
          _SongOptionRow(
            icon: AppIcons.info,
            title: canDownload ? '暂无可用操作' : '当前不可操作',
            onPressed: null,
          ),
        );
      }
    } else if (song.isPreview) {
      final previewSource = song.previewSource?.trim();
      actions.addAll(<Widget>[
        if (searchMetadata != null) ...[
          for (final name in exploreArtistNames(song))
            _exploreMetadataRow(
              context,
              name,
              ExploreSearchType.artist,
              searchMetadata,
            ),
          if (exploreAlbumName(song) case final name?)
            _exploreMetadataRow(
              context,
              name,
              ExploreSearchType.album,
              searchMetadata,
            ),
        ],
        if (!isCurrentSong)
          _SongOptionRow(
            icon: AppIcons.next,
            title: '下一曲播放',
            onPressed: () => unawaited(
              _closeAndRun(context, () async {
                await container.read(playerProvider.notifier).playNext(song);
                _showMessage('已添加试听歌曲到下一曲');
              }),
            ),
          ),
        previewDownloadAction(),
        _SongOptionRow(
          icon: AppIcons.cloudOutline,
          title: previewSource == null || previewSource.isEmpty
              ? '远程试听'
              : '远程试听 · $previewSource',
          onPressed: null,
        ),
      ]);
    } else {
      actions.addAll(<Widget>[
        _SongOptionRow(
          icon: song.starred ? AppIcons.heart : AppIcons.heartOutline,
          title: song.starred ? '取消红心' : '红心',
          selected: song.starred,
          onPressed: () => unawaited(
            _closeAndRun(context, () async {
              final newStarred = await container
                  .read(playerProvider.notifier)
                  .toggleSongFavorite(song);
              if (newStarred == null) {
                NetworkErrorNotifier.show('操作失败');
                return;
              }
              _showMessage(newStarred ? '已添加红心' : '已取消红心');
            }),
          ),
        ),
        _SongOptionRow(
          icon: AppIcons.playlistAdd,
          title: '添加到歌单',
          onPressed: () => unawaited(
            openAfterEchoSheet(
              context,
              hostContext,
              () => showAddToPlaylistSheet(context: hostContext, songs: [song]),
            ),
          ),
        ),
        _SongOptionRow(
          icon: AppIcons.downloadOutline,
          title: '保存到本机',
          onPressed: !canDownload
              ? null
              : () => unawaited(
                  _closeAndRun(context, () async {
                    await container
                        .read(downloadServiceProvider)
                        .enqueue(song, libraryId: libraryId);
                    _showMessage('已添加「${song.title}」到本机下载队列');
                  }),
                ),
        ),
        if (!isCurrentSong)
          _SongOptionRow(
            icon: AppIcons.next,
            title: '下一曲播放',
            onPressed: () => unawaited(
              _closeAndRun(context, () async {
                await container.read(playerProvider.notifier).playNext(song);
                _showMessage('已添加到下一曲');
              }),
            ),
          ),
        _SongOptionRow(
          icon: AppIcons.queueAdd,
          title: '加入队尾',
          onPressed: () => unawaited(
            _closeAndRun(context, () async {
              container.read(playerProvider.notifier).addToQueue(song);
              _showMessage('已加入播放队尾');
            }),
          ),
        ),
        _SongOptionRow(
          icon: AppIcons.profile,
          title: '歌手：$artistName',
          onPressed: !canOpenArtist
              ? null
              : () => unawaited(
                  openAfterEchoSheet(context, hostContext, () async {
                    await Navigator.of(hostContext).push<void>(
                      EchoPageRoute<void>(
                        context: hostContext,
                        builder: (_) =>
                            ArtistDetailPage(artistId: song.artistId!),
                      ),
                    );
                  }, pushPage: true),
                ),
          onLongPress: () {
            Clipboard.setData(ClipboardData(text: artistName));
            ToastNotifier.show('已复制歌手: $artistName');
          },
        ),
        _SongOptionRow(
          icon: AppIcons.albumOutline,
          title: '专辑：$albumName',
          onPressed: !canOpenAlbum
              ? null
              : () => unawaited(
                  openAfterEchoSheet(context, hostContext, () async {
                    await Navigator.of(hostContext).push<void>(
                      EchoPageRoute<void>(
                        context: hostContext,
                        builder: (_) => AlbumDetailPage(
                          albumId: song.albumId!,
                          initialSong: song,
                        ),
                      ),
                    );
                  }, pushPage: true),
                ),
          onLongPress: () {
            Clipboard.setData(ClipboardData(text: albumName));
            ToastNotifier.show('已复制专辑: $albumName');
          },
        ),
        if (canEditMetadata)
          _SongOptionRow(
            icon: AppIcons.editNote,
            title: '修改元数据',
            onPressed: () {
              Logger.infoWithTag(
                _logTag,
                'enter editor from options songId=${song.id} '
                'title="${song.title.trim()}" '
                'artist="${(song.artist ?? '').trim()}" '
                'album="${(song.album ?? '').trim()}" '
                'path="${(song.path ?? '').trim()}" '
                'albumId="${(song.albumId ?? '').trim()}" '
                'artistId="${(song.artistId ?? '').trim()}"',
              );
              unawaited(
                openAfterEchoSheet(context, hostContext, () async {
                  await Navigator.of(hostContext).push<bool>(
                    EchoPageRoute<bool>(
                      context: hostContext,
                      builder: (_) => SongMetadataEditPage(song: song),
                    ),
                  );
                }, pushPage: true),
              );
            },
          ),
      ]);
    }

    if (mode != SongOptionsSheetMode.offlineOnly && extraActions.isNotEmpty) {
      actions.add(
        Padding(
          padding: EdgeInsets.symmetric(vertical: context.echoSpacing.xs),
          child: const EchoDivider(),
        ),
      );
      for (final action in extraActions) {
        actions.add(
          _SongOptionRow(
            icon: action.icon,
            title: action.title,
            destructive: action.isDestructive,
            onPressed: () => unawaited(
              action.opensRoute
                  ? openAfterEchoSheet(context, hostContext, action.onPressed)
                  : _closeAndRun(context, () async => action.onPressed()),
            ),
          ),
        );
      }
    }

    return EchoBottomSheet(
      constrainToAvailableHeight: true,
      title: mode == SongOptionsSheetMode.offlineOnly
          ? '离线曲目操作'
          : song.isPreview
          ? '试听歌曲操作'
          : '歌曲操作',
      padding: EdgeInsets.fromLTRB(
        context.echoSpacing.md,
        0,
        context.echoSpacing.md,
        context.echoSpacing.md,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.74,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _SongSummary(
                song: song,
                artistName: artistName,
                albumName: albumName,
                showMetadata: searchMetadata == null,
                onCopyTitle: () {
                  Clipboard.setData(ClipboardData(text: song.title));
                  ToastNotifier.show('已复制歌曲名: ${song.title}');
                },
              ),
              Padding(
                padding: EdgeInsets.symmetric(vertical: context.echoSpacing.xs),
                child: const EchoDivider(),
              ),
              ...actions,
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _enqueuePreview(
    String libraryId,
    EmbedServiceConfig config,
  ) async {
    final container = ProviderScope.containerOf(hostContext, listen: false);
    bool isCurrentLibrary() =>
        container.read(activeLibraryProvider)?.id == libraryId &&
        container.read(activeEmbedServiceConfigProvider) == config;
    if (!isCurrentLibrary()) return;
    if (!await confirmLibraryImport(hostContext, song) ||
        !hostContext.mounted ||
        !isCurrentLibrary()) {
      return;
    }
    Future<void> enqueue({bool force = false}) => container
        .read(offlineDownloadServiceProvider)
        .enqueuePreviewSong(
          song: song,
          libraryId: libraryId,
          config: config,
          force: force,
        );
    try {
      try {
        await enqueue();
      } on ExistingEmbedJobException catch (error) {
        if (!hostContext.mounted) return;
        if (!error.canRedownload) {
          _showMessage(error.toString());
          return;
        }
        final confirmed = await showEchoBottomSheet<bool>(
          context: hostContext,
          useRootNavigator: true,
          builder: (_) {
            final sheet = _RedownloadConfirmation(song: song, job: error);
            final visuals = mediaVisuals;
            return visuals == null
                ? sheet
                : EchoMediaColorScope(
                    visuals: visuals,
                    role: EchoMediaSurfaceRole.panel,
                    child: sheet,
                  );
          },
        );
        if (confirmed != true || !hostContext.mounted || !isCurrentLibrary()) {
          return;
        }
        await enqueue(force: true);
      }
      _showMessage('已添加「${song.title}」到曲库导入队列');
    } catch (error) {
      NetworkErrorNotifier.show('导入歌曲失败: $error');
    }
  }

  Widget _exploreMetadataRow(
    BuildContext sheetContext,
    String name,
    ExploreSearchType type,
    ExploreMetadataSearch onSearch,
  ) {
    final isArtist = type == ExploreSearchType.artist;
    void openActions() {
      unawaited(
        openAfterEchoSheet(
          sheetContext,
          hostContext,
          () => showExploreMetadataActions(
            hostContext,
            name: name,
            type: type,
            onSearch: onSearch,
          ),
        ),
      );
    }

    return _SongOptionRow(
      icon: isArtist ? AppIcons.profile : AppIcons.albumOutline,
      title: isArtist ? '歌手：$name' : '专辑：$name',
      onPressed: openActions,
      onLongPress: openActions,
    );
  }

  Future<void> _closeAndRun(
    BuildContext sheetContext,
    Future<void> Function() action,
  ) async {
    if (ModalRoute.isCurrentOf(sheetContext) != true) return;
    Navigator.of(sheetContext).pop();
    if (!hostContext.mounted) return;
    await action();
  }

  void _showMessage(String message) {
    if (!hostContext.mounted) return;
    showEchoMessage(hostContext, message);
  }
}

class _RedownloadConfirmation extends StatelessWidget {
  const _RedownloadConfirmation({required this.song, required this.job});

  final Song song;
  final ExistingEmbedJobException job;

  @override
  Widget build(BuildContext context) {
    return EchoBottomSheet(
      title: '歌曲已存在',
      subtitle: '「${song.title}」：$job。',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '重新导入会替换队列中的现有任务。',
            style: context.echoTypography.body.copyWith(
              color: context.echoColors.muted,
            ),
          ),
          SizedBox(height: context.echoSpacing.lg),
          EchoButton.primary(
            label: '重新导入',
            expand: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
          SizedBox(height: context.echoSpacing.xs),
          EchoButton.ghost(
            label: '取消',
            expand: true,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }
}

class _SongSummary extends StatelessWidget {
  const _SongSummary({
    required this.song,
    required this.artistName,
    required this.albumName,
    required this.showMetadata,
    required this.onCopyTitle,
  });

  final Song song;
  final String artistName;
  final String albumName;
  final bool showMetadata;
  final VoidCallback onCopyTitle;

  @override
  Widget build(BuildContext context) {
    return EchoPressable(
      semanticLabel: [
        song.title,
        if (showMetadata) ...[artistName, albumName],
        '长按复制歌曲名',
      ].join('，'),
      onLongPress: onCopyTitle,
      minimumSize: Size(
        double.infinity,
        context.echoInteraction.expandedSongRowHeight,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: context.echoSpacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            SizedBox.square(
              dimension: context.echoInteraction.minimumTouchTarget,
              child: EchoArtwork(
                coverArtId: song.artworkReference,
                semanticLabel: '${song.title} 封面',
                size: context.echoInteraction.minimumTouchTarget,
                requestSize: 192,
                borderRadius: context.echoRadii.detail,
              ),
            ),
            SizedBox(width: context.echoSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    song.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.echoTypography.title,
                  ),
                  if (showMetadata) ...[
                    SizedBox(height: context.echoSpacing.xxs),
                    Text(
                      '$artistName · $albumName',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: context.echoTypography.metadata,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SongOptionRow extends StatelessWidget {
  const _SongOptionRow({
    required this.icon,
    required this.title,
    required this.onPressed,
    this.onLongPress,
    this.destructive = false,
    this.selected = false,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final bool destructive;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    final enabled = onPressed != null || onLongPress != null;
    final mediaScoped = EchoMediaColorScope.maybeColorsOf(context) != null;
    final glyphTone = destructive
        ? colors.error
        : (selected || mediaScoped ? colors.accent : colors.ink);
    final foreground = enabled
        ? destructive
              ? colors.error
              : colors.ink
        : colors.onDisabled;

    return EchoPressable(
      semanticLabel: <String>[
        title,
        if (selected) '已选中',
        if (!enabled) '不可用',
      ].join('，'),
      selected: selected,
      onPressed: onPressed,
      onLongPress: onLongPress,
      minimumSize: Size(double.infinity, context.echoInteraction.songRowHeight),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected
              ? colors.selectionFill
              : enabled
              ? Colors.transparent
              : colors.raised.withValues(alpha: 0.55),
          borderRadius: context.echoRadii.control,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.echoSpacing.xs,
            vertical: context.echoSpacing.xs,
          ),
          child: Row(
            children: <Widget>[
              SizedBox.square(
                dimension: context.echoInteraction.minimumTouchTarget,
                child: Center(
                  child: Icon(
                    icon,
                    size: 22,
                    color: enabled ? glyphTone : colors.onDisabled,
                  ),
                ),
              ),
              SizedBox(width: context.echoSpacing.xs),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.echoTypography.title.copyWith(
                    color: foreground,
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
