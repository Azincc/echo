import 'dart:convert';

import 'package:dio/dio.dart';

import '../../models/embed_service_config.dart';
import '../../models/external_playlist.dart';
import '../../models/song.dart';
import 'gd_music_api_client.dart';

/// Embed Service 任务状态
class EmbedJobStatus {
  final String jobId;
  final String status;
  final String? title;
  final String? artist;
  final String? album;
  final String? source;
  final String? trackId;
  final String? libraryId;
  final int? progress; // 0-100
  final String? message;
  final String? error;
  final int? totalBytes;
  final int? completedBytes;
  final String? filePath;
  final int? fileSize;
  final DateTime createdAt;
  final DateTime updatedAt;

  const EmbedJobStatus({
    required this.jobId,
    required this.status,
    this.title,
    this.artist,
    this.album,
    this.source,
    this.trackId,
    this.libraryId,
    this.progress,
    this.message,
    this.error,
    this.totalBytes,
    this.completedBytes,
    this.filePath,
    this.fileSize,
    required this.createdAt,
    required this.updatedAt,
  });

  factory EmbedJobStatus.fromJson(Map<String, dynamic> json) {
    return EmbedJobStatus(
      jobId: json['id'] as String? ?? json['job_id'] as String? ?? '',
      status: json['status'] as String? ?? 'unknown',
      title: json['title'] as String?,
      artist: json['artist'] as String?,
      album: json['album'] as String?,
      source: json['source'] as String?,
      trackId: json['track_id'] as String?,
      libraryId: json['library_id'] as String?,
      progress: json['progress'] as int?,
      message: json['message'] as String?,
      error: json['error'] as String?,
      totalBytes: json['total_bytes'] as int?,
      completedBytes: json['completed_bytes'] as int?,
      filePath: json['file_path'] as String?,
      fileSize: json['file_size'] as int?,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  static const pausableStatuses = {'queued', 'resolving', 'downloading'};
  static const pollingStatuses = {
    ...pausableStatuses,
    'tagging',
    'moving',
    'scanning',
  };

  static const activeStatuses = {...pollingStatuses, 'paused'};

  bool get isActive => activeStatuses.contains(status);
  bool get canPause => pausableStatuses.contains(status);
  bool get isPaused => status == 'paused';

  bool get isFailed => status == 'failed';
  bool get isDone => status == 'done';
  bool get isCancelled => status == 'cancelled';

  double get progressRatio {
    if (progress != null) return progress! / 100.0;
    if (totalBytes != null && totalBytes! > 0 && completedBytes != null) {
      return completedBytes! / totalBytes!;
    }
    return 0;
  }

  String get statusDisplayName => switch (status) {
    'queued' => '等待中',
    'resolving' => '解析中',
    'downloading' => '下载中',
    'paused' => '已暂停',
    'tagging' => '写入标签',
    'moving' => '移动文件',
    'scanning' => '扫描中',
    'done' => '已完成',
    'failed' => '失败',
    'cancelled' => '已取消',
    _ => status,
  };

  static DateTime _parseDateTime(dynamic value) {
    if (value == null) return DateTime.now();
    if (value is String) {
      try {
        return DateTime.parse(value);
      } catch (_) {
        return DateTime.now();
      }
    }
    return DateTime.now();
  }
}

class ExistingEmbedJobException implements Exception {
  const ExistingEmbedJobException(this.status);

  final String status;
  bool get canRedownload =>
      status == 'done' || status == 'failed' || status == 'cancelled';

  @override
  String toString() => switch (status) {
    'done' => '服务器已写入文件',
    'failed' => '上次导入失败',
    'cancelled' => '上次导入已取消',
    'paused' => '导入任务已暂停，可在曲库导入页恢复',
    _ => '已在曲库导入队列中',
  };
}

class EmbedJobPage {
  const EmbedJobPage({
    required this.jobs,
    required this.hasMore,
    this.total,
    this.statusCounts,
  });

  final List<EmbedJobStatus> jobs;
  final bool hasMore;
  final int? total;
  final Map<String, int>? statusCounts;
}

class EditableSongMetadata {
  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final int trackNumber;
  final int discNumber;
  final int year;
  final String genre;
  final String lyrics;
  final String coverUrl;
  final String comment;
  final String composer;
  final String label;

  const EditableSongMetadata({
    this.title = '',
    this.artist = '',
    this.album = '',
    this.albumArtist = '',
    this.trackNumber = 0,
    this.discNumber = 0,
    this.year = 0,
    this.genre = '',
    this.lyrics = '',
    this.coverUrl = '',
    this.comment = '',
    this.composer = '',
    this.label = '',
  });

  factory EditableSongMetadata.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const EditableSongMetadata();
    return EditableSongMetadata(
      title: (json['title'] as String? ?? '').trim(),
      artist: (json['artist'] as String? ?? '').trim(),
      album: (json['album'] as String? ?? '').trim(),
      albumArtist: (json['albumArtist'] as String? ?? '').trim(),
      trackNumber: _toInt(json['trackNumber']),
      discNumber: _toInt(json['discNumber']),
      year: _toInt(json['year']),
      genre: (json['genre'] as String? ?? '').trim(),
      lyrics: (json['lyrics'] as String? ?? '').trim(),
      coverUrl: (json['coverUrl'] as String? ?? '').trim(),
      comment: (json['comment'] as String? ?? '').trim(),
      composer: (json['composer'] as String? ?? '').trim(),
      label: (json['label'] as String? ?? '').trim(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'artist': artist,
      'album': album,
      'albumArtist': albumArtist,
      'trackNumber': trackNumber,
      'discNumber': discNumber,
      'year': year,
      'genre': genre,
      'lyrics': lyrics,
      'coverUrl': coverUrl,
      'comment': comment,
      'composer': composer,
      'label': label,
    };
  }

  EditableSongMetadata copyWith({
    String? title,
    String? artist,
    String? album,
    String? albumArtist,
    int? trackNumber,
    int? discNumber,
    int? year,
    String? genre,
    String? lyrics,
    String? coverUrl,
    String? comment,
    String? composer,
    String? label,
  }) {
    return EditableSongMetadata(
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      albumArtist: albumArtist ?? this.albumArtist,
      trackNumber: trackNumber ?? this.trackNumber,
      discNumber: discNumber ?? this.discNumber,
      year: year ?? this.year,
      genre: genre ?? this.genre,
      lyrics: lyrics ?? this.lyrics,
      coverUrl: coverUrl ?? this.coverUrl,
      comment: comment ?? this.comment,
      composer: composer ?? this.composer,
      label: label ?? this.label,
    );
  }
}

enum MetadataSearchDimension {
  title('title'),
  album('album'),
  artist('artist');

  const MetadataSearchDimension(this.jsonValue);

  final String jsonValue;
}

class MetadataSearchOptions {
  final Set<MetadataSearchDimension> dimensions;
  final String title;
  final String album;
  final String artist;

  const MetadataSearchOptions({
    required this.dimensions,
    required this.title,
    required this.album,
    required this.artist,
  });

  Map<String, dynamic> toJson() {
    const order = <MetadataSearchDimension>[
      MetadataSearchDimension.title,
      MetadataSearchDimension.album,
      MetadataSearchDimension.artist,
    ];
    return {
      'dimensions': order
          .where(dimensions.contains)
          .map((dimension) => dimension.jsonValue)
          .toList(),
      'title': title.trim(),
      'album': album.trim(),
      'artist': artist.trim(),
    };
  }
}

class MetadataCandidate {
  final String source;
  final String trackId;
  final double confidence;
  final EditableSongMetadata metadata;

  const MetadataCandidate({
    required this.source,
    this.trackId = '',
    required this.confidence,
    required this.metadata,
  });

  factory MetadataCandidate.fromJson(Map<String, dynamic> json) {
    return MetadataCandidate(
      source: (json['source'] as String? ?? '').trim(),
      trackId: (json['track_id'] as String? ?? '').trim(),
      confidence: _toDouble(json['confidence']),
      metadata: EditableSongMetadata.fromJson(
        (json['metadata'] as Map?)?.cast<String, dynamic>(),
      ),
    );
  }
}

class MetadataCandidatesResponse {
  final EditableSongMetadata current;
  final List<MetadataCandidate> candidates;

  const MetadataCandidatesResponse({
    required this.current,
    required this.candidates,
  });

  factory MetadataCandidatesResponse.fromJson(Map<String, dynamic> json) {
    final candidates = json['candidates'] as List<dynamic>? ?? const [];
    return MetadataCandidatesResponse(
      current: EditableSongMetadata.fromJson(
        (json['current'] as Map?)?.cast<String, dynamic>(),
      ),
      candidates: candidates
          .map(
            (item) => MetadataCandidate.fromJson(
              item is Map<String, dynamic>
                  ? item
                  : (item as Map).cast<String, dynamic>(),
            ),
          )
          .toList(),
    );
  }
}

class MetadataCandidatesJobStatus {
  final String jobId;
  final String status;
  final String? message;
  final String? error;
  final MetadataCandidatesResponse? result;
  final DateTime createdAt;
  final DateTime updatedAt;

  const MetadataCandidatesJobStatus({
    required this.jobId,
    required this.status,
    this.message,
    this.error,
    this.result,
    required this.createdAt,
    required this.updatedAt,
  });

  factory MetadataCandidatesJobStatus.fromJson(Map<String, dynamic> json) {
    return MetadataCandidatesJobStatus(
      jobId: json['job_id'] as String? ?? '',
      status: json['status'] as String? ?? 'unknown',
      message: json['message'] as String?,
      error: json['error'] as String?,
      result: json['result'] is Map
          ? MetadataCandidatesResponse.fromJson(
              (json['result'] as Map).cast<String, dynamic>(),
            )
          : null,
      createdAt: EmbedJobStatus._parseDateTime(json['created_at']),
      updatedAt: EmbedJobStatus._parseDateTime(json['updated_at']),
    );
  }

  bool get isActive =>
      status == 'queued' ||
      status == 'matching_fingerprint' ||
      status == 'searching_song' ||
      status == 'merging_data';

  bool get isDone => status == 'done';
  bool get isFailed => status == 'failed';

  String get statusDisplayName => switch (status) {
    'queued' => '等待中',
    'matching_fingerprint' => '正在匹配音频指纹',
    'searching_song' => '正在搜索歌曲',
    'merging_data' => '正在整合数据',
    'done' => '已完成',
    'failed' => '失败',
    _ => status,
  };
}

class MetadataApplyJobStatus {
  final String jobId;
  final String status;
  final String? message;
  final String? error;
  final String? filePath;
  final DateTime createdAt;
  final DateTime updatedAt;

  const MetadataApplyJobStatus({
    required this.jobId,
    required this.status,
    this.message,
    this.error,
    this.filePath,
    required this.createdAt,
    required this.updatedAt,
  });

  factory MetadataApplyJobStatus.fromJson(Map<String, dynamic> json) {
    return MetadataApplyJobStatus(
      jobId: json['job_id'] as String? ?? '',
      status: json['status'] as String? ?? 'unknown',
      message: json['message'] as String?,
      error: json['error'] as String?,
      filePath: json['file_path'] as String?,
      createdAt: EmbedJobStatus._parseDateTime(json['created_at']),
      updatedAt: EmbedJobStatus._parseDateTime(json['updated_at']),
    );
  }

  bool get isActive =>
      status == 'queued' ||
      status == 'reading' ||
      status == 'resolving_cover' ||
      status == 'resolving_lyrics' ||
      status == 'tagging' ||
      status == 'scanning';

  bool get isDone => status == 'done';
  bool get isFailed => status == 'failed';

  String get statusDisplayName => switch (status) {
    'queued' => '等待中',
    'reading' => '读取文件',
    'resolving_cover' => '处理封面',
    'resolving_lyrics' => '处理歌词',
    'tagging' => '写入标签',
    'scanning' => '刷新音乐库',
    'done' => '已完成',
    'failed' => '失败',
    _ => status,
  };
}

/// Embed Service API 客户端
class EmbedServiceClient {
  static const Duration _defaultReceiveTimeout = Duration(seconds: 15);
  static const Duration _metadataCandidatesReceiveTimeout = Duration(
    seconds: 45,
  );
  static const Duration _metadataApplyReceiveTimeout = Duration(seconds: 30);

  final Dio _dio;

  EmbedServiceClient([Dio? dio])
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: _defaultReceiveTimeout,
              responseType: ResponseType.json,
              headers: {'Content-Type': 'application/json'},
            ),
          );

  /// 测试连接
  Future<void> testConnection(EmbedServiceConfig config) async {
    if (!config.isConfigured) {
      throw Exception('请先配置 Embed Service 地址和 API Key');
    }

    try {
      final response = await _dio.get(
        '${config.baseUrl}/v1/jobs',
        queryParameters: {'library_id': config.libraryId, 'limit': 1},
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode != 200) {
        throw Exception('连接失败: HTTP ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception(_formatDioError(e, config.baseUrl, '/v1/jobs'));
    }
  }

  /// Returns null when the installed Embed does not support this search mode.
  Future<({List<Song> songs, bool hasMore})?> searchExternalTracks({
    required EmbedServiceConfig config,
    required String query,
    required String source,
    required int page,
    required int limit,
    bool album = false,
  }) async {
    final body = await _externalGet(config, '/v1/external-tracks', {
      'query': query,
      'source': source,
      if (album) 'type': 'album',
      'page': page,
      'limit': limit,
    });
    if (body == null) return null;
    final rows = body['tracks'];
    if (rows is! List) throw const FormatException('Embed 未返回歌曲列表');
    // Song-only versions accept unknown query parameters and return a song page.
    if (album && body['type'] != 'album') return null;
    final hasMore = body['has_more'];
    if (album && hasMore is! bool) {
      throw const FormatException('Embed 未返回专辑分页信息');
    }
    final songs = GdMusicApiClient.parseSearchSongs(rows, source);
    return (
      songs: songs,
      hasMore: hasMore is bool ? hasMore : songs.length >= limit,
    );
  }

  Future<GdSongUrlResult?> previewTrack(
    EmbedServiceConfig config,
    String id,
  ) async {
    final body = await _externalGet(
      config,
      '/v1/external-tracks/${Uri.encodeComponent(id)}/preview',
      {'source': 'netease', 'br': 320},
    );
    if (body == null) return null;
    final url = body['url'] as String?;
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null ||
        !{'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty) {
      throw const FormatException('Embed 未返回有效的试听链接');
    }
    return GdSongUrlResult(
      url: url!,
      bitRateKbps: (body['br'] as num?)?.toInt(),
      sizeBytes: (body['size'] as num?)?.toInt(),
      suffix: body['suffix'] as String?,
      requiredHeaders: GdMusicApiClient.requiredHeadersForSource('netease'),
    );
  }

  Future<String?> trackCover(
    EmbedServiceConfig config,
    String id,
    String? picId,
  ) async {
    final body = await _externalGet(
      config,
      '/v1/external-tracks/${Uri.encodeComponent(id)}/cover',
      {
        'source': 'netease',
        if (picId != null && picId.isNotEmpty) 'pic_id': picId,
      },
    );
    if (body == null) return null;
    return body['url'] as String? ?? '';
  }

  Future<GdLyricResult?> trackLyrics(
    EmbedServiceConfig config,
    String id,
    String? lyricId,
  ) async {
    final body = await _externalGet(
      config,
      '/v1/external-tracks/${Uri.encodeComponent(id)}/lyrics',
      {
        'source': 'netease',
        if (lyricId != null && lyricId.isNotEmpty) 'lyric_id': lyricId,
      },
    );
    if (body == null) return null;
    return GdLyricResult(
      lyric: body['lyric'] as String? ?? '',
      translation: body['tlyric'] as String?,
    );
  }

  Future<Song?> trackDetail(EmbedServiceConfig config, String id) async {
    final body = await _externalGet(
      config,
      '/v1/external-tracks/${Uri.encodeComponent(id)}',
      {'source': 'netease'},
    );
    if (body == null) return null;
    final tracks = GdMusicApiClient.parseSearchSongs([body], 'netease');
    if (tracks.length != 1 || tracks.single.previewTrackId != id) {
      throw const FormatException('Embed 未返回对应曲目的信息');
    }
    return tracks.single;
  }

  // Older Embed installations do not register these routes. A working route
  // owns provider failover; do not repeat its failed requests from the device.
  Future<Map<String, dynamic>?> _externalGet(
    EmbedServiceConfig config,
    String path,
    Map<String, dynamic> query,
  ) async {
    try {
      final response = await _dio.get(
        '${config.baseUrl}$path',
        queryParameters: query,
        options: Options(
          headers: {'X-API-Key': config.apiKey},
          receiveTimeout: const Duration(seconds: 45),
        ),
      );
      return _asMap(response.data) ??
          (throw const FormatException('Embed 返回的音源数据无效'));
    } on DioException catch (error) {
      if (error.response?.statusCode == 404 &&
          _asMap(error.response?.data) == null) {
        return null;
      }
      throw Exception(_formatDioError(error, config.baseUrl, path));
    }
  }

  Future<({List<ExternalPlaylist> items, bool hasMore})> searchPlaylists({
    required EmbedServiceConfig config,
    required String query,
    required int offset,
  }) async {
    final json = await _playlistRequest(
      config,
      '/v1/external-playlists',
      query: {'query': query, 'offset': offset},
    );
    return (
      items: (json['playlists'] as List)
          .cast<Map<String, dynamic>>()
          .map(ExternalPlaylist.fromJson)
          .toList(growable: false),
      hasMore: json['has_more'] == true,
    );
  }

  Future<ExternalPlaylistDetail> getExternalPlaylist({
    required EmbedServiceConfig config,
    required String id,
  }) async =>
      await findExternalPlaylist(config, id) ??
      (throw Exception('请升级 Embed Service 后使用歌单功能'));

  Future<ExternalPlaylistDetail?> findExternalPlaylist(
    EmbedServiceConfig config,
    String id,
  ) async {
    final data = await _externalGet(
      config,
      '/v1/external-playlists/${Uri.encodeComponent(id)}',
      {},
    );
    return data == null ? null : ExternalPlaylistDetail.fromJson(data);
  }

  Future<ExternalPlaylistImport?> getPlaylistImport({
    required EmbedServiceConfig config,
    required String id,
  }) async {
    final data = await _playlistRequest(
      config,
      '/v1/playlist-imports/${Uri.encodeComponent(id)}',
      query: {'library_id': config.libraryId},
    );
    final state = _asMap(data['import']);
    return state == null ? null : ExternalPlaylistImport.fromJson(state);
  }

  Future<ExternalPlaylistImport> importPlaylist({
    required EmbedServiceConfig config,
    required String id,
    bool retryFailed = false,
  }) async {
    final data = await _playlistRequest(
      config,
      '/v1/playlist-imports/${Uri.encodeComponent(id)}',
      body: {'library_id': config.libraryId, 'retry_failed': retryFailed},
    );
    return ExternalPlaylistImport.fromJson(_asMap(data['import'])!);
  }

  Future<Map<String, dynamic>> _playlistRequest(
    EmbedServiceConfig config,
    String path, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? body,
  }) async {
    if (!config.isConfigured) throw Exception('请先配置 Embed Service');
    try {
      final result = await _dio.request(
        '${config.baseUrl}$path',
        queryParameters: query,
        data: body,
        options: Options(
          method: body == null ? 'GET' : 'POST',
          headers: {'X-API-Key': config.apiKey},
          receiveTimeout: const Duration(seconds: 45),
        ),
      );
      return _asMap(result.data) ?? (throw const FormatException('无法读取歌单数据'));
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) {
        throw Exception('请升级 Embed Service 后使用歌单功能');
      }
      final data = _asMap(error.response?.data);
      throw Exception(
        data?['error'] ?? _formatDioError(error, config.baseUrl, path),
      );
    }
  }

  /// 供后台摘要轮询使用的最近任务。
  Future<List<EmbedJobStatus>> listJobs({
    required EmbedServiceConfig config,
    String? status,
  }) async => (await listJobsPage(config: config, status: status)).jobs;

  Future<EmbedJobPage> listJobsPage({
    required EmbedServiceConfig config,
    String? status,
    int limit = 50,
    int offset = 0,
    bool includeCounts = false,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    try {
      final queryParams = <String, dynamic>{
        'library_id': config.libraryId,
        'limit': limit,
        'offset': offset,
      };
      if (includeCounts) queryParams['include_counts'] = true;
      if (status != null) queryParams['status'] = status;

      final response = await _dio.get(
        '${config.baseUrl}/v1/jobs',
        queryParameters: queryParams,
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode != 200) {
        throw Exception('获取任务列表失败: HTTP ${response.statusCode}');
      }

      final data = _asMap(response.data);
      final jobs = data?['jobs'] as List<dynamic>? ?? [];
      final total = data?['total'] as int?;
      final hasMore = data?['has_more'] as bool?;
      // 旧版忽略 limit/offset 并返回同一批任务，对它实际提供的记录做本地分页。
      final legacy = total == null && hasMore == null;
      final scopedJobs = jobs
          .map(
            (j) => EmbedJobStatus.fromJson(
              j is Map<String, dynamic>
                  ? j
                  : (j as Map).cast<String, dynamic>(),
            ),
          )
          .where((job) => (job.libraryId ?? 'default') == config.libraryId)
          .toList();
      if (!legacy && jobs.length != scopedJobs.length) {
        throw Exception('请升级 Embed Service 以按音乐库查看导入任务');
      }
      final items = legacy
          ? scopedJobs.skip(offset).take(limit).toList()
          : scopedJobs;
      final available = legacy ? scopedJobs.length : total;
      final counts = _asMap(data?['status_counts']);
      return EmbedJobPage(
        jobs: items,
        total: available,
        hasMore: hasMore ?? offset + items.length < (available ?? 0),
        statusCounts: counts?.cast<String, int>(),
      );
    } on DioException catch (e) {
      throw Exception(_formatDioError(e, config.baseUrl, '/v1/jobs'));
    }
  }

  /// 提交下载任务
  Future<String> submitJob({
    required EmbedServiceConfig config,
    required String source,
    required String trackId,
    required String libraryId,
    String quality = 'best',
    bool force = false,
    String? picId,
    String? lyricId,
    String? title,
    String? artist,
    String? album,
    int? trackNumber,
    int? year,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    final idempotencyKey = '$source:$trackId:$libraryId';

    final requestBody = {
      'source': source,
      'track_id': trackId,
      if (picId != null && picId.isNotEmpty) 'pic_id': picId,
      if (lyricId != null && lyricId.isNotEmpty) 'lyric_id': lyricId,
      'library_id': libraryId,
      'quality': quality,
      'idempotency_key': idempotencyKey,
      if (force) 'force': true,
      if (title != null) 'title': title,
      if (artist != null) 'artist': artist,
      if (album != null) 'album': album,
      if (trackNumber != null) 'track_number': trackNumber,
      if (year != null) 'year': year,
    };

    try {
      final response = await _dio.post(
        '${config.baseUrl}/v1/jobs',
        data: requestBody,
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode != 200) {
        throw Exception('提交任务失败: HTTP ${response.statusCode}');
      }

      final data = _asMap(response.data);
      final jobId = data?['job_id'] as String?;
      if (jobId == null || jobId.isEmpty) {
        throw Exception('服务返回的 job_id 为空');
      }

      if (data?['existing'] == true ||
          data?['message'] == 'job already exists') {
        throw ExistingEmbedJobException(data?['status'] as String? ?? '');
      }

      return jobId;
    } on DioException catch (e) {
      throw Exception(_formatDioError(e, config.baseUrl, '/v1/jobs'));
    }
  }

  /// 查询任务状态
  Future<EmbedJobStatus> getJobStatus({
    required EmbedServiceConfig config,
    required String jobId,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    try {
      final response = await _dio.get(
        '${config.baseUrl}/v1/jobs/$jobId',
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode == 404) {
        throw Exception('任务不存在');
      }

      if (response.statusCode != 200) {
        throw Exception('查询任务失败: HTTP ${response.statusCode}');
      }

      final data = _asMap(response.data);
      if (data == null) {
        throw Exception('响应数据格式错误');
      }

      return EmbedJobStatus.fromJson(data);
    } on DioException catch (e) {
      throw Exception(_formatDioError(e, config.baseUrl, '/v1/jobs/$jobId'));
    }
  }

  Future<void> retryJob({
    required EmbedServiceConfig config,
    required String jobId,
  }) => _changeJobState(config, jobId, 'retry');

  Future<void> cancelJob({
    required EmbedServiceConfig config,
    required String jobId,
  }) => _changeJobState(config, jobId, 'cancel');

  Future<void> pauseJob({
    required EmbedServiceConfig config,
    required String jobId,
  }) => _changeJobState(config, jobId, 'pause');

  Future<void> resumeJob({
    required EmbedServiceConfig config,
    required String jobId,
  }) => _changeJobState(config, jobId, 'resume');

  Future<void> _changeJobState(
    EmbedServiceConfig config,
    String jobId,
    String action,
  ) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    final path = '/v1/jobs/$jobId/$action';
    try {
      final response = await _dio.post(
        '${config.baseUrl}$path',
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode != 200) {
        throw Exception('更新任务状态失败: HTTP ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception(_formatDioError(e, config.baseUrl, path));
    }
  }

  /// 删除单个任务
  Future<void> deleteJob({
    required EmbedServiceConfig config,
    required String jobId,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    try {
      final response = await _dio.delete(
        '${config.baseUrl}/v1/jobs/$jobId',
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode != 200) {
        throw Exception('删除任务失败: HTTP ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception(_formatDioError(e, config.baseUrl, '/v1/jobs/$jobId'));
    }
  }

  /// 批量删除任务
  Future<void> batchDeleteJobs({
    required EmbedServiceConfig config,
    required List<String> jobIds,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    try {
      final response = await _dio.post(
        '${config.baseUrl}/v1/jobs/batch-delete',
        data: {'ids': jobIds},
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode != 200) {
        throw Exception('批量删除任务失败: HTTP ${response.statusCode}');
      }
    } on DioException catch (e) {
      throw Exception(
        _formatDioError(e, config.baseUrl, '/v1/jobs/batch-delete'),
      );
    }
  }

  Future<MetadataCandidatesResponse> getMetadataCandidates({
    required EmbedServiceConfig config,
    required Song song,
    MetadataSearchOptions? search,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    try {
      final response = await _dio.post(
        '${config.baseUrl}/v1/metadata/candidates',
        data: {
          'song': {
            'id': song.id,
            'path': song.path,
            'title': song.title,
            'artist': song.artist,
            'album': song.album,
            'albumArtist': song.artist,
            'trackNumber': song.track,
            'discNumber': song.discNumber,
            'year': song.year,
            'genre': song.genre,
            'suffix': song.suffix,
            'libraryId': config.libraryId,
          },
          if (search != null) 'search': search.toJson(),
        },
        options: Options(
          headers: {'X-API-Key': config.apiKey},
          receiveTimeout: _metadataCandidatesReceiveTimeout,
        ),
      );

      if (response.statusCode != 200) {
        throw Exception('获取候选元数据失败: HTTP ${response.statusCode}');
      }

      final data = _asMap(response.data);
      if (data == null) {
        throw Exception('响应数据格式错误');
      }
      return MetadataCandidatesResponse.fromJson(data);
    } on DioException catch (e) {
      throw Exception(
        _formatDioError(e, config.baseUrl, '/v1/metadata/candidates'),
      );
    }
  }

  Future<String> createMetadataCandidatesJob({
    required EmbedServiceConfig config,
    required Song song,
    MetadataSearchOptions? search,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    try {
      final response = await _dio.post(
        '${config.baseUrl}/v1/metadata/candidates/jobs',
        data: {
          'song': {
            'id': song.id,
            'path': song.path,
            'title': song.title,
            'artist': song.artist,
            'album': song.album,
            'albumArtist': song.artist,
            'trackNumber': song.track,
            'discNumber': song.discNumber,
            'year': song.year,
            'genre': song.genre,
            'suffix': song.suffix,
            'libraryId': config.libraryId,
          },
          if (search != null) 'search': search.toJson(),
        },
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode != 200) {
        throw Exception('创建候选元数据任务失败: HTTP ${response.statusCode}');
      }

      final data = _asMap(response.data);
      final jobId = data?['job_id'] as String?;
      if (jobId == null || jobId.isEmpty) {
        throw Exception('服务返回的 job_id 为空');
      }
      return jobId;
    } on DioException catch (e) {
      throw Exception(
        _formatDioError(e, config.baseUrl, '/v1/metadata/candidates/jobs'),
      );
    }
  }

  Future<MetadataCandidatesJobStatus> getMetadataCandidatesJobStatus({
    required EmbedServiceConfig config,
    required String jobId,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    try {
      final response = await _dio.get(
        '${config.baseUrl}/v1/metadata/candidates/jobs/$jobId',
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode == 404) {
        throw Exception('任务不存在');
      }
      if (response.statusCode != 200) {
        throw Exception('查询候选元数据任务失败: HTTP ${response.statusCode}');
      }

      final data = _asMap(response.data);
      if (data == null) {
        throw Exception('响应数据格式错误');
      }
      return MetadataCandidatesJobStatus.fromJson(data);
    } on DioException catch (e) {
      throw Exception(
        _formatDioError(
          e,
          config.baseUrl,
          '/v1/metadata/candidates/jobs/$jobId',
        ),
      );
    }
  }

  Future<String> applyMetadata({
    required EmbedServiceConfig config,
    required Song song,
    required EditableSongMetadata metadata,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    try {
      final response = await _dio.post(
        '${config.baseUrl}/v1/metadata/apply',
        data: {
          'song': {
            'id': song.id,
            'path': song.path,
            'libraryId': config.libraryId,
          },
          'metadata': metadata.toJson(),
        },
        options: Options(
          headers: {'X-API-Key': config.apiKey},
          receiveTimeout: _metadataApplyReceiveTimeout,
        ),
      );

      if (response.statusCode != 200) {
        throw Exception('提交元数据修改失败: HTTP ${response.statusCode}');
      }

      final data = _asMap(response.data);
      final jobId = data?['job_id'] as String?;
      if (jobId == null || jobId.isEmpty) {
        throw Exception('服务返回的 job_id 为空');
      }
      return jobId;
    } on DioException catch (e) {
      throw Exception(_formatDioError(e, config.baseUrl, '/v1/metadata/apply'));
    }
  }

  Future<MetadataApplyJobStatus> getMetadataJobStatus({
    required EmbedServiceConfig config,
    required String jobId,
  }) async {
    if (!config.isConfigured) {
      throw Exception('Embed Service 未配置');
    }

    try {
      final response = await _dio.get(
        '${config.baseUrl}/v1/metadata/jobs/$jobId',
        options: Options(headers: {'X-API-Key': config.apiKey}),
      );

      if (response.statusCode == 404) {
        throw Exception('任务不存在');
      }
      if (response.statusCode != 200) {
        throw Exception('查询元数据任务失败: HTTP ${response.statusCode}');
      }

      final data = _asMap(response.data);
      if (data == null) {
        throw Exception('响应数据格式错误');
      }
      return MetadataApplyJobStatus.fromJson(data);
    } on DioException catch (e) {
      throw Exception(
        _formatDioError(e, config.baseUrl, '/v1/metadata/jobs/$jobId'),
      );
    }
  }

  Map<String, dynamic>? _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return data.cast<String, dynamic>();
    if (data is String) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return decoded.cast<String, dynamic>();
      } on FormatException {
        return null;
      }
    }
    return null;
  }

  String _formatDioError(DioException e, String baseUrl, String path) {
    final status = e.response?.statusCode;
    final responseData = _asMap(e.response?.data);
    final errorText = responseData?['error']?.toString();
    final target = '$baseUrl$path';

    final suffix = (errorText != null && errorText.isNotEmpty)
        ? '（$errorText）'
        : '';
    if (status == 401) {
      return 'Embed Service 鉴权失败 (401)$suffix，请检查 API Key；并确认 URL 指向 Embed Service 而非 Navidrome。请求地址: $target';
    }

    if (status == 404) {
      return 'Embed Service 接口不存在 (404)$suffix，请检查服务地址或版本。请求地址: $target';
    }

    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.connectionError) {
      return '连接 Embed Service 失败，请检查地址与网络。请求地址: $target';
    }

    if (status != null) {
      return 'Embed Service 请求失败: HTTP $status$suffix。请求地址: $target';
    }

    return 'Embed Service 请求异常: ${e.message ?? e.toString()}。请求地址: $target';
  }
}

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? 0;
  return 0;
}

double _toDouble(dynamic value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim()) ?? 0;
  return 0;
}
