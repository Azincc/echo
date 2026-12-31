part of 'song_metadata_edit_page.dart';

class _SongMetadataMatchPage extends ConsumerStatefulWidget {
  const _SongMetadataMatchPage({required this.current});

  final EditableSongMetadata current;

  @override
  ConsumerState<_SongMetadataMatchPage> createState() =>
      _SongMetadataMatchPageState();
}

class _SourceMatches {
  _SourceMatches(this.source, this.query);

  final String source;
  final String query;
  bool loading = false;
  String? message;
  List<Song> songs = const [];
}

class _SongMetadataMatchPageState
    extends ConsumerState<_SongMetadataMatchPage> {
  static const _labels = {
    MetadataSearchDimension.title: '歌名',
    MetadataSearchDimension.album: '专辑',
    MetadataSearchDimension.artist: '歌手',
  };
  late final Map<MetadataSearchDimension, TextEditingController> _inputs;
  final _selected = <MetadataSearchDimension>{};
  final _results = <String, _SourceMatches>{};

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    final artist = current.artist
        .replaceAll('\x00', ', ')
        .replaceAll(' / ', ', ');
    _inputs = {
      MetadataSearchDimension.title: TextEditingController(text: current.title),
      MetadataSearchDimension.album: TextEditingController(text: current.album),
      MetadataSearchDimension.artist: TextEditingController(text: artist),
    };
    if (current.title.trim().isNotEmpty) {
      _selected.add(MetadataSearchDimension.title);
    }
    if (artist.trim().isNotEmpty) _selected.add(MetadataSearchDimension.artist);
    if (_selected.isEmpty) _selected.add(MetadataSearchDimension.title);
  }

  @override
  void dispose() {
    for (final controller in _inputs.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String? get _validation {
    if (_selected.isEmpty) return '请至少勾选一项';
    for (final dimension in _selected) {
      if (_inputs[dimension]!.text.trim().isEmpty) {
        return '请填写${_labels[dimension]}，或取消勾选';
      }
    }
    return null;
  }

  bool get _searching => _results.values.any((group) => group.loading);

  void _search() {
    if (_validation != null || _searching) return;
    FocusScope.of(context).unfocus();
    final query = [
      for (final dimension in _labels.keys)
        if (_selected.contains(dimension)) _inputs[dimension]!.text.trim(),
    ].join(' - ');
    for (final source in _metadataSearchSources) {
      _load(_SourceMatches(source, query));
    }
  }

  Future<void> _load(_SourceMatches group) async {
    if (group.loading) return;
    setState(() {
      _results[group.source] = group;
      group.loading = true;
      group.message = null;
    });
    List<Song> songs = const [];
    String? message;
    try {
      final response = await ref
          .read(externalTrackMediaProvider)
          .searchMetadataCandidates(
            keyword: group.query,
            source: group.source,
            limit: _metadataResultsPerSource,
          );
      final seen = <String>{};
      songs = response
          .where((song) {
            final id = song.previewTrackId?.trim() ?? '';
            return song.title.trim().isNotEmpty &&
                id.isNotEmpty &&
                seen.add(id);
          })
          .take(_metadataResultsPerSource)
          .toList();
      if (songs.isEmpty) {
        message = group.songs.isEmpty ? '没有匹配的歌曲' : '未找到新结果，已保留上次匹配';
      }
    } catch (error) {
      Logger.warnWithTag(
        'METADATA_EDIT',
        'Search failed for ${group.source}',
        error,
      );
      message = group.songs.isEmpty ? '搜索失败，请刷新重试' : '刷新失败，已保留上次匹配';
    }

    // Editing the query detaches both groups, even for an A → B → A search.
    if (!mounted || !identical(_results[group.source], group)) return;
    setState(() {
      group.loading = false;
      group.message = message;
      if (songs.isNotEmpty) group.songs = songs;
    });
  }

  Future<void> _choose(Song song) async {
    // The song is captured by the tapped row, independently of result order.
    final candidate = EditableSongMetadata(
      title: song.title,
      artist: song.artist ?? '',
      album: song.album ?? '',
      trackNumber: song.track ?? 0,
      discNumber: song.discNumber ?? 0,
      year: song.year ?? 0,
      genre: song.genre ?? '',
      coverUrl: song.previewCoverUrl ?? '',
    );
    final changes = <_MetadataFieldKey, String>{};
    for (final field in _metadataFieldOrder) {
      final value = _metadataFieldValue(field, candidate);
      if (value.isNotEmpty &&
          value != _metadataFieldValue(field, widget.current)) {
        changes[field] = value;
      }
    }
    if (changes.isEmpty) {
      showEchoMessage(context, '与当前信息一致');
      return;
    }
    final selected = await showEchoBottomSheet<Map<_MetadataFieldKey, String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          _MatchFieldsSheet(current: widget.current, changes: changes),
    );
    if (mounted && selected != null && selected.isNotEmpty) {
      Navigator.of(context).pop(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final validation = _validation;
    return EchoScaffold(
      topBar: EchoTopBar.back(
        context: context,
        title: '在线匹配',
        subtitle: '在网易云音乐和酷我音乐中搜索',
      ),
      body: SafeArea(
        top: false,
        child: EchoScrollBody(
          builder: (context, view) => SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              context.echoPageHorizontalPadding,
              view.top + spacing.sm,
              context.echoPageHorizontalPadding,
              context.echoShellBottomObstruction + spacing.xl,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final dimension in _labels.keys) ...[
                      _searchField(dimension),
                      SizedBox(height: spacing.sm),
                    ],
                    if (validation != null) ...[
                      Text(validation, style: context.echoTypography.metadata),
                      SizedBox(height: spacing.sm),
                    ],
                    EchoButton.primary(
                      label: _searching ? '搜索中' : '搜索',
                      leadingIcon: _searching
                          ? AppIcons.timer
                          : AppIcons.search,
                      expand: true,
                      onPressed: validation == null && !_searching
                          ? _search
                          : null,
                    ),
                    for (final group in _results.values) ...[
                      SizedBox(height: spacing.lg),
                      _sourceGroup(group),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _searchField(MetadataSearchDimension dimension) {
    final label = _labels[dimension]!;
    final selected = _selected.contains(dimension);
    final colors = context.echoColors;
    return Row(
      children: [
        EchoPressable(
          semanticLabel: '$label搜索维度，${selected ? '已选择' : '未选择'}',
          toggled: selected,
          enableHaptics: true,
          onPressed: () => setState(() {
            if (!_selected.remove(dimension)) _selected.add(dimension);
            _results.clear();
          }),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? AppIcons.checkCircle : AppIcons.radio,
                size: 22,
                color: selected ? colors.accent : colors.muted,
              ),
              SizedBox(width: context.echoSpacing.xs),
              Text(label, style: context.echoTypography.title),
            ],
          ),
        ),
        SizedBox(width: context.echoSpacing.sm),
        Expanded(
          child: EchoTextField(
            controller: _inputs[dimension]!,
            label: label,
            hintText: selected ? '请输入$label' : '未参与搜索',
            isSearch: true,
            enabled: selected,
            deferEditor: EchoPageRoute.isEntering(context),
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(_results.clear),
            onSubmitted: (_) => _search(),
          ),
        ),
      ],
    );
  }

  Widget _sourceGroup(_SourceMatches group) {
    final label = group.source == 'netease' ? '网易云音乐' : '酷我音乐';
    final spacing = context.echoSpacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EchoSectionHeader(
          title: label,
          inlineMinWidth: 200,
          trailing: EchoIconButton(
            icon: group.loading ? AppIcons.timer : AppIcons.refresh,
            label: '刷新$label',
            onPressed: group.loading ? null : () => _load(group),
          ),
        ),
        if (group.message != null)
          Padding(
            padding: EdgeInsets.symmetric(vertical: spacing.sm),
            child: Text(
              group.message!,
              style: context.echoTypography.body.copyWith(
                color: context.echoColors.muted,
              ),
            ),
          ),
        if (group.loading && group.songs.isEmpty)
          EchoSkeleton(height: 76, borderRadius: context.echoRadii.scene),
        if (group.songs.isNotEmpty)
          EchoCanvasGroup.column(
            children: [
              for (final song in group.songs)
                _MatchRow(
                  key: ValueKey((group.source, song.previewTrackId)),
                  song: song,
                  onPressed: () => _choose(song),
                ),
            ],
          ),
      ],
    );
  }
}

class _MatchRow extends StatelessWidget {
  const _MatchRow({super.key, required this.song, required this.onPressed});

  final Song song;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final detail = [
      song.artist?.trim(),
      song.album?.trim(),
      if ((song.year ?? 0) > 0) '${song.year}',
    ].whereType<String>().where((part) => part.isNotEmpty).join(' · ');
    return EchoPressable(
      borderRadius: EchoCanvasGroupSlot.borderRadiusOf(context),
      onPressed: onPressed,
      semanticLabel: [
        song.title,
        if (detail.isNotEmpty) detail,
        '选择字段',
      ].join('，'),
      child: Padding(
        padding: EdgeInsets.all(spacing.sm),
        child: Row(
          children: [
            _NetworkCoverArt(
              url: song.previewCoverUrl ?? '',
              size: 52,
              semanticLabel: '${song.title}封面',
            ),
            SizedBox(width: spacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    style: context.echoTypography.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (detail.isNotEmpty) ...[
                    SizedBox(height: spacing.xxs),
                    Text(
                      detail,
                      style: context.echoTypography.metadata,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(width: spacing.xs),
            EchoIcon(
              AppIcons.chevronRight,
              color: context.echoColors.muted,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

class _MatchFieldsSheet extends StatefulWidget {
  const _MatchFieldsSheet({required this.current, required this.changes});

  final EditableSongMetadata current;
  final Map<_MetadataFieldKey, String> changes;

  @override
  State<_MatchFieldsSheet> createState() => _MatchFieldsSheetState();
}

class _MatchFieldsSheetState extends State<_MatchFieldsSheet> {
  late final _selected = widget.changes.keys.toSet();

  @override
  Widget build(BuildContext context) {
    final spacing = context.echoSpacing;
    final cover = widget.changes[_MetadataFieldKey.coverUrl];
    final allSelected = _selected.length == widget.changes.length;
    return EchoBottomSheet(
      title: '选择要应用的字段',
      constrainToAvailableHeight: true,
      compactHeader: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: EchoButton.ghost(
                      label: allSelected ? '取消全选' : '全选',
                      onPressed: () => setState(() {
                        if (allSelected) {
                          _selected.clear();
                        } else {
                          _selected.addAll(widget.changes.keys);
                        }
                      }),
                    ),
                  ),
                  for (final field in widget.changes.keys) _choice(field),
                ],
              ),
            ),
          ),
          SizedBox(height: spacing.sm),
          _AdaptiveSheetActions(
            secondaryLabel: cover == null ? '取消' : '仅用封面',
            onSecondary: () => Navigator.of(
              context,
            ).pop(cover == null ? null : {_MetadataFieldKey.coverUrl: cover}),
            primaryLabel: '应用 ${_selected.length} 个字段',
            primaryIcon: AppIcons.check,
            onPrimary: _selected.isEmpty
                ? null
                : () => Navigator.of(context).pop({
                    for (final field in _selected)
                      field: widget.changes[field]!,
                  }),
          ),
        ],
      ),
    );
  }

  Widget _choice(_MetadataFieldKey field) {
    final spacing = context.echoSpacing;
    final colors = context.echoColors;
    final selected = _selected.contains(field);
    final current = _metadataFieldValue(field, widget.current);
    final value = widget.changes[field]!;
    final isCover = field == _MetadataFieldKey.coverUrl;
    final label = isCover ? '封面' : _metadataFieldLabel(field);
    return EchoPressable(
      semanticLabel: isCover
          ? '替换封面'
          : '$label，${current.isEmpty ? '未填写' : current}，改为$value',
      toggled: selected,
      onPressed: () => setState(() {
        if (!_selected.remove(field)) _selected.add(field);
      }),
      child: Padding(
        padding: EdgeInsets.symmetric(
          vertical: spacing.sm,
          horizontal: spacing.xs,
        ),
        child: Row(
          children: [
            Icon(
              selected ? AppIcons.checkCircle : AppIcons.radio,
              color: selected ? colors.accent : colors.muted,
              size: 22,
            ),
            SizedBox(width: spacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.echoTypography.metadata),
                  SizedBox(height: spacing.xxs),
                  if (isCover)
                    _NetworkCoverArt(
                      url: value,
                      size: 76,
                      semanticLabel: '候选封面',
                    )
                  else ...[
                    if (current.isNotEmpty)
                      Text(
                        current,
                        style: context.echoTypography.metadata.copyWith(
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    Text(value, style: context.echoTypography.title),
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
