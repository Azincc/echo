import 'replay_gain.dart';

/// 下载任务模型
class DownloadTask {
  final String id;
  final String libraryId;
  final String songId;
  final String title;
  final String? artist;
  final String? album;
  final String? coverArt;
  final int? duration;
  final String? suffix;
  final int? bitRate;
  final String? contentType;
  final ReplayGain? replayGain;
  final String? filePath;
  final int? fileSize;
  final DownloadTaskStatus status;
  final double progress;
  final String? errorMessage;
  final int createdAt;
  final int? completedAt;

  DownloadTask({
    required this.id,
    required this.libraryId,
    required this.songId,
    required this.title,
    this.artist,
    this.album,
    this.coverArt,
    this.duration,
    this.suffix,
    this.bitRate,
    this.contentType,
    this.replayGain,
    this.filePath,
    this.fileSize,
    this.status = DownloadTaskStatus.pending,
    this.progress = 0.0,
    String? errorMessage,
    required this.createdAt,
    this.completedAt,
  }) : errorMessage = status == DownloadTaskStatus.failed ? errorMessage : null;

  DownloadTask copyWith({
    String? filePath,
    int? fileSize,
    int? bitRate,
    String? contentType,
    DownloadTaskStatus? status,
    double? progress,
    String? errorMessage,
    int? completedAt,
  }) {
    return DownloadTask(
      id: id,
      libraryId: libraryId,
      songId: songId,
      title: title,
      artist: artist,
      album: album,
      coverArt: coverArt,
      duration: duration,
      suffix: suffix,
      bitRate: bitRate ?? this.bitRate,
      contentType: contentType ?? this.contentType,
      replayGain: replayGain,
      filePath: filePath ?? this.filePath,
      fileSize: fileSize ?? this.fileSize,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      errorMessage: errorMessage ?? this.errorMessage,
      createdAt: createdAt,
      completedAt: completedAt ?? this.completedAt,
    );
  }

  /// 获取时长字符串
  String get durationString {
    if (duration == null) return '--:--';
    final minutes = duration! ~/ 60;
    final seconds = duration! % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}

enum DownloadTaskStatus { pending, downloading, completed, failed, paused }

extension DownloadTaskStatusExt on DownloadTaskStatus {
  bool get isStopped =>
      this == DownloadTaskStatus.paused || this == DownloadTaskStatus.failed;

  /// 已完成的任务只有在调用方确认本地文件失效后才能离开完成态。
  Iterable<DownloadTaskStatus> allowedSources({
    DownloadTaskStatus? expectedStatus,
  }) {
    final sources = expectedStatus == null
        ? DownloadTaskStatus.values
        : [expectedStatus];
    return sources.where(
      (source) => switch (this) {
        DownloadTaskStatus.pending =>
          source.isStopped || expectedStatus == DownloadTaskStatus.completed,
        DownloadTaskStatus.downloading => source == DownloadTaskStatus.pending,
        DownloadTaskStatus.completed =>
          source == DownloadTaskStatus.downloading,
        DownloadTaskStatus.failed =>
          source == DownloadTaskStatus.downloading ||
              expectedStatus == DownloadTaskStatus.completed,
        DownloadTaskStatus.paused =>
          source == DownloadTaskStatus.pending ||
              source == DownloadTaskStatus.downloading,
      },
    );
  }

  String get displayName => switch (this) {
    DownloadTaskStatus.pending => '等待中',
    DownloadTaskStatus.downloading => '下载中',
    DownloadTaskStatus.completed => '已完成',
    DownloadTaskStatus.failed => '失败',
    DownloadTaskStatus.paused => '已暂停',
  };

  static DownloadTaskStatus fromString(String value) {
    return DownloadTaskStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DownloadTaskStatus.pending,
    );
  }
}
