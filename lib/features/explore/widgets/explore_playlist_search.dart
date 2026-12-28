import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/echo_design.dart';
import '../../../core/utils/toast_notifier.dart';
import '../../../data/models/embed_service_config.dart';
import '../../../data/models/external_playlist.dart';
import '../../../data/models/song.dart';
import '../../../providers/offline_download_provider.dart';
import '../../../providers/playlist_provider.dart';
import '../../../widgets/echo_artwork.dart';
import '../../library/pages/playlist_detail_page.dart';
import '../../offline/pages/offline_download_status_page.dart';
import '../../offline/widgets/import_match_sheet.dart';

String? _neteasePlaylistId(String text) {
  final value = text.trim();
  if (RegExp(r'^\d+$').hasMatch(value)) return value;
  final url = Uri.tryParse(value);
  if (url == null ||
      (url.host != 'music.163.com' && url.host != 'y.music.163.com')) {
    return null;
  }
  final route = url.fragment.isEmpty ? url : Uri.tryParse(url.fragment);
  if (route == null || !route.pathSegments.contains('playlist')) return null;
  final id = route.queryParameters['id'];
  return id != null && RegExp(r'^\d+$').hasMatch(id) ? id : null;
}

String _message(Object error) =>
    error.toString().replaceFirst(RegExp(r'^Exception: '), '');

class ExplorePlaylistSearch extends ConsumerStatefulWidget {
  const ExplorePlaylistSearch({
    super.key,
    required this.query,
    required this.config,
  });

  final String query;
  final EmbedServiceConfig config;

  @override
  ConsumerState<ExplorePlaylistSearch> createState() =>
      _ExplorePlaylistSearchState();
}

class _ExplorePlaylistSearchState extends ConsumerState<ExplorePlaylistSearch> {
  final _items = <ExternalPlaylist>[];
  ExternalPlaylistDetail? _direct;
  bool _loading = false;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.config.isConfigured && widget.query.isNotEmpty) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ref.read(embedServiceClientProvider);
      final id = _neteasePlaylistId(widget.query);
      if (id != null) {
        final detail = await client.getExternalPlaylist(
          config: widget.config,
          id: id,
        );
        if (!mounted) return;
        setState(() {
          _direct = detail;
          _items.add(detail.playlist);
          _hasMore = false;
        });
      } else {
        final page = await client.searchPlaylists(
          config: widget.config,
          query: widget.query,
          offset: _items.length,
        );
        if (!mounted) return;
        setState(() {
          _items.addAll(page.items);
          _hasMore = page.hasMore;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.query.isEmpty) {
      return const EchoEmptyState(
        title: '搜索网易云歌单',
        description: '输入歌单名称，或粘贴网易云歌单链接。',
        icon: AppIcons.playlist,
      );
    }
    if (!widget.config.isConfigured) {
      return const EchoEmptyState(
        title: '连接 Embed 后可搜索歌单',
        description: '在当前音乐库设置中填写 Embed 地址和 API Key。',
        icon: AppIcons.cloudOff,
      );
    }
    if (_items.isEmpty) {
      if (_loading) return const Center(child: CircularProgressIndicator());
      return EchoEmptyState(
        title: _error == null ? '未找到歌单' : '暂时无法搜索歌单',
        description: _error ?? '可以换一个名称或使用歌单链接。',
        icon: AppIcons.playlist,
        actionLabel: _error == null ? null : '重试',
        onAction: _error == null ? null : _load,
      );
    }
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        context.echoPageHorizontalPadding - context.echoSpacing.xs,
        context.echoSpacing.sm,
        context.echoPageHorizontalPadding - context.echoSpacing.xs,
        context.echoShellBottomObstruction + context.echoSpacing.lg,
      ),
      itemCount: _items.length + (_hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _items.length) {
          return EchoButton.ghost(
            label: _loading
                ? '正在加载…'
                : _error == null
                ? '加载更多歌单'
                : '重试加载更多',
            onPressed: _loading ? null : _load,
          );
        }
        final item = _items[index];
        return EchoPressable(
          semanticLabel: '查看歌单 ${item.name}',
          onPressed: () => Navigator.of(context).push(
            EchoPageRoute<void>(
              context: context,
              builder: (_) => ExternalPlaylistPage(
                initial: item,
                config: widget.config,
                cached: _direct,
              ),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.all(context.echoSpacing.xs),
            child: Row(
              children: [
                _PlaylistCover(item: item, size: 54),
                SizedBox(width: context.echoSpacing.sm),
                Expanded(
                  child: _PlaylistText(
                    title: item.name,
                    subtitle: [
                      if (item.creator.isNotEmpty) item.creator,
                      '${item.trackCount} 首',
                    ].join(' · '),
                  ),
                ),
                const Icon(AppIcons.chevronRight),
              ],
            ),
          ),
        );
      },
    );
  }
}

class ExternalPlaylistPage extends ConsumerStatefulWidget {
  const ExternalPlaylistPage({
    super.key,
    required this.initial,
    required this.config,
    this.cached,
  });

  final ExternalPlaylist initial;
  final EmbedServiceConfig config;
  final ExternalPlaylistDetail? cached;

  @override
  ConsumerState<ExternalPlaylistPage> createState() =>
      _ExternalPlaylistPageState();
}

class _ExternalPlaylistPageState extends ConsumerState<ExternalPlaylistPage> {
  late Future<ExternalPlaylistDetail> _detail;
  ExternalPlaylistImport? _import;
  Timer? _poll;
  bool _checking = false;
  bool _submitting = false;
  String? _importError;
  final _busy = <String>{};
  final _queued = <String>{};

  @override
  void initState() {
    super.initState();
    final cached = widget.cached;
    _detail = cached == null ? _fetch() : Future.value(cached);
    unawaited(_refreshImport());
  }

  Future<ExternalPlaylistDetail> _fetch() => ref
      .read(embedServiceClientProvider)
      .getExternalPlaylist(config: widget.config, id: widget.initial.id);

  void _updateImport(ExternalPlaylistImport? value) {
    if (_import?.added != value?.added && (value?.added ?? 0) > 0) {
      ref.invalidate(playlistsProvider);
    }
    setState(() {
      _import = value;
      _importError = null;
    });
    if (value?.running == true) {
      _poll ??= Timer.periodic(
        const Duration(seconds: 5),
        (_) => _refreshImport(),
      );
    } else {
      _poll?.cancel();
      _poll = null;
    }
  }

  Future<void> _refreshImport() async {
    if (!mounted || _checking || _submitting) return;
    _checking = true;
    try {
      final value = await ref
          .read(embedServiceClientProvider)
          .getPlaylistImport(config: widget.config, id: widget.initial.id);
      if (mounted && !_submitting) _updateImport(value);
    } catch (error) {
      if (mounted && !_submitting) {
        setState(() => _importError = _message(error));
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _startImport() async {
    if (_checking || _submitting) return;
    setState(() {
      _submitting = true;
      _importError = null;
    });
    try {
      final result = await ref
          .read(embedServiceClientProvider)
          .importPlaylist(
            config: widget.config,
            id: widget.initial.id,
            retryFailed: _import?.canRetry == true,
          );
      if (mounted) _updateImport(result);
    } catch (error) {
      if (mounted) setState(() => _importError = _message(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _download(Song song) async {
    setState(() => _busy.add(song.id));
    try {
      if (!await confirmLibraryImport(context, song) ||
          !mounted ||
          ref.read(activeEmbedServiceConfigProvider) != widget.config) {
        return;
      }
      await ref
          .read(offlineDownloadServiceProvider)
          .enqueuePreviewSong(
            song: song,
            libraryId: widget.config.libraryId,
            config: widget.config,
          );
      if (!mounted) return;
      setState(() => _queued.add(song.id));
      showImportSubmitted(context);
    } catch (error) {
      if (mounted) {
        ToastNotifier.show(_message(error), kind: EchoMessageKind.error);
      }
    } finally {
      if (mounted) setState(() => _busy.remove(song.id));
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EchoScaffold(
    topBar: EchoTopBar.back(context: context, title: '网易云歌单'),
    body: FutureBuilder<ExternalPlaylistDetail>(
      future: _detail,
      builder: (context, snapshot) {
        final detail = snapshot.data;
        if (snapshot.hasError) {
          return EchoEmptyState(
            title: '无法读取歌单',
            description: _message(snapshot.error!),
            icon: AppIcons.cloudOff,
            actionLabel: '重试',
            onAction: () => setState(() => _detail = _fetch()),
          );
        }
        if (detail == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final state = _import;
        final id = state?.playlistId;
        final subtitle = [
          if (detail.playlist.creator.isNotEmpty) detail.playlist.creator,
          '${detail.songs.length} 首可查看',
          if (detail.unavailable > 0) '${detail.unavailable} 首不可用',
        ].join(' · ');
        return EchoScrollBody(
          builder: (context, view) => ListView.builder(
            padding: EdgeInsets.fromLTRB(
              context.echoPageHorizontalPadding,
              view.top + context.echoSpacing.sm,
              context.echoPageHorizontalPadding,
              context.echoShellBottomObstruction + context.echoSpacing.lg,
            ),
            itemCount: detail.songs.length + 1,
            itemBuilder: (context, index) {
              if (index != 0) {
                final song = detail.songs[index - 1];
                final queued = _queued.contains(song.id);
                return Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: context.echoSpacing.xxs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _PlaylistText(
                          title: song.title,
                          subtitle: song.artist ?? '',
                        ),
                      ),
                      EchoIconButton(
                        icon: queued
                            ? AppIcons.check
                            : AppIcons.downloadOutline,
                        label: queued
                            ? '${song.title}已提交曲库导入'
                            : '导入 ${song.title} 到我的曲库',
                        onPressed: queued || _busy.contains(song.id)
                            ? null
                            : () => _download(song),
                      ),
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _PlaylistCover(item: detail.playlist, size: 88),
                      SizedBox(width: context.echoSpacing.md),
                      Expanded(
                        child: _PlaylistText(
                          title: detail.playlist.name,
                          subtitle: subtitle,
                          large: true,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: context.echoSpacing.md),
                  Wrap(
                    spacing: context.echoSpacing.xs,
                    runSpacing: context.echoSpacing.xs,
                    children: [
                      if (state?.status != 'done')
                        EchoButton.primary(
                          label: _submitting
                              ? '正在提交…'
                              : state?.canRetry == true
                              ? '重试未完成曲目'
                              : '导入整个歌单',
                          onPressed:
                              detail.songs.isEmpty ||
                                  _checking ||
                                  _submitting ||
                                  state?.running == true
                              ? null
                              : _startImport,
                        ),
                      if (id != null && (state?.added ?? 0) > 0)
                        EchoButton.secondary(
                          label: '打开曲库歌单',
                          onPressed: () => Navigator.of(context).push(
                            EchoPageRoute<void>(
                              context: context,
                              builder: (_) =>
                                  PlaylistDetailPage(playlistId: id),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (state != null) ...[
                    SizedBox(height: context.echoSpacing.xs),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        '已加入 ${state.added} / ${state.total} 首'
                        '${state.failed > 0 ? ' · ${state.failed} 首未完成' : ''}'
                        '${state.running ? ' · 正在导入' : ''}',
                        style: context.echoTypography.metadata,
                      ),
                    ),
                  ],
                  if ((_importError ?? state?.error)?.isNotEmpty == true)
                    Text(
                      _importError ?? state!.error!,
                      style: context.echoTypography.metadata,
                    ),
                  SizedBox(height: context.echoSpacing.lg),
                ],
              );
            },
          ),
        );
      },
    ),
  );
}

class _PlaylistCover extends StatelessWidget {
  const _PlaylistCover({required this.item, required this.size});
  final ExternalPlaylist item;
  final double size;

  @override
  Widget build(BuildContext context) => EchoArtwork(
    coverArtId: item.coverUrl.isEmpty ? null : item.coverUrl,
    semanticLabel: '${item.name}的封面',
    size: size,
  );
}

class _PlaylistText extends StatelessWidget {
  const _PlaylistText({
    required this.title,
    required this.subtitle,
    this.large = false,
  });
  final String title;
  final String subtitle;
  final bool large;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: large ? 3 : 2,
        overflow: TextOverflow.ellipsis,
        style: large
            ? context.echoTypography.headline
            : context.echoTypography.body,
      ),
      if (subtitle.isNotEmpty)
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.echoTypography.metadata,
        ),
    ],
  );
}
