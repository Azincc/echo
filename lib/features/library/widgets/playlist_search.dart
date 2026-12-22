import 'package:flutter/material.dart';

import '../../../core/design/echo_design.dart';
import '../../../data/models/song.dart';
import '../../../widgets/song_list_item.dart';

typedef PlaylistSearchChoice = ({int index, bool play});

/// Returns an index in the *full, sorted* playlist, not in the filtered list.
/// Two occurrences of the same song can therefore be located independently.
Future<PlaylistSearchChoice?> searchPlaylist(
  BuildContext context,
  List<Song> songs,
) => showEchoBottomSheet<PlaylistSearchChoice>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  builder: (_) => _PlaylistSearch(songs: songs),
);

class _PlaylistSearch extends StatefulWidget {
  const _PlaylistSearch({required this.songs});
  final List<Song> songs;

  @override
  State<_PlaylistSearch> createState() => _PlaylistSearchState();
}

class _PlaylistSearchState extends State<_PlaylistSearch> {
  final _controller = TextEditingController();
  String _query = '';
  late final _names = [
    for (final song in widget.songs)
      '${song.title} ${song.artist ?? ''} ${song.album ?? ''}'.toLowerCase(),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final terms = _query.toLowerCase().split(RegExp(r'\s+'));
    final indexes = [
      for (var i = 0; i < _names.length; i++)
        if (terms.every(_names[i].contains)) i,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: EchoBottomSheet(
        title: '歌单内搜索',
        padding: EdgeInsetsDirectional.fromSTEB(
          spacing.md - spacing.xs,
          spacing.xs,
          spacing.md,
          spacing.md,
        ),
        compactHeader: true,
        constrainToAvailableHeight: true,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.65,
          child: Column(
            children: [
              Padding(
                padding: EdgeInsetsDirectional.only(start: spacing.xs),
                child: EchoTextField(
                  controller: _controller,
                  autofocus: true,
                  label: '搜索歌曲、歌手或专辑',
                  isSearch: true,
                  leadingIcon: AppIcons.search,
                  onChanged: (value) => setState(() => _query = value.trim()),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => FocusScope.of(context).unfocus(),
                  trailing: _query.isEmpty
                      ? null
                      : EchoIconButton(
                          icon: AppIcons.close,
                          label: '清空歌单搜索',
                          onPressed: () {
                            _controller.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
              ),
              Expanded(
                child: indexes.isEmpty
                    ? const EchoEmptyState(
                        title: '歌单中没有匹配的歌曲',
                        description: '试试其他歌曲名、歌手或专辑。',
                        icon: AppIcons.fileSearch,
                      )
                    : ListView.builder(
                        key: ValueKey(_query),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: indexes.length,
                        itemBuilder: (context, i) {
                          final index = indexes[i];
                          final song = widget.songs[index];
                          return Row(
                            children: [
                              Expanded(
                                child: SongListItem(
                                  song: song,
                                  index: index,
                                  variant: SongListItemVariant.standard,
                                  contentPadding: EdgeInsetsDirectional.only(
                                    start: spacing.xs,
                                    top: spacing.xs,
                                    bottom: spacing.xs,
                                  ),
                                  onTap: () => Navigator.pop(context, (
                                    index: index,
                                    play: true,
                                  )),
                                ),
                              ),
                              EchoIconButton(
                                label: '定位到第 ${index + 1} 首，${song.title}',
                                icon: AppIcons.locateCurrent,
                                onPressed: () => Navigator.pop(context, (
                                  index: index,
                                  play: false,
                                )),
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
