import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/song.dart';
import '../../../data/repositories/download_collection.dart';
import '../../../providers/api_provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/playlist_provider.dart';
import '../../../widgets/song_list_item.dart';
import '../../player/widgets/song_options_sheet.dart';

class LocalMusic extends ConsumerStatefulWidget {
  const LocalMusic({super.key, required this.libraryId, this.collection});

  final String libraryId;
  final DownloadCollection? collection;

  @override
  ConsumerState<LocalMusic> createState() => _LocalMusicState();
}

class _LocalMusicState extends ConsumerState<LocalMusic> {
  final _search = TextEditingController();
  bool _refilling = false;

  bool get _isCurrent =>
      mounted &&
      ref.read(authStateProvider).currentLibrary?.id == widget.libraryId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(
          authStateProvider.select((auth) => auth.currentLibrary?.id),
        ) !=
        widget.libraryId) {
      return const EchoEmptyState(
        title: '音乐库已切换',
        description: '请返回当前音乐库查看本机下载。',
        icon: AppIcons.library,
      );
    }
    final provider = playableDownloadsProvider(widget.libraryId);
    return ref
        .watch(provider)
        .whenEchoContent(
          skipLoadingOnReload: true,
          loading: () => const LocalMusicSkeleton(),
          error: (_, _) => EchoErrorState(
            title: '无法读取本机下载',
            description: '请检查本机文件后重试。',
            actionLabel: '重试',
            onAction: () => ref.invalidate(provider),
          ),
          data: _buildSongs,
        );
  }

  Widget _buildSongs(List<Song> available) {
    final collection = widget.collection;
    if (available.isEmpty && collection == null) {
      return EchoEmptyState(
        title: '当前音乐库还没有可播放的下载',
        description: '在歌曲、专辑或歌单中选择「保存到本机」，就可以离线收听。临时缓存不属于本机下载。',
        icon: AppIcons.offline,
        actionLabel: '查看下载任务',
        onAction: () => DefaultTabController.of(context).animateTo(3),
      );
    }
    final ordered = collection == null
        ? available
        : collection.playable({for (final song in available) song.id: song});
    final query = _search.text.trim().toLowerCase();
    final songs = query.isEmpty
        ? ordered
        : ordered
              .where(
                (song) => [
                  song.title,
                  song.artist,
                  song.album,
                ].any((value) => value?.toLowerCase().contains(query) == true),
              )
              .toList();
    final missing = collection?.songIds.toSet() ?? <String>{};
    if (collection != null) {
      missing.removeAll(ordered.map((song) => song.id));
    }
    final spacing = context.echoSpacing;
    final source = collection?.label ?? '本机下载';
    void play(int index) {
      if (!_isCurrent) return;
      ref
          .read(playerProvider.notifier)
          .playQueue(
            songs,
            startIndex: index,
            sourceLabel: source,
            albumQueue:
                collection?.isAlbum == true && query.isEmpty && missing.isEmpty,
          );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: EchoScrollBody(
          builder: (context, view) => CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(child: SizedBox(height: view.top)),
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: spacing.md,
                  vertical: spacing.sm,
                ),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (collection != null)
                        EchoSectionHeader(
                          title:
                              '已下载 ${ordered.length} / ${collection.songIds.length} 首',
                          actionLabel: missing.isEmpty
                              ? null
                              : _refilling
                              ? '正在补齐…'
                              : '补齐 ${missing.length} 首',
                          onAction: missing.isEmpty || _refilling
                              ? null
                              : () => _refill(collection, missing),
                        ),
                      if (ordered.isNotEmpty)
                        EchoTextField(
                          controller: _search,
                          label: '搜索已下载音乐',
                          hintText: '歌曲、歌手或专辑',
                          isSearch: true,
                          leadingIcon: AppIcons.search,
                          textInputAction: TextInputAction.search,
                          onChanged: (_) => setState(() {}),
                          trailing: _search.text.isEmpty
                              ? null
                              : EchoIconButton(
                                  icon: AppIcons.close,
                                  label: '清空搜索',
                                  onPressed: () => setState(_search.clear),
                                ),
                        ),
                      if (songs.isNotEmpty) ...[
                        SizedBox(height: spacing.sm),
                        Wrap(
                          spacing: spacing.sm,
                          runSpacing: spacing.xs,
                          children: [
                            EchoButton.primary(
                              label: '播放全部 · ${songs.length} 首',
                              leadingIcon: AppIcons.play,
                              onPressed: () => play(0),
                            ),
                            EchoButton.secondary(
                              label: '随机播放',
                              leadingIcon: AppIcons.shuffle,
                              onPressed: () {
                                if (_isCurrent) {
                                  ref
                                      .read(playerProvider.notifier)
                                      .playShuffledQueue(
                                        songs,
                                        sourceLabel: source,
                                      );
                                }
                              },
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (songs.isEmpty)
                SliverToBoxAdapter(
                  child: EchoEmptyState(
                    title: ordered.isEmpty ? '尚无可播放的下载' : '没有匹配的已下载音乐',
                    description: ordered.isEmpty
                        ? '联网后可补齐尚未保存在本机的曲目。'
                        : '换个关键词试试。',
                    icon: ordered.isEmpty ? AppIcons.offline : AppIcons.search,
                  ),
                ),
              SliverList.builder(
                itemCount: songs.length,
                itemBuilder: (context, index) => SongListItem(
                  song: songs[index],
                  index: index,
                  variant: SongListItemVariant.standard,
                  onTap: () => play(index),
                  onLongPress: () => _options(songs[index]),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: context.echoShellBottomObstruction + spacing.xl,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Downloaded paths refer to this device, not to the server's editable file.
  Future<void> _options(Song song) => showSongOptionsSheet(
    context: context,
    song: song,
    mode: SongOptionsSheetMode.offlineOnly,
    extraActions: [
      SongOptionsExtraAction(
        icon: AppIcons.next,
        title: '下一首播放',
        onPressed: () async {
          if (!_isCurrent) return;
          await ref.read(playerProvider.notifier).playNext(song);
          if (_isCurrent) ToastNotifier.show('已添加到下一首');
        },
      ),
      SongOptionsExtraAction(
        icon: AppIcons.queueAdd,
        title: '加入队尾',
        onPressed: () {
          if (!_isCurrent) return;
          ref.read(playerProvider.notifier).addToQueue(song);
          ToastNotifier.show('已加入队尾');
        },
      ),
    ],
  );

  // Re-fetch only on an explicit request. Do not silently download songs added
  // to a remote playlist after the user saved this snapshot.
  Future<void> _refill(
    DownloadCollection collection,
    Set<String> missing,
  ) async {
    if (_refilling || !_isCurrent) return;
    setState(() => _refilling = true);
    try {
      await ref.read(ensureActiveAddressProvider)();
      if (!_isCurrent) return;
      final songs = collection.isAlbum
          ? (await ref.read(musicRepositoryProvider)?.getAlbum(collection.id))
                ?.songs
          : (await ref
                    .read(playlistRepositoryProvider)
                    ?.getPlaylist(collection.id))
                ?.songs;
      if (!_isCurrent) return;
      final requested = [
        for (final song in songs ?? const <Song>[])
          if (missing.remove(song.id)) song,
      ];
      if (requested.isNotEmpty) {
        await ref
            .read(downloadServiceProvider)
            .enqueueBatch(requested, libraryId: widget.libraryId);
      }
      if (!_isCurrent) return;
      ToastNotifier.show(
        '已提交 ${requested.length} 首${missing.isEmpty ? '' : '，另有 ${missing.length} 首已不在原列表中'}',
      );
    } catch (_) {
      if (_isCurrent) {
        ToastNotifier.show('无法补齐，请联网后重试', kind: EchoMessageKind.error);
      }
    } finally {
      if (mounted) setState(() => _refilling = false);
    }
  }
}

class LocalCollections extends ConsumerWidget {
  const LocalCollections({
    super.key,
    required this.libraryId,
    required this.isAlbum,
  });
  final String libraryId;
  final bool isAlbum;
  String get type => isAlbum ? '专辑' : '歌单';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(downloadCollectionsProvider(libraryId));
    final music = ref.watch(playableDownloadsProvider(libraryId));

    final icon = isAlbum ? AppIcons.albumOutline : AppIcons.playlist;
    if (saved.hasError || music.hasError) {
      return EchoErrorState(
        title: '无法读取本机$type',
        description: '请重试。',
        actionLabel: '重试',
        onAction: () {
          ref.invalidate(downloadCollectionsProvider(libraryId));
          ref.invalidate(playableDownloadsProvider(libraryId));
        },
      );
    }
    if (!saved.hasValue || !music.hasValue) {
      return const LocalMusicSkeleton();
    }
    final collections = saved.requireValue
        .where((item) => item.isAlbum == isAlbum)
        .toList();
    if (collections.isEmpty) {
      return EchoEmptyState(
        title: '还没有本机$type',
        description: '将整个$type保存到本机后，会在这里保留下载时的曲目顺序。',
        icon: icon,
      );
    }
    final available = {for (final song in music.requireValue) song.id: song};
    return EchoScrollBody(
      builder: (context, view) => ListView.builder(
        padding: EdgeInsets.fromLTRB(
          context.echoPageHorizontalPadding,
          view.top + context.echoSpacing.sm,
          context.echoPageHorizontalPadding,
          context.echoSpacing.xl + context.echoShellBottomObstruction,
        ),
        itemCount: collections.length,
        itemBuilder: (context, index) {
          final item = collections[index];
          final ready = item.playable(available).length;
          return EchoActionRow(
            icon: icon,
            title: item.name,
            subtitle: '已下载 $ready / ${item.songIds.length} 首',
            trailing: const Icon(AppIcons.chevronRight),
            onPressed: () => Navigator.of(context).push<void>(
              EchoPageRoute(
                context: context,
                builder: (detailContext) => EchoScaffold(
                  topBar: EchoTopBar.back(
                    context: detailContext,
                    title: item.name,
                    actions: [
                      EchoIconButton(
                        icon: AppIcons.more,
                        label: '本机$type操作',
                        onPressed: () => _forget(detailContext, item),
                      ),
                    ],
                  ),
                  body: LocalMusic(libraryId: libraryId, collection: item),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _forget(BuildContext context, DownloadCollection item) async {
    final confirmed = await showEchoBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => EchoBottomSheet(
        title: item.name,
        subtitle: '只移除此处的列表，保留已下载歌曲，不影响服务器上的$type。',
        child: EchoButton.destructive(
          label: '移除本机$type',
          onPressed: () => Navigator.pop(sheetContext, true),
        ),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await item.forget(libraryId);
      if (context.mounted) Navigator.pop(context);
    } catch (_) {
      if (!context.mounted) return;
      ToastNotifier.show('移除失败，请重试', kind: EchoMessageKind.error);
    }
  }
}

class LocalMusicSkeleton extends StatelessWidget {
  const LocalMusicSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        context.echoSpacing.md,
        context.echoSpacing.md,
        context.echoSpacing.md,
        context.echoSpacing.md + context.echoShellBottomObstruction,
      ),
      itemCount: 5,
      separatorBuilder: (context, index) =>
          SizedBox(height: context.echoSpacing.md),
      itemBuilder: (context, index) => Row(
        children: <Widget>[
          const EchoSkeleton(width: 48, height: 48),
          SizedBox(width: context.echoSpacing.sm),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                EchoSkeleton.line(width: 190),
                SizedBox(height: 8),
                EchoSkeleton.line(width: 120, height: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
