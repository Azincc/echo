import 'dart:async';

import '../../core/utils/logger.dart';
import '../../data/models/embed_service_config.dart';
import '../../data/models/song.dart';
import '../../data/sources/remote/embed_service_client.dart';

/// 离线下载服务 — 所有任务状态从服务端获取，不在本地持久化
class OfflineDownloadService {
  static const _logTag = 'OFFLINE_DL';
  final EmbedServiceClient _embedClient;

  /// 当前任务列表（从服务端获取）
  List<EmbedJobStatus> _jobs = [];
  EmbedJobPage? _recentPage;
  final _jobsController = StreamController<List<EmbedJobStatus>>.broadcast();

  Timer? _pollTimer;
  Future<bool>? _refreshing;
  int _refreshSequence = 0;
  int _lastAppliedRefresh = 0;
  EmbedServiceConfig? _lastConfig;

  OfflineDownloadService({required EmbedServiceClient embedClient})
    : _embedClient = embedClient;

  Stream<List<EmbedJobStatus>> get jobsStream async* {
    yield List.unmodifiable(_jobs);
    yield* _jobsController.stream;
  }

  List<EmbedJobStatus> get jobs => List.unmodifiable(_jobs);
  Map<String, int>? get statusCounts => _recentPage?.statusCounts;

  EmbedJobPage? cachedPage(int offset, int limit) {
    final recent = _recentPage;
    if (recent == null ||
        (recent.hasMore && offset + limit > recent.jobs.length)) {
      return null;
    }
    final jobs = recent.jobs.skip(offset).take(limit).toList();
    return EmbedJobPage(
      jobs: jobs,
      total: recent.total,
      hasMore: recent.hasMore || offset + jobs.length < recent.jobs.length,
      statusCounts: recent.statusCounts,
    );
  }

  /// 测试连接
  Future<void> testConnection(EmbedServiceConfig config) async {
    if (!config.isConfigured) {
      throw Exception('请先完整填写 Embed Service 地址与 API Key');
    }
    Logger.infoWithTag(_logTag, 'testConnection url=${config.baseUrl}');
    await _embedClient.testConnection(config);
    Logger.infoWithTag(_logTag, 'testConnection success url=${config.baseUrl}');
  }

  /// 提交下载任务
  Future<void> enqueuePreviewSong({
    required Song song,
    required String libraryId,
    required EmbedServiceConfig config,
    bool force = false,
    bool refreshAfterSubmit = true,
  }) async {
    final source = (song.previewSource ?? '').trim();
    final trackId = (song.previewTrackId ?? '').trim();
    Logger.infoWithTag(
      _logTag,
      'enqueue start library=$libraryId source=$source track=$trackId title="${song.title}" force=$force',
    );

    if (!config.isEnabledAndConfigured ||
        config != _lastConfig ||
        _jobsController.isClosed) {
      throw Exception('当前音乐库未启用此 Embed Service');
    }

    if (!song.isPreview) {
      throw Exception('仅支持将试听歌曲加入离线队列');
    }

    if (source.isEmpty || trackId.isEmpty) {
      throw Exception('试听歌曲缺少必要元数据（source/trackId）');
    }

    final jobId = await _embedClient.submitJob(
      config: config,
      source: source,
      trackId: trackId,
      libraryId: config.libraryId,
      quality: 'best',
      force: force,
      picId: song.previewPicId,
      lyricId: song.previewLyricId,
      title: song.title,
      artist: song.artist,
      album: song.album,
      trackNumber: song.track,
      year: song.year,
    );

    Logger.infoWithTag(
      _logTag,
      'enqueue success jobId=$jobId source=$source track=$trackId',
    );

    // 提交后立即刷新列表
    if (refreshAfterSubmit) {
      await refreshNow(config: config, expectActivity: true);
    }
  }

  /// 从服务端拉取最新任务列表
  Future<bool> refreshNow({
    EmbedServiceConfig? config,
    bool expectActivity = false,
    bool joinPending = false,
  }) {
    final cfg = config ?? _lastConfig;
    if (cfg == null || cfg != _lastConfig || _jobsController.isClosed) {
      return Future.value(false);
    }
    final pending = _refreshing;
    if (joinPending && pending != null) return pending;
    final request = ++_refreshSequence;
    return _refreshing = _refresh(cfg, request, expectActivity).whenComplete(
      () {
        if (request == _refreshSequence) _refreshing = null;
      },
    );
  }

  Future<bool> _refresh(
    EmbedServiceConfig cfg,
    int request,
    bool expectActivity,
  ) async {
    final retryOnError = expectActivity || _pollTimer != null;
    _pollTimer?.cancel();
    _pollTimer = null;
    try {
      final page = await _embedClient.listJobsPage(
        config: cfg,
        includeCounts: true,
      );
      if (_jobsController.isClosed || request < _lastAppliedRefresh) {
        return false;
      }
      _lastAppliedRefresh = request;
      _jobs = page.jobs;
      _recentPage = page;
      _emit();

      Logger.debugWithTag(
        _logTag,
        'refreshed ${_jobs.length} jobs from server',
      );

      final counts = page.statusCounts;
      final hasActive = counts == null
          ? _jobs.any(
              (job) => EmbedJobStatus.pollingStatuses.contains(job.status),
            )
          : EmbedJobStatus.pollingStatuses.any(
              (state) => (counts[state] ?? 0) > 0,
            );
      if (hasActive) {
        _startPolling();
      } else {
        _pollTimer?.cancel();
        _pollTimer = null;
      }
      return true;
    } catch (e) {
      if (retryOnError &&
          request == _refreshSequence &&
          !_jobsController.isClosed) {
        _startPolling();
      }
      Logger.warnWithTag(_logTag, 'refresh jobs failed', e);
      return false;
    }
  }

  EmbedServiceConfig get _taskConfig {
    final cfg = _lastConfig;
    if (cfg == null || _jobsController.isClosed) {
      throw Exception('Embed Service 未配置');
    }
    return cfg;
  }

  Future<void> pauseTask(String jobId) async {
    await _embedClient.pauseJob(config: _taskConfig, jobId: jobId);
    await refreshNow();
  }

  Future<void> resumeTask(String jobId) async {
    await _embedClient.resumeJob(config: _taskConfig, jobId: jobId);
    await refreshNow(expectActivity: true);
  }

  /// 重试失败的任务
  Future<void> retryTask(String jobId) async {
    Logger.infoWithTag(_logTag, 'retry task jobId=$jobId');
    await _embedClient.retryJob(config: _taskConfig, jobId: jobId);
    await refreshNow(expectActivity: true);
  }

  /// 取消任务
  Future<void> cancelTask(String jobId) async {
    Logger.infoWithTag(_logTag, 'cancel task jobId=$jobId');
    await _embedClient.cancelJob(config: _taskConfig, jobId: jobId);
    await refreshNow();
  }

  /// 删除单个任务
  Future<void> deleteTask(String jobId) async {
    Logger.infoWithTag(_logTag, 'delete task jobId=$jobId');
    await _embedClient.deleteJob(config: _taskConfig, jobId: jobId);
    await refreshNow();
  }

  /// 批量删除任务
  Future<void> batchDeleteTasks(List<String> jobIds) async {
    Logger.infoWithTag(_logTag, 'batch delete ${jobIds.length} tasks');
    await _embedClient.batchDeleteJobs(config: _taskConfig, jobIds: jobIds);
    await refreshNow();
  }

  /// 绑定当前库并读取服务端已有任务，有活跃任务时持续轮询。
  void setConfig(EmbedServiceConfig config) {
    final next = config.isEnabledAndConfigured ? config : null;
    if (_jobsController.isClosed || _lastConfig == next) return;
    _pollTimer?.cancel();
    _pollTimer = null;
    _refreshing = null;
    _lastConfig = next;
    _lastAppliedRefresh = ++_refreshSequence;
    _recentPage = null;
    _jobs = [];
    _emit();
    if (next != null) unawaited(refreshNow());
  }

  void _startPolling() {
    if (_jobsController.isClosed) return;
    _pollTimer ??= Timer(const Duration(seconds: 3), () => refreshNow());
  }

  void _emit() {
    _jobsController.add(List.unmodifiable(_jobs));
  }

  void dispose() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _jobsController.close();
  }
}
