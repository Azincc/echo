import 'package:just_audio/just_audio.dart';
import '../../../data/models/song.dart';
import '../../../data/models/audio_quality.dart';
import 'queue_order.dart';
import 'sleep_timer_state.dart';

/// 播放来源
enum PlaybackSource {
  downloaded, // 已下载的本地文件
  cached, // 缓存的本地文件
  stream, // 在线流式播放
}

/// 播放模式（用于播放器控制区三态切换）
enum PlaybackMode { shuffle, repeatAll, repeatOne }

/// 播放器状态
class PlayerState {
  final Song? currentSong;
  final List<Song> queue;

  /// The queue was started from an album and still follows its running order.
  final bool albumQueue;
  final int currentIndex;
  final bool isPlaying;

  /// Latest transport request while the selected track is being prepared.
  final bool? pendingPlayIntent;
  bool get pauseControlVisible => pendingPlayIntent ?? isPlaying;
  final ProcessingState processingState;
  final Duration position;
  final Duration duration;
  final LoopMode loopMode;
  final bool shuffleEnabled;
  final QueueOrder order;
  int get shuffleHistoryCount => order.history.length;
  final String sourceLabel;
  final String? restoreLabel;
  final bool isPreviewSession;
  final bool stopAfterQueue;
  final AudioQualityLevel? currentQuality;
  final PlaybackSource? playbackSource;
  final int currentBitRateKbps;
  final Duration bufferedPosition;
  final SleepTimerState sleepTimer;

  PlayerState({
    this.currentSong,
    this.queue = const [],
    this.albumQueue = false,
    this.currentIndex = 0,
    this.isPlaying = false,
    this.pendingPlayIntent,
    this.processingState = ProcessingState.idle,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.loopMode = LoopMode.off,
    this.shuffleEnabled = false,
    this.order = const QueueOrder(),
    this.sourceLabel = '',
    this.restoreLabel,
    this.isPreviewSession = false,
    this.stopAfterQueue = false,
    this.currentQuality,
    this.playbackSource,
    this.currentBitRateKbps = 0,
    this.bufferedPosition = Duration.zero,
    this.sleepTimer = const SleepTimerState(),
  });

  PlayerState copyWith({
    Song? currentSong,
    List<Song>? queue,
    bool? albumQueue,
    int? currentIndex,
    bool? isPlaying,
    bool? pendingPlayIntent,
    bool clearPendingPlayIntent = false,
    ProcessingState? processingState,
    Duration? position,
    Duration? duration,
    LoopMode? loopMode,
    bool? shuffleEnabled,
    QueueOrder? order,
    String? sourceLabel,
    String? restoreLabel,
    bool clearRestoreLabel = false,
    bool? isPreviewSession,
    bool? stopAfterQueue,
    AudioQualityLevel? currentQuality,
    PlaybackSource? playbackSource,
    int? currentBitRateKbps,
    Duration? bufferedPosition,
    SleepTimerState? sleepTimer,
  }) {
    var inAlbumOrder = albumQueue ?? this.albumQueue;
    if (inAlbumOrder &&
        !(shuffleEnabled ?? this.shuffleEnabled) &&
        queue != null &&
        !identical(queue, this.queue)) {
      inAlbumOrder = albumQueue == null
          ? albumQueueAfterEdit(queue)
          : _taggedAlbumOrder(queue) != false;
    }
    return PlayerState(
      currentSong: currentSong ?? this.currentSong,
      queue: queue ?? this.queue,
      albumQueue: inAlbumOrder,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      pendingPlayIntent: clearPendingPlayIntent
          ? null
          : pendingPlayIntent ?? this.pendingPlayIntent,
      processingState: processingState ?? this.processingState,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      loopMode: loopMode ?? this.loopMode,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      order: order ?? this.order,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      restoreLabel: clearRestoreLabel
          ? null
          : restoreLabel ?? this.restoreLabel,
      isPreviewSession: isPreviewSession ?? this.isPreviewSession,
      stopAfterQueue: stopAfterQueue ?? this.stopAfterQueue,
      currentQuality: currentQuality ?? this.currentQuality,
      playbackSource: playbackSource ?? this.playbackSource,
      currentBitRateKbps: currentBitRateKbps ?? this.currentBitRateKbps,
      bufferedPosition: bufferedPosition ?? this.bufferedPosition,
      sleepTimer: sleepTimer ?? this.sleepTimer,
    );
  }

  bool get _hasValidCurrent =>
      currentSong != null && currentIndex >= 0 && currentIndex < queue.length;

  bool get prefersAlbumGain => albumQueue && !shuffleEnabled;

  bool albumQueueAfterEdit(List<Song> songs) {
    if (!albumQueue || songs.isEmpty) return false;
    final taggedOrder = _taggedAlbumOrder(songs);
    if (taggedOrder != null) return taggedOrder;

    // Files without track numbers can still follow the known album order.
    final start = queue.indexWhere((song) => song.id == songs.first.id);
    if (start < 0 || start + songs.length > queue.length) return false;
    for (var i = 0; i < songs.length; i++) {
      if (songs[i].id != queue[start + i].id) return false;
    }
    return true;
  }

  bool get hasNext {
    if (!_hasValidCurrent) return false;
    return queue.isNotEmpty;
  }

  bool get hasPrevious {
    if (!_hasValidCurrent) return false;
    return queue.isNotEmpty;
  }
}

/// Null means that only the order supplied by the album endpoint can confirm it.
bool? _taggedAlbumOrder(List<Song> songs) {
  if (songs.isEmpty) return false;
  String? albumId;
  String? albumName;
  Song? previous;
  var complete = true;
  for (final song in songs) {
    final id = song.albumId;
    final name = song.album;
    if (id != null && albumId != null && id != albumId) return false;
    if (id == null && name != null && albumName != null && name != albumName) {
      return false;
    }
    albumId ??= id;
    albumName ??= name;
    final track = song.track ?? 0;
    final lastTrack = previous?.track ?? 0;
    final disc = song.discNumber ?? 1;
    final lastDisc = previous?.discNumber ?? 1;
    if (track <= 0 || (id == null && name == null)) complete = false;
    if (previous != null) {
      if (disc < lastDisc || disc > lastDisc + 1) return false;
      if (track > 0 && lastTrack > 0) {
        final nextTrack = track == lastTrack + 1;
        final nextDisc = disc > lastDisc && track == 1;
        if (!nextTrack && !nextDisc) return false;
      }
    }
    previous = song;
  }
  return complete ? true : null;
}
