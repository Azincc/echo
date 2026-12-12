import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../providers/api_provider.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/player_provider.dart';
import '../../library/widgets/add_to_playlist_sheet.dart';

String _normalized(String? text) =>
    (text ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Never strip version suffixes, split artist credits, or use a title alone to
/// assert ownership. A close result can still be selected explicitly.
class ImportMatches {
  ImportMatches(Song song, Iterable<Song> results) {
    final title = _normalized(song.title);
    final artist = _normalized(song.artist);
    final album = _normalized(song.album);
    final duration = song.duration ?? 0;
    final matches = <Song>[];
    for (final item in results) {
      if (item.isPreview || title.isEmpty || _normalized(item.title) != title) {
        continue;
      }
      if (artist.isNotEmpty && artist != _normalized(item.artist)) continue;
      candidates.add(item);
      if (artist.isEmpty) continue;
      final compareDuration = duration > 0 && (item.duration ?? 0) > 0;
      if (compareDuration && (duration - item.duration!).abs() > 2) continue;
      if (album.isNotEmpty && album != _normalized(item.album)) continue;
      if (album.isNotEmpty || compareDuration) matches.add(item);
    }
    exact = matches.length == 1 ? matches.single : null;
  }

  final List<Song> candidates = [];
  late final Song? exact;
}

Future<ImportMatches?> _lookup(ProviderContainer container, Song song) async {
  final repository = container.read(musicRepositoryProvider);
  if (repository == null || song.title.trim().isEmpty) return null;
  final libraryId = container.read(activeLibraryProvider)?.id;
  await container.read(ensureActiveAddressProvider)();
  if (container.read(activeLibraryProvider)?.id != libraryId) return null;
  final result = await repository.search(
    query: song.title.trim(),
    songCount: 50,
    artistCount: 0,
    albumCount: 0,
  );
  return ImportMatches(song, result.songs);
}

/// Only do the extra library lookup for explicit single-song imports, never for
/// every visible remote row or an entire page of results.
Future<bool> confirmLibraryImport(BuildContext context, Song song) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final libraryId = container.read(activeLibraryProvider)?.id;
  ImportMatches? matches;
  try {
    matches = await _lookup(
      container,
      song,
    ).timeout(const Duration(seconds: 5));
    if (matches == null || matches.candidates.isEmpty) {
      return context.mounted &&
          container.read(activeLibraryProvider)?.id == libraryId;
    }
  } catch (_) {
    // A slow/offline library should not prevent an explicit server-side import.
  }
  if (!context.mounted ||
      container.read(activeLibraryProvider)?.id != libraryId) {
    return false;
  }
  final confirmed = await showEchoBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheetContext) => EchoBottomSheet(
      title: matches == null
          ? '暂时无法核对曲库'
          : matches.exact == null
          ? '曲库中有相似版本'
          : '已在我的曲库',
      subtitle: matches == null ? '继续导入可能产生重复歌曲。' : '可以直接使用本库歌曲，也可以继续导入其他版本。',
      constrainToAvailableHeight: true,
      child: ListView(
        shrinkWrap: true,
        children: [
          if (matches != null)
            _MatchActions(
              matches: matches,
              host: context,
              libraryId: libraryId,
            ),
          EchoButton.secondary(
            label: '仍然导入',
            onPressed: () => Navigator.pop(sheetContext, true),
          ),
          EchoButton.ghost(
            label: '取消',
            onPressed: () => Navigator.pop(sheetContext, false),
          ),
        ],
      ),
    ),
  );
  return confirmed == true &&
      context.mounted &&
      container.read(activeLibraryProvider)?.id == libraryId;
}

/// Verify a completed transfer when its actions are opened, not on every poll.
class ImportedSongActions extends StatefulWidget {
  const ImportedSongActions({
    super.key,
    required this.host,
    required this.song,
  });
  final BuildContext host;
  final Song song;

  @override
  State<ImportedSongActions> createState() => _ImportedSongActionsState();
}

class _ImportedSongActionsState extends State<ImportedSongActions> {
  late final _container = ProviderScope.containerOf(widget.host, listen: false);
  late final _libraryId = _container.read(activeLibraryProvider)?.id;
  late Future<ImportMatches?> _result = _lookup(_container, widget.song);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _result,
    builder: (context, snapshot) {
      final matches = snapshot.data;
      if (!widget.host.mounted ||
          _container.read(activeLibraryProvider)?.id != _libraryId) {
        return const SizedBox.shrink();
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const EchoActionRow(
          icon: AppIcons.fileSearch,
          title: '正在核对曲库…',
          onPressed: null,
        );
      }
      if (matches == null || matches.candidates.isEmpty) {
        return EchoActionRow(
          icon: AppIcons.refresh,
          title: matches == null ? '无法核对曲库' : '等待曲库更新',
          subtitle: '服务器文件已写入，尚未确认入库。点按重新查找。',
          onPressed: () =>
              setState(() => _result = _lookup(_container, widget.song)),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            matches.exact == null ? '请核对本库中的相似版本' : '已在我的曲库',
            style: context.echoTypography.label,
          ),
          _MatchActions(
            matches: matches,
            host: widget.host,
            libraryId: _libraryId,
          ),
        ],
      );
    },
  );
}

class _MatchActions extends StatelessWidget {
  const _MatchActions({
    required this.matches,
    required this.host,
    required this.libraryId,
  });
  final ImportMatches matches;
  final BuildContext host;
  final String? libraryId;

  @override
  Widget build(BuildContext context) {
    void act(Song song, {bool playlist = false}) {
      Navigator.pop(context);
      if (!host.mounted) return;
      final container = ProviderScope.containerOf(host, listen: false);
      if (container.read(activeLibraryProvider)?.id != libraryId) return;
      if (playlist) {
        showAddToPlaylistSheet(context: host, songs: [song]);
      } else {
        container.read(playerProvider.notifier).playQueue([
          song,
        ], sourceLabel: '我的曲库');
      }
    }

    final exact = matches.exact;
    return Column(
      children: [
        for (final song in exact != null ? [exact] : matches.candidates)
          Row(
            children: [
              Expanded(
                child: EchoActionRow(
                  icon: AppIcons.play,
                  title: '播放 ${song.title}',
                  subtitle: [
                    song.artist,
                    song.album,
                    song.durationString,
                  ].whereType<String>().where((v) => v.isNotEmpty).join(' · '),
                  onPressed: () => act(song),
                ),
              ),
              EchoIconButton(
                icon: AppIcons.playlistAdd,
                label: '将 ${song.title} 添加到歌单',
                onPressed: () => act(song, playlist: true),
              ),
            ],
          ),
      ],
    );
  }
}
