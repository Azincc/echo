import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../data/models/song.dart';
import '../../../widgets/song_list_item.dart';

class SongListViewportRow extends StatefulWidget {
  const SongListViewportRow({
    super.key,
    required this.song,
    required this.index,
    required this.contentPadding,
    required this.onTap,
    required this.onLongPress,
    required this.coverRange,
  });

  final Song song;
  final int index;
  final EdgeInsetsGeometry contentPadding;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final ValueListenable<({int start, int end})> coverRange;

  @override
  State<SongListViewportRow> createState() => _SongListViewportRowState();
}

class _SongListViewportRowState extends State<SongListViewportRow> {
  late bool _loadArtwork;

  bool get _inRange {
    final range = widget.coverRange.value;
    return widget.index >= range.start && widget.index <= range.end;
  }

  @override
  void initState() {
    super.initState();
    _loadArtwork = _inRange;
    widget.coverRange.addListener(_onRangeChanged);
  }

  @override
  void didUpdateWidget(SongListViewportRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverRange != widget.coverRange) {
      oldWidget.coverRange.removeListener(_onRangeChanged);
      widget.coverRange.addListener(_onRangeChanged);
    }
    if (oldWidget.song.id != widget.song.id ||
        oldWidget.song.artworkReference != widget.song.artworkReference) {
      _loadArtwork = false;
    }
    _loadArtwork = _loadArtwork || _inRange;
  }

  void _onRangeChanged() {
    // Keep a mounted row's image when scrolling past it and back.
    if (!_loadArtwork && _inRange) setState(() => _loadArtwork = true);
  }

  @override
  void dispose() {
    widget.coverRange.removeListener(_onRangeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SongListItem(
    song: widget.song,
    index: widget.index,
    variant: SongListItemVariant.standard,
    loadArtwork: _loadArtwork,
    contentPadding: widget.contentPadding,
    onTap: widget.onTap,
    onLongPress: widget.onLongPress,
  );
}
