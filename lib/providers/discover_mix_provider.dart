import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/song.dart';
import 'api_provider.dart';
import 'home_pins_provider.dart';
import 'music_provider.dart';
import 'song_history_provider.dart';

enum MixKind {
  random('曲库随机', '从音乐库随机挑选一组歌曲。'),
  fresh('避开最近播放', '跳过本机最近听过的歌曲。'),
  favorites('收藏深处', '优先选取播放次数较少的收藏。'),
  revisit('重拾旧歌', '选取有播放记录、但不在本机最近历史里的歌曲。'),
  newest('新入库精选', '从最近入库的专辑中选曲。'),
  album('重温一张专辑', '从常听专辑中挑选一张完整专辑。'),
  similar('从这首继续听', '由当前音乐库提供相似歌曲。');

  const MixKind(this.label, this.description);
  final String label;
  final String description;
}

typedef MixChoice = ({MixKind kind, Song? seed});

final mixChoiceProvider = StateProvider<MixChoice>((ref) {
  ref.watch(homeLibraryIdProvider);
  return (kind: MixKind.random, seed: null);
});

/// Only sample when requested. Never fetch the entire song library for a mix.
/// Freeze history for the lifetime of the batch: playing a row must not move it.
final customMixProvider = FutureProvider.autoDispose
    .family<List<Song>, MixChoice>((ref, choice) async {
      final libraryId = ref.watch(homeLibraryIdProvider);
      if (libraryId.isEmpty) return [];
      var disposed = false;
      ref.onDispose(() => disposed = true);
      switch (choice.kind) {
        case MixKind.random:
          return ref.watch(randomSongsProvider.future);
        case MixKind.favorites:
          final favorites = await ref.watch(starredProvider.future);
          if (disposed) return [];
          if (ref.read(starredLoadFailedProvider)) throw StateError('收藏加载失败');
          final songs = [...favorites.songs]..shuffle();
          songs.sort((a, b) => (a.playCount ?? 0).compareTo(b.playCount ?? 0));
          final pool = songs.take(max(20, songs.length ~/ 2)).toList()
            ..shuffle();
          return pool.take(20).toList();
        case MixKind.newest:
        case MixKind.album:
          final complete = choice.kind == MixKind.album;
          final albums = await ref.watch(
            complete
                ? frequentAlbumsProvider.future
                : newestAlbumsProvider.future,
          );
          if (disposed) return [];
          if (ref.read(
            complete
                ? frequentAlbumsLoadFailedProvider
                : newestAlbumsLoadFailedProvider,
          )) {
            throw StateError('专辑加载失败');
          }
          final selected = albums.take(10).toList()..shuffle();
          final details = await Future.wait([
            for (final album in selected.take(complete ? 1 : 3))
              ref.watch(albumDetailProvider(album.id).future),
          ]);
          if (details.isNotEmpty && details.every((d) => d == null)) {
            throw StateError('专辑曲目加载失败');
          }
          final songs = [
            for (final detail in details)
              if (detail != null) ...detail.songs,
          ];
          if (complete) return songs;
          return (songs.toSet().toList()..shuffle()).take(20).toList();
        case MixKind.similar:
        case MixKind.fresh:
        case MixKind.revisit:
          final repo = ref.watch(musicRepositoryProvider);
          if (repo == null) return [];
          await ref.read(ensureActiveAddressProvider)();
          if (disposed) return [];
          if (choice.kind == MixKind.similar) {
            final seed = choice.seed;
            if (seed == null || seed.isPreview) return [];
            final songs = await repo.getSimilarSongs(seed.id);
            return songs.where((s) => s.id != seed.id).toSet().toList();
          }
          final history = await ref.read(songHistoryProvider(libraryId).future);
          if (disposed) return [];
          return selectUnrecentSongs(
            await repo.getRandomSongs(size: 100),
            history,
            playedOnly: choice.kind == MixKind.revisit,
          );
      }
    });

List<Song> selectUnrecentSongs(
  List<Song> candidates,
  List<Song> history, {
  required bool playedOnly,
}) {
  final seen = history.map((s) => s.id).toSet();
  return candidates
      .where((s) => (!playedOnly || (s.playCount ?? 0) > 0) && seen.add(s.id))
      .take(20)
      .toList();
}
