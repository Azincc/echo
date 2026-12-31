import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/logger.dart';
import '../../../data/models/embed_service_config.dart';
import '../../../data/models/song.dart';
import '../../../data/sources/remote/embed_service_client.dart';
import '../../../providers/gd_music_provider.dart';
import '../../../providers/music_provider.dart';
import '../../../providers/offline_download_provider.dart';
import '../../../providers/player_provider.dart';
import '../../../widgets/cover_art_image.dart';

part 'song_metadata_draft.dart';
part 'song_metadata_match_page.dart';
part 'song_metadata_sheets.dart';

const List<String> _metadataSearchSources = <String>['netease', 'kuwo'];
const int _metadataResultsPerSource = 3;

class SongMetadataEditPage extends ConsumerStatefulWidget {
  final Song song;

  const SongMetadataEditPage({super.key, required this.song});

  @override
  ConsumerState<SongMetadataEditPage> createState() =>
      _SongMetadataEditPageState();
}

class _SongMetadataEditPageState extends ConsumerState<SongMetadataEditPage> {
  static const _logTag = 'METADATA_EDIT';
  final _formKey = GlobalKey<FormState>();
  static const _primaryFields = [
    _MetadataFieldKey.title,
    _MetadataFieldKey.artist,
    _MetadataFieldKey.album,
    _MetadataFieldKey.albumArtist,
  ];
  static const _numbers = [
    _MetadataFieldKey.trackNumber,
    _MetadataFieldKey.discNumber,
    _MetadataFieldKey.year,
  ];
  static const _staged = [
    ..._primaryFields,
    ..._numbers,
    _MetadataFieldKey.genre,
  ];
  static const _extra = [
    _MetadataFieldKey.composer,
    _MetadataFieldKey.label,
    _MetadataFieldKey.comment,
  ];

  final _editorStage = ValueNotifier(0);
  late final _MetadataDraft _draft;
  late final EmbedServiceConfig _config;
  var _changes = <_MetadataFieldKey>{};
  bool _started = false;
  bool _reading = false;
  bool _libraryOnly = true;
  bool _showMore = false;
  bool _showLyrics = false;
  bool _isSubmitting = false;
  MetadataApplyJobStatus? _jobStatus;

  bool get _hasPath => (widget.song.path ?? '').trim().isNotEmpty;
  bool get _dirty => _changes.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _draft = _MetadataDraft(widget.song);
    _config = ref.read(activeEmbedServiceConfigProvider);
    if (_hasPath && _config.isEnabledAndConfigured) {
      _reading = true;
      unawaited(_readTags());
    }
  }

  Future<void> _readTags() async {
    EditableSongMetadata? file;
    try {
      file = await ref
          .read(embedServiceClientProvider)
          .readCurrentMetadata(config: _config, song: widget.song);
    } catch (error) {
      Logger.warnWithTag(
        _logTag,
        'reading tags failed, using library metadata',
        error,
      );
    }
    if (!mounted) return;
    setState(() {
      _reading = false;
      _libraryOnly = file == null;
      if (file case final tags?) _draft.mergeFile(tags);
      _changes = _draft.changes;
    });
  }

  // Show editable previews during navigation. Attach at most one native
  // editor each frame after the transition, or immediately when tapped.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || EchoPageRoute.isEntering(context)) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback(_advanceEditors);
  }

  void _advanceEditors(Duration _) {
    if (!mounted || !_hasPath) return;
    _editorStage.value++;
    if (_editorStage.value < _staged.length) {
      WidgetsBinding.instance.addPostFrameCallback(_advanceEditors);
    }
  }

  @override
  void dispose() {
    _editorStage.dispose();
    _draft.dispose();
    super.dispose();
  }

  void _updateChanges() {
    final next = _draft.changes;
    if (!setEquals(next, _changes)) setState(() => _changes = next);
  }

  void _apply(Map<_MetadataFieldKey, String> edits) {
    if (!mounted || edits.isEmpty) return;
    setState(() {
      for (final entry in edits.entries) {
        _draft[entry.key].text = entry.value;
      }
      _changes = _draft.changes;
    });
  }

  Future<void> _match() async {
    FocusScope.of(context).unfocus();
    final current = _draft.metadata();
    final result = await Navigator.of(context).push(
      EchoPageRoute<Map<_MetadataFieldKey, String>>(
        context: context,
        builder: (_) => _SongMetadataMatchPage(current: current),
      ),
    );
    if (!mounted || result == null || result.isEmpty) return;
    _apply(result);
    showEchoMessage(context, '已填入 ${result.length} 项，保存后生效');
  }

  Future<void> _editCover() async {
    FocusScope.of(context).unfocus();
    final url = await showEchoBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CoverSheet(
        artwork: widget.song.artworkReference,
        url: _draft.value(_MetadataFieldKey.coverUrl),
      ),
    );
    if (url != null) _apply({_MetadataFieldKey.coverUrl: url});
  }

  Future<void> _review() async {
    FocusScope.of(context).unfocus();
    await showEchoBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (_, redraw) => _ChangesSheet(
          draft: _draft,
          onRestore: (key) {
            _draft.restore(key);
            _updateChanges();
            if (_dirty) {
              redraw(() {});
            } else {
              Navigator.pop(sheet);
            }
          },
        ),
      ),
    );
  }

  Future<bool> _confirm({
    required String title,
    required String description,
    required String action,
    bool destructive = true,
  }) async {
    FocusScope.of(context).unfocus();
    return await showEchoBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          builder: (sheet) => EchoBottomSheet(
            title: title,
            subtitle: description,
            child: _AdaptiveSheetActions(
              secondaryLabel: '继续编辑',
              onSecondary: () => Navigator.pop(sheet, false),
              primaryLabel: action,
              primaryDestructive: destructive,
              onPrimary: () => Navigator.pop(sheet, true),
            ),
          ),
        ) ??
        false;
  }

  Future<void> _restoreAll() async {
    final restore = await _confirm(
      title: '恢复全部原值？',
      description: '将撤销这次编辑的 ${_changes.length} 项更改。',
      action: '全部恢复',
    );
    if (!mounted || !restore) return;
    for (final key in _changes) {
      _draft.restore(key);
    }
    _updateChanges();
  }

  Future<void> _handlePop(bool didPop, bool? result) async {
    if (didPop) return;
    if (_isSubmitting) {
      showEchoMessage(context, '正在写入音频文件，请稍候');
      return;
    }
    if (!_dirty) return;
    final discard = await _confirm(
      title: '放弃未保存的更改？',
      description: '还有 ${_changes.length} 项更改未写入文件。',
      action: '放弃并退出',
    );
    if (mounted && discard) await _close(result);
  }

  Future<void> _close(bool? result) async {
    setState(() {
      _changes = {};
      _isSubmitting = false;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop(result);
  }

  Future<void> _submit() async {
    if (_reading || _isSubmitting || !_dirty) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      showEchoMessage(context, '请检查标出的字段', kind: EchoMessageKind.warning);
      return;
    }
    if (!_config.isEnabledAndConfigured ||
        _config != ref.read(activeEmbedServiceConfigProvider)) {
      showEchoMessage(context, '音乐库配置已变更，请重新打开歌曲', kind: EchoMessageKind.error);
      return;
    }
    final metadata = _draft.metadata(forWrite: true);
    final clears = metadata.clearFields.map(
      (name) => _metadataFieldLabel(_MetadataFieldKey.values.byName(name)),
    );
    final warnings = [
      if (clears.isNotEmpty) '将清空${clears.join('、')}。',
      if (metadata.clearFields.contains('lyrics')) '同名 .lrc 歌词文件也会被删除。',
      if (metadata.lyrics.isNotEmpty) '将同步写入内嵌歌词和同名 .lrc 文件，已有内容会被替换。',
    ];
    if (warnings.isNotEmpty) {
      final confirmed = await _confirm(
        title: '确认保存更改？',
        description: warnings.join('\n'),
        action: '确认保存',
        destructive: clears.isNotEmpty,
      );
      if (!mounted || !confirmed) return;
    }

    setState(() {
      _isSubmitting = true;
      _jobStatus = null;
    });
    try {
      final repository = ref.read(musicRepositoryProvider);
      final latest = await repository?.getSong(widget.song.id);
      if (!mounted) return;
      if (ref.read(activeEmbedServiceConfigProvider) != _config ||
          (repository != null &&
              (latest == null ||
                  latest.id != widget.song.id ||
                  latest.path?.trim() != widget.song.path?.trim()))) {
        showEchoMessage(
          context,
          '无法确认歌曲路径，请重新打开歌曲后再试',
          kind: EchoMessageKind.error,
        );
        return;
      }
      final client = ref.read(embedServiceClientProvider);
      final jobId = await client.applyMetadata(
        config: _config,
        song: widget.song,
        metadata: metadata,
      );
      for (var attempt = 0; mounted && attempt < 90; attempt++) {
        final status = await client.getMetadataJobStatus(
          config: _config,
          jobId: jobId,
        );
        if (!mounted) return;
        if (status.isFailed) {
          showEchoMessage(
            context,
            status.error ?? '元数据修改失败',
            kind: EchoMessageKind.error,
          );
          return;
        }
        if (status.isDone) {
          var refreshFailed = status.message?.contains('scan failed') ?? false;
          try {
            await _refreshViews();
          } catch (error) {
            refreshFailed = true;
            Logger.warnWithTag(
              _logTag,
              'refresh after metadata write failed',
              error,
            );
          }
          if (!mounted) return;
          showEchoMessage(
            context,
            refreshFailed ? '文件已更新，请稍后刷新音乐库' : '元数据已保存',
            kind: refreshFailed
                ? EchoMessageKind.warning
                : EchoMessageKind.success,
          );
          await _close(true);
          return;
        }
        setState(() => _jobStatus = status);
        await Future<void>.delayed(const Duration(seconds: 2));
      }
      if (mounted) {
        showEchoMessage(
          context,
          '任务仍在处理中，请稍后查看',
          kind: EchoMessageKind.warning,
        );
      }
    } catch (error) {
      Logger.warnWithTag(_logTag, 'metadata write failed', error);
      if (mounted) {
        showEchoMessage(context, '保存失败，$error', kind: EchoMessageKind.error);
      }
    } finally {
      if (mounted && _isSubmitting) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _refreshViews() async {
    ref.invalidate(allSongsProvider);
    ref.invalidate(randomSongsProvider);
    if (widget.song.albumId != null && widget.song.albumId!.trim().isNotEmpty) {
      ref.invalidate(albumDetailProvider(widget.song.albumId!));
    }
    if (widget.song.artistId != null &&
        widget.song.artistId!.trim().isNotEmpty) {
      ref.invalidate(artistDetailProvider(widget.song.artistId!));
    }
    await ref.read(playerProvider.notifier).refreshSongMetadata(widget.song.id);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<bool>(
      canPop: !_dirty && !_isSubmitting,
      onPopInvokedWithResult: _handlePop,
      child: EchoScaffold(
        resizeToAvoidBottomInset: false,
        topBar: EchoTopBar.back(
          context: context,
          title: '修改元数据',
          actions: [
            EchoButton.ghost(
              label: '恢复',
              semanticLabel: '恢复全部原值',
              leadingIcon: AppIcons.restorePlayback,
              pill: true,
              onPressed: _dirty && !_isSubmitting && !_reading
                  ? _restoreAll
                  : null,
            ),
          ],
        ),
        body: _hasPath
            ? _editor(context)
            : const EchoErrorState(
                title: '无法修改元数据',
                description: '当前歌曲缺少文件路径，请刷新音乐库后重试。',
              ),
        bottomBar: _hasPath ? _saveBar(context) : null,
      ),
    );
  }

  Widget _editor(BuildContext context) {
    final spacing = context.echoSpacing;
    final pad = context.echoPageHorizontalPadding;
    final colors = context.echoColors;
    final glass = EchoGlass.qualityOf(context) != null;
    return SafeArea(
      top: false,
      bottom: false,
      child: EchoScrollBody(
        builder: (context, view) => DecoratedBox(
          decoration: BoxDecoration(
            gradient: glass
                ? RadialGradient(
                    center: const Alignment(-.65, -.65),
                    radius: 1.18,
                    colors: [
                      colors.accent.withValues(alpha: .12),
                      colors.accent.withValues(alpha: 0),
                    ],
                  )
                : null,
          ),
          child: SingleChildScrollView(
            key: const ValueKey('song-metadata-editor-scroll'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              pad,
              view.top + spacing.sm,
              pad,
              spacing.lg,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: Form(
                  key: _formKey,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide =
                          constraints.maxWidth >= 740 &&
                          MediaQuery.textScalerOf(context).scale(1) <= 1.3;
                      final identity = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _songHeader(context),
                          SizedBox(height: spacing.lg),
                          _group('基本信息', [
                            for (final field in _primaryFields) _field(field),
                          ]),
                        ],
                      );
                      final details = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _group('发行信息', [
                            _numberFields(),
                            _field(_MetadataFieldKey.genre),
                          ]),
                          SizedBox(height: spacing.md),
                          _expandable(
                            title: '歌词',
                            icon: AppIcons.lyrics,
                            expanded: _showLyrics,
                            subtitle:
                                _draft.value(_MetadataFieldKey.lyrics).isEmpty
                                ? '添加歌词'
                                : '查看或编辑歌词',
                            fields: const [_MetadataFieldKey.lyrics],
                            toggle: () =>
                                setState(() => _showLyrics = !_showLyrics),
                          ),
                          SizedBox(height: spacing.sm),
                          _expandable(
                            title: '更多信息',
                            icon: AppIcons.editNote,
                            expanded: _showMore,
                            subtitle: '作曲、厂牌、备注',
                            fields: _extra,
                            toggle: () =>
                                setState(() => _showMore = !_showMore),
                          ),
                        ],
                      );
                      if (wide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: identity),
                            SizedBox(width: spacing.lg),
                            Expanded(child: details),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          identity,
                          SizedBox(height: spacing.md),
                          details,
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _songHeader(BuildContext context) {
    final spacing = context.echoSpacing;
    final typography = context.echoTypography;
    final url = _draft.value(_MetadataFieldKey.coverUrl);
    final compact = MediaQuery.sizeOf(context).width < 360;
    final size = compact ? 92.0 : 112.0;
    final title = _draft.original(_MetadataFieldKey.title);
    final artist = _draft.original(_MetadataFieldKey.artist);
    return Row(
      children: [
        Stack(
          children: [
            Padding(
              padding: EdgeInsets.only(right: spacing.xs, bottom: spacing.xs),
              child: EchoPressable(
                semanticLabel: '查看和更换封面',
                onPressed: _isSubmitting ? null : _editCover,
                borderRadius: context.echoRadii.surface,
                child: _SongArtwork(
                  artwork: widget.song.artworkReference,
                  url: url,
                  size: size,
                ),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: EchoGlassOrb(
                label: '更换封面',
                selected: url.isNotEmpty,
                icon: AppIcons.image,
                onPressed: _isSubmitting ? null : _editCover,
              ),
            ),
          ],
        ),
        SizedBox(width: spacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.isEmpty ? widget.song.title : title,
                style: typography.headline,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (artist.isNotEmpty) ...[
                SizedBox(height: spacing.xxs),
                Text(
                  artist,
                  style: typography.body.copyWith(
                    color: context.echoColors.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              SizedBox(height: spacing.sm),
              EchoButton.secondary(
                label: '在线匹配',
                leadingIcon: AppIcons.search,
                onPressed: _isSubmitting || _reading ? null : _match,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _group(String title, List<Widget> fields) {
    final spacing = context.echoSpacing;
    return _MetadataPanel(
      child: Padding(
        padding: EdgeInsets.all(spacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: context.echoTypography.title),
            ),
            for (final field in fields) ...[
              SizedBox(height: spacing.sm),
              field,
            ],
          ],
        ),
      ),
    );
  }

  Widget _expandable({
    required String title,
    required IconData icon,
    required bool expanded,
    required String subtitle,
    required List<_MetadataFieldKey> fields,
    required VoidCallback toggle,
  }) {
    final spacing = context.echoSpacing;
    final changed = fields.any(_changes.contains);
    return EchoCanvasGroup.column(
      children: [
        EchoActionRow(
          title: title,
          subtitle: changed
              ? '已修改'
              : expanded
              ? null
              : subtitle,
          icon: icon,
          iconColor: changed ? context.echoColors.accent : null,
          onPressed: _isSubmitting ? null : toggle,
          trailing: Icon(
            expanded ? AppIcons.chevronUp : AppIcons.chevronDown,
            color: context.echoColors.muted,
          ),
        ),
        if (expanded)
          Padding(
            padding: EdgeInsets.fromLTRB(spacing.md, 0, spacing.md, spacing.md),
            child: Column(
              children: [
                for (final key in fields) ...[
                  if (key != fields.first) SizedBox(height: spacing.sm),
                  _field(key),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _numberFields() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = context.echoSpacing.xs;
        final fields = [for (final key in _numbers) _field(key)];
        final scale = MediaQuery.textScalerOf(context).scale(1);
        if (constraints.maxWidth < 268 * scale) {
          return Column(
            children: [
              for (final field in fields) ...[
                if (field != fields.first) SizedBox(height: gap),
                field,
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final field in fields) ...[
              if (field != fields.first) SizedBox(width: gap),
              Expanded(child: field),
            ],
          ],
        );
      },
    );
  }

  Widget _field(_MetadataFieldKey key) {
    final slot = _staged.indexOf(key);
    final number = _numbers.contains(key);
    final lyrics = key == _MetadataFieldKey.lyrics;
    final multiline = lyrics || key == _MetadataFieldKey.comment;
    final label = _metadataFieldLabel(key);
    Widget buildField(bool defer) => EchoTextField(
      controller: _draft[key],
      label: label,
      hintText: number ? '—' : '填写$label',
      helperText: lyrics ? '保存时同步更新音频内嵌歌词和同名 .lrc 文件。' : null,
      enabled: !_isSubmitting,
      deferEditor: defer,
      keyboardType: number
          ? TextInputType.number
          : multiline
          ? TextInputType.multiline
          : TextInputType.text,
      textInputAction: multiline
          ? TextInputAction.newline
          : key == _MetadataFieldKey.genre
          ? TextInputAction.done
          : TextInputAction.next,
      minLines: lyrics
          ? 6
          : multiline
          ? 2
          : 1,
      maxLines: lyrics
          ? 12
          : multiline
          ? 4
          : 1,
      onChanged: (_) => _updateChanges(),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      validator: (raw) {
        final value = raw?.trim() ?? '';
        if (key == _MetadataFieldKey.title || key == _MetadataFieldKey.artist) {
          return value.isEmpty ? '请输入$label' : null;
        }
        if (number && value.isNotEmpty) {
          final n = int.tryParse(value, radix: 10);
          if (n == null || n <= 0) return '请输入正整数';
          if (key == _MetadataFieldKey.year && n > 9999) return '年份不能超过四位';
        }
        return null;
      },
    );
    return Stack(
      children: [
        if (slot < 0)
          buildField(false)
        else
          _StagedEditorGate(
            stage: _editorStage,
            slot: slot,
            builder: (_, defer) => buildField(defer),
          ),
        if (_changes.contains(key))
          PositionedDirectional(
            end: context.echoSpacing.xxs,
            top: context.echoSpacing.xxs,
            child: Semantics(
              label: '$label已修改',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: context.echoColors.accent,
                  shape: BoxShape.circle,
                ),
                child: const SizedBox.square(dimension: 8),
              ),
            ),
          ),
      ],
    );
  }

  Widget _saveBar(BuildContext context) {
    final spacing = context.echoSpacing;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final status = _isSubmitting
        ? _jobStatus?.statusDisplayName ?? '正在提交'
        : _reading
        ? '正在读取标签'
        : _dirty
        ? '已修改 ${_changes.length} 项'
        : _libraryOnly
        ? '使用音乐库信息'
        : '未修改';
    final canReview = _dirty && !_isSubmitting && !_reading;
    return Padding(
      padding: EdgeInsets.only(
        bottom: (inset - context.echoShellBottomObstruction).clamp(0.0, inset),
      ),
      child: SafeArea(
        top: false,
        minimum: EdgeInsets.symmetric(
          horizontal: context.echoPageHorizontalPadding,
          vertical: spacing.xs,
        ),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: EchoGlassSurface(
              color: context.echoColors.surface,
              kind: EchoGlassKind.sheet,
              radius: 32,
              child: Padding(
                padding: EdgeInsets.all(spacing.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: canReview
                          ? EchoButton.ghost(
                              label: status,
                              trailingIcon: AppIcons.chevronUp,
                              pill: true,
                              onPressed: _review,
                            )
                          : Text(
                              status,
                              textAlign: TextAlign.center,
                              style: context.echoTypography.metadata,
                            ),
                    ),
                    Expanded(
                      child: EchoButton.primary(
                        label: _isSubmitting ? '正在保存' : '保存修改',
                        leadingIcon: _isSubmitting ? null : AppIcons.save,
                        expand: true,
                        enableHaptics: true,
                        onPressed: canReview ? _submit : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetadataPanel extends StatelessWidget {
  const _MetadataPanel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.echoColors;
    return EchoGlassSurface(
      color:
          colors.surface == Colors.black && EchoGlass.qualityOf(context) != null
          ? EchoColors.nightSurface
          : colors.surface,
      kind: EchoGlassKind.sheet,
      radius: context.echoRadii.scene.topLeft.x,
      clip: true,
      child: child,
    );
  }
}

class _StagedEditorGate extends StatefulWidget {
  const _StagedEditorGate({
    required this.stage,
    required this.slot,
    required this.builder,
  });

  final ValueListenable<int> stage;
  final int slot;
  final Widget Function(BuildContext context, bool deferEditor) builder;

  @override
  State<_StagedEditorGate> createState() => _StagedEditorGateState();
}

class _StagedEditorGateState extends State<_StagedEditorGate> {
  late bool _active = widget.stage.value > widget.slot;

  @override
  void initState() {
    super.initState();
    if (!_active) widget.stage.addListener(_handleStage);
  }

  @override
  void didUpdateWidget(covariant _StagedEditorGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stage != widget.stage || oldWidget.slot != widget.slot) {
      oldWidget.stage.removeListener(_handleStage);
      _active = widget.stage.value > widget.slot;
      if (!_active) widget.stage.addListener(_handleStage);
    }
  }

  void _handleStage() {
    if (_active || widget.stage.value <= widget.slot) return;
    widget.stage.removeListener(_handleStage);
    if (mounted) setState(() => _active = true);
  }

  @override
  void dispose() {
    widget.stage.removeListener(_handleStage);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, !_active);
}
