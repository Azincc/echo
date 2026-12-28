import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import '../design/tokens/echo_colors.dart';
import '../utils/logger.dart';

const echoPlaybackSystemActions = <MediaAction>{MediaAction.seek};

/// A null title keeps the song name. A null subtitle shows song and artist.
typedef ControlCenterLyric = ({String songId, String? title, String? subtitle});

/// 音频处理器 - 处理后台播放和通知栏控制
class EchoAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final AudioPlayer _audioPlayer;

  // 暴露 AudioPlayer 给外部使用
  AudioPlayer get audioPlayer => _audioPlayer;

  // 用于通知外部的回调
  Future<void> Function()? onPlay;
  Future<void> Function()? onPause;
  Future<void> Function()? onStop;
  Function()? onSkipToNext;
  Function()? onSkipToPrevious;
  Future<void> Function(Duration position)? onSeek;
  Duration _positionOffset = Duration.zero;
  Object? _activeSourceLoad;
  bool? _pendingPlayIntent;
  bool get _sessionPlaying => _pendingPlayIntent ?? _audioPlayer.playing;

  // Artwork loading and track changes refer to the original metadata, never
  // to the short-lived copies sent to the system on each lyric line.
  MediaItem? _originalItem;
  MediaItem? get originalItem => _originalItem;
  ControlCenterLyric? _lyric;

  EchoAudioHandler(this._audioPlayer) {
    _init();
  }

  /// 初始化监听器
  void _init() {
    // 监听播放状态变化，同步到通知栏
    _audioPlayer.playingStream.listen((playing) {
      _broadcastState();
    });

    // 监听播放位置
    _audioPlayer.positionStream.listen((position) {
      if (_pendingPlayIntent != null) return;
      playbackState.add(
        playbackState.value.copyWith(
          updatePosition: _logicalPosition(position),
        ),
      );
    });

    // 监听播放完成
    _audioPlayer.processingStateStream.listen((processingState) {
      _broadcastState();
    });
  }

  /// 广播当前状态到通知栏
  void _broadcastState() {
    playbackState.add(
      playbackState.value.copyWith(
        controls: _getControls(),
        androidCompactActionIndices: const [0, 1, 2],
        // Explicitly advertise seeking so OEM MediaStyle implementations do
        // not render the notification progress control as disabled.
        systemActions: echoPlaybackSystemActions,
        processingState: _getProcessingState(),
        playing: _sessionPlaying,
        // The decoder may still report the preceding track's last position.
        updatePosition: _pendingPlayIntent == null
            ? _logicalPosition(_audioPlayer.position)
            : playbackState.value.updatePosition,
        bufferedPosition: _pendingPlayIntent == null
            ? _logicalPosition(_audioPlayer.bufferedPosition)
            : Duration.zero,
        speed: _audioPlayer.speed,
      ),
    );
  }

  /// 获取控制按钮
  List<MediaControl> _getControls() {
    return [
      MediaControl.skipToPrevious,
      if (_sessionPlaying) MediaControl.pause else MediaControl.play,
      MediaControl.skipToNext,
    ];
  }

  /// 获取处理状态
  AudioProcessingState _getProcessingState() {
    if (_pendingPlayIntent != null) return AudioProcessingState.loading;
    switch (_audioPlayer.processingState) {
      case ProcessingState.idle:
        // just_audio emits idle while replacing a source. Reporting idle to
        // audio_service here would stop the Android media session.
        return _activeSourceLoad == null
            ? AudioProcessingState.idle
            : AudioProcessingState.loading;
      case ProcessingState.loading:
        return AudioProcessingState.loading;
      case ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ProcessingState.ready:
        return AudioProcessingState.ready;
      case ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }

  void setPendingPlayIntent(bool? intent) {
    if (_pendingPlayIntent == intent) return;
    _pendingPlayIntent = intent;
    _broadcastState();
  }

  Future<void> loadSource(Future<void> Function(AudioPlayer) setSource) async {
    final load = Object();
    _activeSourceLoad = load;
    try {
      await setSource(_audioPlayer);
    } finally {
      if (identical(_activeSourceLoad, load)) {
        _activeSourceLoad = null;
        if (_audioPlayer.processingState == ProcessingState.idle) {
          _broadcastState();
        }
      }
    }
  }

  /// 更新媒体信息（歌曲切换时调用）
  @override
  Future<void> updateMediaItem(
    MediaItem item, {
    Duration position = Duration.zero,
  }) async {
    if (_originalItem?.id != item.id) _lyric = null;
    _originalItem = item;
    _publishMediaItem();

    playbackState.add(
      playbackState.value.copyWith(
        controls: _getControls(),
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: echoPlaybackSystemActions,
        updatePosition: position,
      ),
    );
  }

  void clearMediaItem() {
    _originalItem = null;
    _lyric = null;
    mediaItem.add(null);
  }

  void updateArtwork(MediaItem original, Uri uri) {
    if (!identical(original, _originalItem)) return;
    _originalItem = original.copyWith(artUri: uri);
    _publishMediaItem();
  }

  void setControlCenterLyric(ControlCenterLyric? lyric) {
    if (lyric != null && lyric.songId != _originalItem?.id) return;
    if (lyric == _lyric) return;
    _lyric = lyric;
    _publishMediaItem();
  }

  // Updating a line must not reset the playback clock, controls or artwork.
  void _publishMediaItem() {
    final item = _originalItem;
    final lyric = _lyric;
    if (item == null || lyric == null) {
      mediaItem.add(item);
      return;
    }
    final artist = item.artist?.trim() ?? '';
    mediaItem.add(
      item.copyWith(
        title: lyric.title ?? item.title,
        artist:
            lyric.subtitle ??
            (artist.isEmpty ? item.title : '${item.title} - $artist'),
      ),
    );
  }

  // ===== 播放控制 =====

  @override
  Future<void> play() async {
    Logger.info('AudioHandler: play');
    await (onPlay?.call() ?? _audioPlayer.play());
  }

  @override
  Future<void> pause() async {
    Logger.info('AudioHandler: pause');
    await (onPause?.call() ?? _audioPlayer.pause());
  }

  @override
  Future<void> stop() async {
    Logger.info('AudioHandler: stop');
    await (onStop?.call() ?? stopSession());
  }

  Future<void> stopSession() async {
    setControlCenterLyric(null);
    _pendingPlayIntent = null;
    _activeSourceLoad = null;
    await _audioPlayer.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    Logger.info('AudioHandler: seek to $position');
    final callback = onSeek;
    if (callback != null) {
      await callback(position);
      return;
    }
    await _audioPlayer.seek(position);
  }

  /// Sets the logical song offset of the currently loaded source.
  ///
  /// A Subsonic `timeOffset` stream starts its decoder timeline at zero even
  /// though it contains audio from the middle of the song. Media-session
  /// progress must add this offset, and seek actions must be delegated back to
  /// PlayerNotifier so it can rebuild the stream URL.
  void setPositionOffset(Duration offset) {
    _positionOffset = offset < Duration.zero ? Duration.zero : offset;
    _broadcastState();
  }

  Duration _logicalPosition(Duration sourcePosition) {
    return sourcePosition + _positionOffset;
  }

  @override
  Future<void> skipToNext() async {
    Logger.info('AudioHandler: skipToNext');
    onSkipToNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    Logger.info('AudioHandler: skipToPrevious');
    onSkipToPrevious?.call();
  }

  @override
  Future<void> setSpeed(double speed) async {
    await _audioPlayer.setSpeed(speed);
  }

  /// 清理资源
  Future<void> dispose() async {
    await _audioPlayer.dispose();
  }
}

/// 初始化 AudioService
Future<EchoAudioHandler> initAudioService() async {
  final audioPlayer = AudioPlayer(
    audioLoadConfiguration: const AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: Duration(minutes: 10),
        maxBufferDuration: Duration(minutes: 15),
        bufferForPlaybackDuration: Duration(seconds: 5),
        bufferForPlaybackAfterRebufferDuration: Duration(seconds: 10),
      ),
      darwinLoadControl: DarwinLoadControl(
        preferredForwardBufferDuration: Duration(minutes: 10),
      ),
    ),
  );

  final handler = await AudioService.init(
    builder: () => EchoAudioHandler(audioPlayer),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.az1n.echoes.audio',
      androidNotificationChannelName: 'echoes Music Playback',
      androidNotificationChannelDescription: 'echoes music player controls',
      // Android 通知进度条/强调元素使用的底色，避免浅色主题下不可见。
      notificationColor: EchoColors.echoAccent,
      androidNotificationOngoing: false, // 允许用户手动关闭通知
      androidNotificationIcon: 'drawable/ic_notification',
      androidShowNotificationBadge: true,
      androidStopForegroundOnPause: false, // 后台换曲会短暂暂停，期间保留前台服务
      fastForwardInterval: Duration(seconds: 10),
      rewindInterval: Duration(seconds: 10),
    ),
  );

  return handler;
}
