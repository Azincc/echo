import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../providers/song_history_provider.dart';
import '../../library/widgets/library_collection_components.dart';
import '../../player/widgets/song_options_sheet.dart';
import '../widgets/discover_media_widgets.dart';

class SongHistoryPage extends ConsumerWidget {
  const SongHistoryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraryId = ref.watch(
      authStateProvider.select((auth) => auth.currentLibrary?.id),
    );
    final history = libraryId == null
        ? const AsyncData<List<Song>>([])
        : ref.watch(songHistoryProvider(libraryId));
    return EchoScaffold(
      topBar: EchoTopBar.back(context: context, title: '单曲历史'),
      body: history.whenEchoContent(
        loading: () => const EchoMediaListSkeleton(count: 6),
        error: (error, stack) => EchoErrorState(
          title: '无法读取单曲历史',
          description: '请重新读取此设备上的播放记录。',
          actionLabel: '重试',
          onAction: () => ref.invalidate(songHistoryProvider(libraryId!)),
        ),
        data: (songs) {
          if (songs.isEmpty) {
            return const EchoEmptyState(
              title: '还没有听过的歌曲',
              description: '播放当前音乐库中的歌曲后，可以在这里找到它。',
              icon: AppIcons.history,
            );
          }
          final gutter =
              context.echoPageHorizontalPadding - context.echoSpacing.xs;
          return EchoScrollBody(
            builder: (context, view) => ListView.builder(
              key: ValueKey(libraryId),
              padding: EdgeInsets.fromLTRB(
                gutter,
                view.top + context.echoSpacing.xs,
                gutter,
                context.echoSpacing.xxl + context.echoShellBottomObstruction,
              ),
              itemCount: songs.length,
              itemBuilder: (context, index) {
                final song = songs[index];
                return DiscoverSongTile(
                  key: ValueKey(song.id),
                  song: song,
                  onPressed: () => ref
                      .read(playerProvider.notifier)
                      .playQueue(songs, startIndex: index, sourceLabel: '单曲历史'),
                  onOpenActions: () =>
                      showSongOptionsSheet(context: context, song: song),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
