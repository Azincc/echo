import 'dart:async';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' hide PlayerState;
import '../data/models/song.dart';
import '../data/models/audio_quality.dart';
import '../data/models/server_address.dart';
import '../data/sources/subsonic_api_client.dart';
import '../data/sources/local_storage.dart';
import '../data/repositories/music_repository.dart';

import '../core/network/connectivity_monitor.dart';
import '../core/platform/platform_file_bridge.dart';
import '../core/utils/logger.dart';
import '../core/utils/network_error_notifier.dart';
import '../core/utils/toast_notifier.dart';
import '../core/services/audio_handler_service.dart';

import 'library_provider.dart';
import 'listening_time_provider.dart';
import 'music_provider.dart';
import 'song_history_provider.dart';
import 'api_provider.dart';
import 'audio_quality_provider.dart';
import 'download_provider.dart';
import 'audio_cache_provider.dart';
import 'crossfade_provider.dart';
import 'replay_gain_provider.dart';
import 'gd_music_provider.dart';
import '../providers/auth_provider.dart';

export 'player/player_state.dart';
export 'player/sleep_timer_state.dart';
export 'player/favorite_scrobble_handler.dart';
export 'player/cache_manager_handler.dart';
import 'player/player_state.dart';
import 'player/queue_order.dart';
import 'player/playback_connection_error.dart';
import 'player/playback_volume.dart';
import 'player/sleep_timer_state.dart';
import 'player/favorite_scrobble_handler.dart';
import 'player/cache_manager_handler.dart';
import 'player/media_item_artwork.dart';
import 'player/player_seek_policy.dart';
import 'player/transcoded_stream_seek.dart';

const _playerLogTag = 'PLAYER';
const _playDbgTag = 'PLAYDBG';
const _mobileStreamLoadTimeout = Duration(seconds: 12);

bool get _isDesktopPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

bool get _isApplePlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// 将解析后的试听元数据写回原队列项，同时保留其它正式/试听歌曲。
@visibleForTesting
({List<Song> queue, int index}) resolvePreviewPlaybackQueue({
  required List<Song> queue,
  required int preferredIndex,
  required Song unresolvedSong,
  required Song resolvedSong,
}) {
  final nextQueue = List<Song>.of(queue);
  var nextIndex = preferredIndex;

  if (nextQueue.isEmpty) {
    return (queue: <Song>[resolvedSong], index: 0);
  }

  final preferredIndexMatches =
      nextIndex >= 0 &&
      nextIndex < nextQueue.length &&
      nextQueue[nextIndex].id == unresolvedSong.id;
  if (!preferredIndexMatches) {
    final matchedIndex = nextQueue.indexWhere(
      (item) => item.id == unresolvedSong.id,
    );
    if (matchedIndex >= 0) {
      nextIndex = matchedIndex;
    } else {
      nextIndex = nextIndex.clamp(0, nextQueue.length);
      nextQueue.insert(nextIndex, resolvedSong);
      return (queue: nextQueue, index: nextIndex);
    }
  }

  nextQueue[nextIndex] = resolvedSong;
  return (queue: nextQueue, index: nextIndex);
}

/// 播放器 Provider

// ...
final playerProvider = StateNotifierProvider<PlayerNotifier, PlayerState>((
  ref,
) {
  // 不固定 apiClient/musicRepository 引用，PlayerNotifier 内部通过 ref.read 动态获取
  // 这样既不建立 watch 依赖（不会被重建），又能始终拿到最新的实例
  return PlayerNotifier(ref);
});

final sleepTimerProvider = Provider<SleepTimerState>(
  (ref) => ref.watch(playerProvider.select((player) => player.sleepTimer)),
);

/// 播放器状态管理器
class PlayerNotifier extends StateNotifier<PlayerState> {
  final Ref _ref;
  AudioPlayer? _audioPlayer;
  EchoAudioHandler? _audioHandler;
  StreamSubscription? _downloadProgressSubscription;
  StreamSubscription<NetworkType>? _networkTypeSubscription;
  final Random _random = Random();
  // Keep exactly one immutable queue snapshot. A preview never becomes one.
  PlayerState? _previousQueue;
  int _previewRequest = 0;
  Duration? _pendingSeekPosition;
  String? _pendingSeekSongId;
  bool _usingLockCachingSource = false;
  String? _currentStreamUrl;
  String? _currentStreamSongId;
  String? _currentStreamFormat;
  int? _currentStreamMaxBitRate;
  String? _loadedSourceSongId;
  int _sourceGeneration = 0;
  int _seekRequestGeneration = 0;
  int _transportRequestGeneration = 0;
  int? _activeSeekGeneration;
  String? _activeSeekSongId;
  bool _isApplyingPendingSeek = false;
  bool _seekByReloadStream = false;
  Duration _sourcePositionOffset = Duration.zero;
  // The target can move while a fade or preview URL resolution is in flight.
  int? _pendingQueueIndex;
  ProcessingState? _lastProcessingStateForDebug;
  bool _isHandlingCompletion = false;
  String? _completionHandlingSongId;
  Timer? _positionPollTimer;
  Duration _lastPolledPlayerPosition = Duration.zero;
  int _stagnantPositionTicks = 0;
  int _lastStagnantLogTick = -1;
  int _lastIgnoredSyntheticPositionLogTick = -1;
  bool _syntheticPositionFallbackActive = false;
  int _playDebugSession = 0;
  (int, String)? _metadataRequest;
  bool _loggedDurationUnavailableForSong = false;
  late final _volume = PlaybackVolume((value) {
    final player = _audioPlayer;
    if (player != null && player.volume != value) {
      unawaited(player.setVolume(value));
    }
  });
  bool _playRequested = false;
  Timer? _sleepWakeup;
  bool _stoppingForSleep = false;
  static const _sleepFadeDuration = Duration(seconds: 3);
  static const Duration _playbackSessionPersistInterval = Duration(seconds: 2);
  Timer? _playbackSessionPersistTimer;
  late final Future<void> _audioReady;
  Future<void> _audioStopped = Future.value();
  static Future<void> _sessionWrites = Future.value();
  int _queueRevision = DateTime.now().microsecondsSinceEpoch;
  int? _persistedQueueRevision;
  String? _sessionLibraryId;
  bool _restoredSourcePending = false;
  int? _loadedPlaybackSession;
  int? _lastRecordedSession;
  bool _isRestoringPlaybackSession = false;
  NetworkType _lastObservedNetworkType = NetworkType.none;
  bool _retryCurrentPlaybackOnReconnect = false;
  bool _retryingCurrentPlayback = false;
  String? _pendingRetrySongId;
  bool _pendingRetryIsPreview = false;
  bool _pendingRetryAutoPlay = true;
  Timer? _playbackRetryTimer;
  int _retryDelaySeconds = 3;

  // ── Handlers ──────────────────────────────────────────────────────────────
  late final FavoriteScrobbleHandler _favoriteHandler;
  late final ListeningTimeRecorder _listeningTime;
  late final CacheManagerHandler _cacheHandler;

  /// 动态获取最新的 API client
  SubsonicApiClient get _apiClient => _ref.read(subsonicApiClientProvider);

  /// 动态获取最新的 MusicRepository
  MusicRepository get _musicRepository =>
      _ref.read(musicRepositoryProvider) ?? MusicRepository(_apiClient);

  PlayerNotifier(this._ref) : super(PlayerState()) {
    _favoriteHandler = FavoriteScrobbleHandler(_ref);
    _listeningTime = _ref.read(listeningTimeRecorderProvider);
    _cacheHandler = CacheManagerHandler(_ref);
    _initConnectivityRetryHandling();
    _audioReady = _init();
    _ref.listen(replayGainSettingsProvider, (_, settings) {
      if (_loadedSourceSongId == state.currentSong?.id) {
        _updateTargetVolume(settings, smooth: state.isPlaying);
      }
    });
    _ref.listen(
      authStateProvider.select((auth) => auth.currentLibrary?.id),
      (_, libraryId) => _switchPlaybackLibrary(libraryId),
      fireImmediately: true,
    );
    _ref.listen(activeAddressProvider, (previous, address) {
      if (address == null ||
          address.libraryId != _sessionLibraryId ||
          address.status != ServerAddressStatus.ok ||
          (previous?.url == address.url &&
              previous?.libraryId == address.libraryId &&
              previous?.status == address.status)) {
        return;
      }
      if (_restoredSourcePending) {
        unawaited(_updateMediaItemArtwork());
        refreshCurrentSongWhenOnline();
      }
      if (!_pendingRetryIsPreview && _retryCurrentPlaybackOnReconnect) {
        unawaited(_retryCurrentPlaybackIfNeeded('server route recovered'));
      }
    });
  }

  @override
  set state(PlayerState value) {
    final previous = state;
    if (!identical(previous.queue, value.queue) ||
        previous.currentIndex != value.currentIndex ||
        previous.order != value.order ||
        previous.stopAfterQueue != value.stopAfterQueue ||
        previous.loopMode != value.loopMode ||
        previous.shuffleEnabled != value.shuffleEnabled ||
        previous.sourceLabel != value.sourceLabel ||
        previous.isPreviewSession != value.isPreviewSession) {
      _queueRevision++;
    }
    super.state = value;
    if (previous.pendingPlayIntent != value.pendingPlayIntent) {
      _audioHandler?.setPendingPlayIntent(value.pendingPlayIntent);
    }
    if (_loadedSourceSongId != null &&
        _loadedSourceSongId == value.currentSong?.id &&
        (!identical(previous.currentSong, value.currentSong) ||
            previous.prefersAlbumGain != value.prefersAlbumGain)) {
      _updateTargetVolume(
        _ref.read(replayGainSettingsProvider),
        smooth: _loadedPlaybackSession == _playDebugSession && value.isPlaying,
      );
    }
    _schedulePersistPlaybackSession();
  }

  void _updateTargetVolume(
    ReplayGainSettings settings, {
    required bool smooth,
  }) {
    final song = state.currentSong;
    final target = song == null
        ? 1.0
        : settings.targetVolume(song, preferAlbum: state.prefersAlbumGain);
    _volume.setTarget(target, smooth: smooth);
  }

  /// 初始化播放器
  Future<void> _init() async {
    AudioPlayer player;

    // 初始化 AudioService（仅在移动平台，桌面端不支持且可能干扰播放）
    try {
      if (_isDesktopPlatform) throw UnsupportedError('Desktop platform');
      _audioHandler = await initAudioService();
      player = _audioHandler!.audioPlayer;
      Logger.info('AudioService initialized');

      // 设置通知栏按钮回调
      _audioHandler?.onSkipToNext = () {
        next();
      };
      _audioHandler?.onSkipToPrevious = () {
        previous();
      };
      _audioHandler?.onSeek = seek;
      _audioHandler?.onPlay = play;
      _audioHandler?.onPause = pause;
      _audioHandler?.onStop = stop;
    } catch (e) {
      Logger.warn('AudioService not available', e);
      player = AudioPlayer(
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
    }

    if (!mounted) {
      await player.dispose();
      return;
    }
    _audioPlayer = player;
    player.playbackEventStream.listen(
      (event) {
        // The desktop media_kit backend reports a broken stream as idle.
        if (event.processingState == ProcessingState.idle && _playRequested) {
          _handleStreamInterruption();
        }
      },
      onError: (Object error) {
        if (isPlaybackConnectionError(error) ||
            isAmbiguousPlaybackSourceError(error)) {
          _handleStreamInterruption();
        }
      },
    );

    // 监听播放状态
    player.playingStream.listen((isPlaying) {
      if (!mounted) return;
      // An audio-focus interruption may finish after the sleep deadline.
      // Honor the latest pause even if the platform tries to resume itself.
      if (isPlaying && !_playRequested) {
        unawaited(player.pause());
        return;
      }
      if (_restoredSourcePending) return;
      _playDbg(
        'playingStream playing=$isPlaying '
        'processing=${player.processingState.name} '
        'sourcePosition=${player.position} '
        'position=${_logicalPlayerPosition(player.position)} '
        'sourceBuffered=${player.bufferedPosition} '
        'buffered=${_logicalPlayerPosition(player.bufferedPosition)} '
        'song=${state.currentSong?.id}',
      );
      final paused = state.isPlaying && !isPlaying;
      state = state.copyWith(isPlaying: isPlaying);
      if (paused) _persistPlaybackSession();
    });

    // 监听播放进度
    player.positionStream.listen((position) {
      if (mounted) _checkSleepDeadline();
      if (!mounted || !_hasCurrentLoadedSource) {
        return;
      }

      // A queued seek is the user's latest intent. While the next source is
      // still loading, just_audio may continue to report the previous source
      // position; do not let that stale value make the scrubber jump back.
      if (_shouldPreserveSeekPosition()) {
        return;
      }

      final logicalPosition = _logicalPlayerPosition(position);

      // 合成进度模式下，lock cache 的 positionStream 可能回传 0 或过时位置，
      // 会把 UI 进度回退。此时统一忽略，交给轮询器维护并在恢复后切回真实位置。
      final ignorePositionWhileSynthetic =
          _syntheticPositionFallbackActive &&
          _usingLockCachingSource &&
          state.position > const Duration(milliseconds: 250);
      if (ignorePositionWhileSynthetic) {
        final isStuckZero = position <= const Duration(milliseconds: 50);
        final shouldLog =
            _stagnantPositionTicks != _lastIgnoredSyntheticPositionLogTick &&
            _stagnantPositionTicks % 6 == 0;
        if (shouldLog) {
          _lastIgnoredSyntheticPositionLogTick = _stagnantPositionTicks;
          _playDbg(
            isStuckZero
                ? 'positionStream ignored_stuck_zero '
                      'sourcePos=$position logicalPos=$logicalPosition '
                      'statePos=${state.position} '
                      'song=${state.currentSong?.id}'
                : 'positionStream ignored_while_synthetic '
                      'sourcePos=$position logicalPos=$logicalPosition '
                      'statePos=${state.position} '
                      'song=${state.currentSong?.id}',
          );
        }
        return;
      }

      state = state.copyWith(position: logicalPosition);
    });
    _startPositionPolling(player);

    // 监听缓冲进度（仅在在线流式播放且非 LockCachingAudioSource 模式下使用）
    player.bufferedPositionStream.listen((buffered) {
      if (mounted &&
          _hasCurrentLoadedSource &&
          _downloadProgressSubscription == null) {
        if (_shouldPreserveSeekPosition()) return;
        // 本地文件（下载/缓存）的 bufferedPositionStream 仅反映解码缓冲窗口，
        // 不代表文件可用进度，应跳过以保持 100%。
        final source = state.playbackSource;
        if (source == PlaybackSource.downloaded ||
            source == PlaybackSource.cached) {
          return;
        }
        // 当使用 LockCachingAudioSource 时,由 downloadProgressStream 更新 bufferedPosition
        // 避免播放器解码缓冲区（seek 后会重置）覆盖实际下载进度
        state = state.copyWith(
          bufferedPosition: _logicalPlayerPosition(buffered),
        );
      }
    });
    // 监听总时长
    player.durationStream.listen(_updateSourceDuration);

    // 监听播放完成
    player.playerStateStream.listen((playerState) {
      if (!mounted || _restoredSourcePending) return;
      _recordHistoryIfPlaying();
      if (mounted && state.processingState != playerState.processingState) {
        state = state.copyWith(processingState: playerState.processingState);
      }
      if (_lastProcessingStateForDebug != playerState.processingState) {
        _lastProcessingStateForDebug = playerState.processingState;
        _seekDbg(
          'playerState=${playerState.processingState.name} '
          'playing=${playerState.playing} '
          'sourcePosition=${player.position} '
          'position=${_logicalPlayerPosition(player.position)} '
          'sourceBuffered=${player.bufferedPosition} '
          'buffered=${_logicalPlayerPosition(player.bufferedPosition)} '
          'duration=${player.duration} '
          'sourceOffset=$_sourcePositionOffset '
          'pending=$_pendingSeekPosition '
          'pendingSong=$_pendingSeekSongId '
          'currentSong=${state.currentSong?.id}',
        );
      }
      if (playerState.processingState == ProcessingState.ready ||
          playerState.processingState == ProcessingState.completed) {
        unawaited(_applyPendingSeekIfNeeded());
      }

      if (playerState.processingState != ProcessingState.completed) {
        _isHandlingCompletion = false;
        _completionHandlingSongId = null;
      }

      if (mounted && playerState.processingState == ProcessingState.completed) {
        final completedSongId = state.currentSong?.id;
        final shouldHandle =
            completedSongId != null &&
            _loadedPlaybackSession == _playDebugSession &&
            (!_isHandlingCompletion ||
                _completionHandlingSongId != completedSongId);
        if (shouldHandle) {
          _isHandlingCompletion = true;
          _completionHandlingSongId = completedSongId;
          _seekDbg(
            'completed detected song=$completedSongId '
            'loop=${state.loopMode.name} shuffle=${state.shuffleEnabled} '
            'index=${state.currentIndex}/${state.queue.length - 1} '
            'hasNext=${state.hasNext}',
          );
          unawaited(_onSongCompleted(completedSongId));
        }
      }
    });

    // We load one audio source at a time. All loop modes are applied in
    // _onSongCompleted so the current track can scrobble and stop at its end.

    // Shuffle is a queue operation, not a just_audio (single-source) mode.
    await Future.wait([
      _restorePlaybackMode(),
      _ref.read(replayGainSettingsProvider.notifier).ready,
    ]);
  }

  void _updateSourceDuration(Duration? duration) {
    if (!mounted || !_hasCurrentLoadedSource) return;
    if (duration != null && duration > Duration.zero) {
      if (_shouldPreserveSeekPosition() && _seekByReloadStream) {
        _playDbg(
          'durationStream ignored during reload seek duration=$duration '
          'song=${state.currentSong?.id}',
        );
        return;
      }
      // A timeOffset stream may expose either the remaining duration or
      // the original X-Content-Duration. The song timeline is already
      // known, so do not replace it with a source-relative duration.
      if (_sourcePositionOffset > Duration.zero &&
          state.duration > Duration.zero) {
        _loggedDurationUnavailableForSong = false;
        _playDbg(
          'durationStream kept logical duration=${state.duration} '
          'sourceDuration=$duration offset=$_sourcePositionOffset '
          'song=${state.currentSong?.id}',
        );
        return;
      }
      // 如果流能提供时长，优先使用流的时长（更准确）
      state = state.copyWith(
        duration: _sourcePositionOffset > Duration.zero
            ? duration + _sourcePositionOffset
            : duration,
      );
      _loggedDurationUnavailableForSong = false;
      _playDbg(
        'durationStream duration=$duration song=${state.currentSong?.id}',
      );
    } else {
      if (!_loggedDurationUnavailableForSong && state.currentSong != null) {
        _loggedDurationUnavailableForSong = true;
        _playDbg(
          'durationStream unavailable duration=$duration '
          'song=${state.currentSong?.id}',
        );
      }
    }
  }

  void _initConnectivityRetryHandling() {
    final connectivityMonitor = _ref.read(connectivityMonitorProvider);
    _lastObservedNetworkType = connectivityMonitor.currentNetworkType;
    _networkTypeSubscription?.cancel();
    _networkTypeSubscription = connectivityMonitor.networkTypeStream.listen(
      (networkType) {
        final previousType = _lastObservedNetworkType;
        _lastObservedNetworkType = networkType;
        if (networkType == NetworkType.none || previousType == networkType) {
          return;
        }
        unawaited(_retryCurrentPlaybackIfNeeded('$previousType->$networkType'));
      },
      onError: (Object error, StackTrace stackTrace) {
        Logger.warnWithTag(
          _playerLogTag,
          'connectivity retry listener error',
          error,
        );
      },
    );
  }

  void _scheduleCurrentPlaybackRetry({
    required Song song,
    required bool isPreview,
    required bool autoPlay,
  }) {
    _retryCurrentPlaybackOnReconnect = true;
    _pendingRetrySongId = song.id;
    _pendingRetryIsPreview = isPreview;
    _pendingRetryAutoPlay = autoPlay;
    _playbackRetryTimer?.cancel();
    // A stream can time out while ping continues to succeed on the only route.
    // In that case there will be no address or connectivity change to wake us.
    if (!isPreview &&
        _ref.read(connectivityMonitorProvider).observedNetworkType !=
            NetworkType.none) {
      _playbackRetryTimer = Timer(Duration(seconds: _retryDelaySeconds), () {
        if (!mounted ||
            _ref.read(connectivityMonitorProvider).observedNetworkType ==
                NetworkType.none) {
          return;
        }
        unawaited(_retryCurrentPlaybackIfNeeded('stream retry timer'));
      });
      _retryDelaySeconds = min(60, 2 * _retryDelaySeconds);
    }
    _playDbg(
      'schedule reconnect retry song=${song.id} preview=$isPreview '
      'autoPlay=$autoPlay network=$_lastObservedNetworkType',
    );
  }

  bool get _hasCurrentLoadedSource =>
      _loadedSourceSongId != null &&
      _loadedSourceSongId == state.currentSong?.id;

  void _handleStreamInterruption({bool stalledBuffer = false}) {
    if (!mounted ||
        !_hasCurrentLoadedSource ||
        _loadedPlaybackSession != _playDebugSession ||
        _currentStreamUrl == null) {
      return;
    }
    final song = state.currentSong!;
    _invalidateLoadedSource(reason: 'stream_interrupted');
    _replaceDownloadProgressSubscription(null);
    state = state.copyWith(
      isPlaying: false,
      processingState: ProcessingState.idle,
    );
    // Pause a stalled decoder until its replacement is ready. Stopping it
    // here would send idle to Android and end the background media session.
    final session = _playDebugSession;
    _audioStopped = Future.microtask(() async {
      if (!mounted || session != _playDebugSession) return;
      if (stalledBuffer) {
        await _audioPlayer?.pause();
      } else {
        await _audioPlayer?.stop();
      }
    });
    if (state.isPreviewSession && _previousQueue != null) {
      ToastNotifier.show('试听已中断，返回原队列');
      unawaited(restorePreviousQueue());
      return;
    }
    if (_playRequested) {
      _scheduleCurrentPlaybackRetry(
        song: song,
        isPreview: song.isPreview,
        autoPlay: true,
      );
    }
  }

  void _clearCurrentPlaybackRetry({
    String? reason,
    bool preserveRetrying = false,
  }) {
    _playbackRetryTimer?.cancel();
    _playbackRetryTimer = null;
    if (!preserveRetrying) _retryDelaySeconds = 3;
    final hadRetryState =
        _retryCurrentPlaybackOnReconnect ||
        _retryingCurrentPlayback ||
        _pendingRetrySongId != null;
    if (hadRetryState && reason != null) {
      _playDbg(
        'clear reconnect retry reason=$reason '
        'song=$_pendingRetrySongId retrying=$_retryingCurrentPlayback',
      );
    }
    _retryCurrentPlaybackOnReconnect = false;
    _pendingRetrySongId = null;
    _pendingRetryIsPreview = false;
    _pendingRetryAutoPlay = true;
    if (!preserveRetrying) {
      _retryingCurrentPlayback = false;
    }
  }

  Future<void> _retryCurrentPlaybackIfNeeded(String reason) async {
    if (!_retryCurrentPlaybackOnReconnect || _retryingCurrentPlayback) {
      return;
    }

    final song = state.currentSong;
    if (song == null) {
      _clearCurrentPlaybackRetry(reason: 'no_current_song');
      return;
    }

    if (_pendingRetrySongId != null && song.id != _pendingRetrySongId) {
      _clearCurrentPlaybackRetry(reason: 'current_song_changed');
      return;
    }

    _retryingCurrentPlayback = true;
    final retryAutoPlay = _pendingRetryAutoPlay && _playRequested;
    final retryPreview = _pendingRetryIsPreview || song.isPreview;
    _playDbg(
      'retry current playback: $reason song=${song.id} preview=$retryPreview',
    );

    try {
      final retryQueue = state.queue.isEmpty ? [song] : state.queue;
      var retryIndex = state.currentIndex;
      final currentIndexMatchesSong =
          retryIndex >= 0 &&
          retryIndex < retryQueue.length &&
          retryQueue[retryIndex].id == song.id;
      if (!currentIndexMatchesSong) {
        final matchedIndex = retryQueue.indexWhere(
          (item) => item.id == song.id,
        );
        retryIndex = matchedIndex >= 0 ? matchedIndex : 0;
      }

      await playSong(
        song,
        queue: retryQueue,
        index: retryIndex,
        autoPlay: retryAutoPlay,
        startPosition: state.position,
        onNetworkFailure: (_) {},
      );
    } catch (e) {
      Logger.warnWithTag(
        _playerLogTag,
        'reconnect retry failed for current playback',
        e,
      );
    } finally {
      _retryingCurrentPlayback = false;
    }
  }

  /// 播放单曲
  Future<void> playSong(
    Song song, {
    List<Song>? queue,
    int? index,
    bool? albumQueue,
    String? sourceLabel,
    bool temporaryPreview = false,
    bool shuffle = false,
    bool previousStep = false,
    PlayerState? restore,
    PlayerState? editedQueue,
    bool autoPlay = true,
    Duration startPosition = Duration.zero,
    void Function(String) onNetworkFailure = NetworkErrorNotifier.showPassive,
  }) async {
    if (_sessionLibraryId == null) return;
    final reconnecting =
        _retryingCurrentPlayback && _pendingRetrySongId == song.id;
    _clearCurrentPlaybackRetry(
      reason: 'play_song_started',
      preserveRetrying: reconnecting,
    );
    final previous = state;
    final wasPlaying = _playRequested && previous.pauseControlVisible;
    _setPlayRequested(autoPlay);
    final debugSession = ++_playDebugSession;
    _pendingQueueIndex =
        identical(queue, state.queue) && restore == null && editedQueue == null
        ? index
        : null;
    await _audioReady;
    await _audioStopped;
    if (!mounted || _playDebugSession != debugSession) return;
    _restoredSourcePending = false;
    final continuing = _pendingQueueIndex != null;
    final replacement =
        restore ??
        editedQueue ??
        (continuing
            ? null
            : _createQueue(
                queue ?? [song],
                index ?? 0,
                albumQueue: albumQueue ?? false,
                sourceLabel: sourceLabel,
                temporaryPreview: temporaryPreview,
                shuffle: shuffle || state.shuffleEnabled,
              ));
    final playQueue = replacement?.queue ?? state.queue;
    final playIndex = replacement?.currentIndex ?? _pendingQueueIndex!;

    // Commit only after the old source fades out, and only for the request
    // still owning playback. Edits made while fading use their live row index.
    PlayerState selectTrack(
      Song selected, {
      List<Song>? resolvedQueue,
      int? resolvedIndex,
    }) {
      final liveIndex = resolvedIndex ?? _pendingQueueIndex ?? playIndex;
      _pendingQueueIndex = null;
      if (restore != null) {
        _previousQueue = null;
      } else if (replacement != null &&
          editedQueue == null &&
          !previous.isPreviewSession &&
          previous.currentSong != null &&
          (temporaryPreview ||
              replacement.sourceLabel != previous.sourceLabel ||
              !_isSameQueueBySongId(previous.queue, replacement.queue))) {
        _previousQueue = previous.copyWith(
          isPlaying: wasPlaying,
          clearPendingPlayIntent: true,
          clearRestoreLabel: true,
        );
      }
      final saved = _previousQueue;
      final base = replacement ?? state;
      return base.copyWith(
        currentSong: selected,
        queue: resolvedQueue,
        currentIndex: liveIndex,
        order: replacement == null
            ? state.order.select(
                state.currentIndex,
                liveIndex,
                back: previousStep,
              )
            : base.order,
        sleepTimer: state.sleepTimer,
        restoreLabel: saved == null ? null : _queueLabel(saved),
        clearRestoreLabel: saved == null,
        isPlaying: false,
        pendingPlayIntent: _playRequested,
        position: startPosition,
        bufferedPosition: Duration.zero,
        duration: Duration(seconds: selected.duration ?? 0),
        processingState: ProcessingState.idle,
        currentBitRateKbps: 0,
      );
    }

    if (song.isPreview) {
      try {
        await _playPreviewSongInternal(
          song,
          queue: playQueue,
          index: playIndex,
          autoPlay: autoPlay,
          startPosition: startPosition,
          debugSession: debugSession,
          selectTrack: selectTrack,
          preResolved: temporaryPreview,
          onNetworkFailure: onNetworkFailure,
        );
      } finally {
        _finishPreparingSong(debugSession);
      }
      return;
    }

    _transportRequestGeneration += 1;
    bool isCurrentSession() =>
        _isPlaybackContextCurrent(session: debugSession, songId: song.id);
    var triedOnlineTranscode = false;
    try {
      _seekDbg(
        'playSong start song=${song.id} '
        'suffix=${song.suffix} duration=${song.duration}s '
        'queue=${playQueue.length} index=$playIndex autoPlay=$autoPlay',
      );
      _playDbg(
        'sid=$debugSession playSong enter song=${song.id} '
        'suffix=${song.suffix} durationSec=${song.duration} '
        'queue=${playQueue.length} index=$playIndex',
      );

      // 淡出当前歌曲（如果启用了淡入淡出）
      await _fadeOut();
      if (_playDebugSession != debugSession) return;
      if (_audioPlayer?.playing == true) {
        await _audioPlayer?.pause();
        if (_playDebugSession != debugSession) return;
      }
      if (!autoPlay) _cancelFade();

      _downloadProgressSubscription?.cancel();
      _downloadProgressSubscription = null;
      _clearPendingSeek();
      _usingLockCachingSource = false;
      _currentStreamUrl = null;
      _invalidateLoadedSource(reason: 'play_song_started');
      _invalidateSeekRequests();
      _clearStreamContext();
      _isHandlingCompletion = false;
      _completionHandlingSongId = null;
      _lastPolledPlayerPosition = Duration.zero;
      _stagnantPositionTicks = 0;
      _lastStagnantLogTick = -1;
      _lastIgnoredSyntheticPositionLogTick = -1;
      _syntheticPositionFallbackActive = false;
      _loggedDurationUnavailableForSong = false;

      // 如果歌曲有时长信息，先预设 duration（转码流可能无法获取时长）
      final initialDuration = song.duration != null
          ? Duration(seconds: song.duration!)
          : Duration.zero;

      _isRestoringPlaybackSession = false;
      state = selectTrack(song);

      if (startPosition > Duration.zero) {
        _pendingSeekSongId = song.id;
        _pendingSeekPosition = startPosition;
      }

      // 更新通知栏媒体信息
      _updateMediaItem(song);
      _scheduleSongRemoteRefresh(song, debugSession);

      // 获取当前音质设置
      final effectiveQuality = _ref.read(effectiveQualityProvider);
      final downloadService = _ref.read(downloadServiceProvider);
      final cacheService = _ref.read(audioCacheServiceProvider);

      // 获取当前活跃的音乐库 ID
      final authState = _ref.read(authStateProvider);
      final libraryId = authState.currentLibrary?.id ?? '';

      // ---- 三级优先音源 ----

      // 1. 检查是否已下载
      final downloadedPath = await downloadService.getDownloadedPath(
        song.id,
        libraryId,
      );
      if (downloadedPath != null && fileExistsSync(downloadedPath)) {
        Logger.infoWithTag(
          _playerLogTag,
          'Playing from download song=${song.id}',
        );
        _playDbg(
          'sid=$debugSession source=download setFilePath path=$downloadedPath',
        );
        final sourceReady = await _replaceLoadedSource(
          songId: song.id,
          label: 'download',
          ownsSource: () =>
              _isPlaybackContextCurrent(session: debugSession, songId: song.id),
          setSource: (player) async {
            await player.setFilePath(downloadedPath);
          },
        );
        if (!sourceReady) return;
        _replaceDownloadProgressSubscription(null);
        _usingLockCachingSource = false;
        _currentStreamUrl = null;
        _clearStreamContext();
        await _syncPlaybackAfterSourceReady();
        if (!isCurrentSession()) return;
        await _applyPendingSeekIfNeeded();
        if (!isCurrentSession()) return;
        _seekDbg('source=download path=$downloadedPath');
        state = state.copyWith(
          currentQuality: AudioQualityLevel.original,
          playbackSource: PlaybackSource.downloaded,
          currentBitRateKbps: _resolveCurrentBitRateKbps(
            song: song,
            quality: AudioQualityLevel.original,
            source: PlaybackSource.downloaded,
          ),
          bufferedPosition: initialDuration,
        );
        _clearCurrentPlaybackRetry(reason: 'playback_ready_downloaded');
        if (_audioPlayer?.playing == true) {
          await _scrobble(song.id, submission: false);
          if (!isCurrentSession()) return;
          _preCacheNextSong();
        }
        return;
      }

      // 2. 检查是否已缓存
      final cachedPath = await cacheService.getCachedPath(
        songId: song.id,
        libraryId: libraryId,
        quality: effectiveQuality,
      );
      if (cachedPath != null && fileExistsSync(cachedPath)) {
        Logger.infoWithTag(_playerLogTag, 'Playing from cache song=${song.id}');
        _playDbg(
          'sid=$debugSession source=cache setFilePath path=$cachedPath '
          'quality=${effectiveQuality.name}',
        );
        final sourceReady = await _replaceLoadedSource(
          songId: song.id,
          label: 'cache',
          ownsSource: () =>
              _isPlaybackContextCurrent(session: debugSession, songId: song.id),
          setSource: (player) async {
            await player.setFilePath(cachedPath);
          },
        );
        if (!sourceReady) return;
        _usingLockCachingSource = false;
        _currentStreamUrl = null;
        _clearStreamContext();
        await _syncPlaybackAfterSourceReady();
        if (!isCurrentSession()) return;
        await _applyPendingSeekIfNeeded();
        if (!isCurrentSession()) return;
        _seekDbg(
          'source=cache path=$cachedPath quality=${effectiveQuality.name}',
        );
        state = state.copyWith(
          currentQuality: effectiveQuality,
          playbackSource: PlaybackSource.cached,
          currentBitRateKbps: _resolveCurrentBitRateKbps(
            song: song,
            quality: effectiveQuality,
            source: PlaybackSource.cached,
            maxBitRate: effectiveQuality.maxBitRate,
          ),
          bufferedPosition: initialDuration,
        );
        _clearCurrentPlaybackRetry(reason: 'playback_ready_cached');
        if (_audioPlayer?.playing == true) {
          await _scrobble(song.id, submission: false);
          if (!isCurrentSession()) return;
          unawaited(
            _recordMobileCacheSavedBytesForHit(
              songId: song.id,
              cacheFilePath: cachedPath,
              libraryId: libraryId,
            ),
          );
          _preCacheNextSong();
        }
        return;
      }

      // 3. 流式播放（边播边缓存）
      final format = _needsTranscoding(song.suffix);
      triedOnlineTranscode = format != null;
      final maxBitRate = effectiveQuality == AudioQualityLevel.original
          ? null
          : effectiveQuality.maxBitRate ?? (format == null ? null : 320);
      await _playLibraryStream(
        song,
        session: debugSession,
        quality: effectiveQuality,
        format: format,
        maxBitRate: maxBitRate,
        reconnecting: reconnecting,
      );
    } catch (error) {
      if (!isCurrentSession() || error is PlayerInterruptedException) return;
      _pendingQueueIndex = null;
      var failure = error;
      if (error is! PlaybackRouteUnavailable && !triedOnlineTranscode) {
        // The source itself failed (for example a decoder error). A route retry
        // has already used the original encoding and cache policy.
        Logger.info('Original source failed, retrying with MP3 transcoding');
        try {
          await _playLibraryStream(
            song,
            session: debugSession,
            quality: _ref.read(effectiveQualityProvider),
            format: 'mp3',
            maxBitRate: 320,
          );
          return;
        } catch (error) {
          failure = error;
        }
      }
      if (!isCurrentSession() || failure is PlayerInterruptedException) return;
      Logger.warn('Failed to play song ${song.id}', failure);
      if (failure is PlaybackRouteUnavailable) {
        if (_audioPlayer?.audioSource != null) {
          await _audioPlayer?.stop();
          if (!isCurrentSession()) return;
        }
        state = state.copyWith(
          isPlaying: false,
          processingState: ProcessingState.idle,
        );
        if (!autoPlay || _playRequested) {
          _scheduleCurrentPlaybackRetry(
            song: song,
            isPreview: false,
            autoPlay: _playRequested,
          );
        }
        onNetworkFailure('音频流连接中断，等待重新连接');
      } else {
        ToastNotifier.show('无法播放《${song.title}》');
      }
    } finally {
      _finishPreparingSong(debugSession);
    }
  }

  Future<void> _playLibraryStream(
    Song song, {
    required int session,
    required AudioQualityLevel quality,
    required String? format,
    required int? maxBitRate,
    bool reconnecting = false,
  }) async {
    bool isCurrent() =>
        _isPlaybackContextCurrent(session: session, songId: song.id);
    final initialRoute = await _ensureActiveAddressForPlayback(
      session: session,
      reason: 'stream_playback',
    );
    if (!isCurrent()) return;
    if (initialRoute == null) throw const PlaybackRouteUnavailable();

    final pool = _ref.read(addressPoolProvider);
    final libraryId = initialRoute.libraryId;
    // A stopped cache proxy may still be writing its partial file. Reconnect
    // directly so a second download cannot overwrite it.
    final cacheOriginal =
        !reconnecting &&
        !kIsWeb &&
        format == null &&
        maxBitRate == null &&
        (song.duration ?? 0) <= 1200;
    final useServerOffset = shouldUseServerTimeOffsetSeek(
      requestedFormat: format,
      requestedMaxBitRate: maxBitRate,
      sourceFormat: song.suffix,
      sourceBitRate: song.bitRate,
    );
    var attemptedRoute = initialRoute;
    var openedCacheFile = false;

    Future<void> awaitStreamLoad(
      AudioPlayer player,
      Future<Duration?> loading, {
      required String label,
      required bool canBypassProxy,
    }) async {
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS)) {
        final generation = _sourceGeneration;
        bool ownsLoad() => isCurrent() && generation == _sourceGeneration;
        await loading.timeout(
          _mobileStreamLoadTimeout,
          onTimeout: () async {
            if (!ownsLoad()) return null;
            _playDbg(
              'source=$label load timeout song=${song.id} '
              'generation=$generation after=${_mobileStreamLoadTimeout.inSeconds}s',
            );
            // Future.timeout leaves the native load running. Release it before
            // setUrl, which can otherwise wait on that same load.
            _audioStopped = player.stop();
            await _audioStopped;
            if (!ownsLoad()) return null;
            throw PlaybackLoadTimeout(
              _mobileStreamLoadTimeout,
              canBypassProxy: canBypassProxy,
            );
          },
        );
      } else if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.windows ||
              defaultTargetPlatform == TargetPlatform.linux)) {
        // media_kit can enter idle without completing the load.
        await loading.timeout(const Duration(seconds: 30));
      } else {
        await loading;
      }
    }

    Future<bool> loadSource({required bool cache}) {
      return loadWithPlaybackRouteRecovery(
        pool: pool,
        route: pool.readyAddress ?? attemptedRoute,
        isCurrent: isCurrent,
        isOffline: () =>
            _ref.read(connectivityMonitorProvider).observedNetworkType ==
            NetworkType.none,
        load: (route) async {
          if (!isCurrent() || route.libraryId != libraryId) return false;
          attemptedRoute = route;
          final url = _apiClient.getStreamUrl(
            song.id,
            baseUrl: route.url,
            format: format,
            maxBitRate: maxBitRate,
          );
          if (url.isEmpty) throw StateError('Missing stream URL');
          // ignore: experimental_member_use
          LockCachingAudioSource? cachedSource;
          String? cachePath;
          final writeCache = cache && cacheOriginal && !openedCacheFile;
          final useProxy =
              cache && _isApplePlatform && url.startsWith('http://');
          if (writeCache || useProxy) {
            if (writeCache) {
              cachePath = await _ref
                  .read(audioCacheServiceProvider)
                  .getCacheFilePath(
                    songId: song.id,
                    libraryId: libraryId,
                    quality: quality,
                  );
              if (!isCurrent()) return false;
              // A failed route may still be writing this source's .part file.
              openedCacheFile = true;
            }
            // ignore: experimental_member_use
            cachedSource = LockCachingAudioSource(
              Uri.parse(url),
              cacheFile: cachePath == null ? null : fileForPath(cachePath),
            );
          }
          final source = cachedSource;
          final label = source == null ? 'direct_stream' : 'lock_cache';
          final ready = await _replaceLoadedSource(
            songId: song.id,
            label: label,
            ownsSource: isCurrent,
            setSource: (player) {
              final loading = source == null
                  ? player.setUrl(url)
                  : player.setAudioSource(source);
              return awaitStreamLoad(
                player,
                loading,
                label: label,
                canBypassProxy: source != null && cacheOriginal,
              );
            },
          );
          if (!ready || !isCurrent()) return false;
          _currentStreamUrl = url;
          _usingLockCachingSource = source != null;
          _setStreamContext(
            songId: song.id,
            format: format,
            maxBitRate: maxBitRate,
            seekByReloadStream: useServerOffset,
          );
          _replaceDownloadProgressSubscription(null);
          if (source != null && cachePath != null) {
            final path = cachePath;
            // ignore: experimental_member_use
            _replaceDownloadProgressSubscription(
              source.downloadProgressStream.listen((progress) {
                if (isCurrent() && state.duration > Duration.zero) {
                  state = state.copyWith(
                    bufferedPosition: Duration(
                      milliseconds: (state.duration.inMilliseconds * progress)
                          .round(),
                    ),
                  );
                }
                if (progress >= 1.0) {
                  _registerCacheFromFile(path, song.id, libraryId, quality);
                }
              }),
            );
          }
          return true;
        },
      );
    }

    bool ready;
    try {
      ready = await loadSource(cache: cacheOriginal);
    } on PlaybackRouteUnavailable {
      rethrow;
    } on PlayerInterruptedException {
      rethrow;
    } catch (_) {
      if (!isCurrent()) return;
      // A cache/proxy error can still permit a direct load. Apple HTTP can
      // alternatively use just_audio's local proxy for a direct-source error.
      final canUseProxy =
          _isApplePlatform && attemptedRoute.url.startsWith('http://');
      if (!cacheOriginal && !canUseProxy) rethrow;
      ready = await loadSource(cache: !cacheOriginal);
    }
    if (!ready || !isCurrent()) return;
    await _syncPlaybackAfterSourceReady();
    if (!isCurrent() || !_hasCurrentLoadedSource) return;
    await _applyPendingSeekIfNeeded();
    if (!isCurrent() || !_hasCurrentLoadedSource) return;
    state = state.copyWith(
      currentQuality: quality,
      playbackSource: PlaybackSource.stream,
      currentBitRateKbps: _resolveCurrentBitRateKbps(
        song: song,
        quality: quality,
        source: PlaybackSource.stream,
        maxBitRate: maxBitRate,
      ),
    );
    _clearCurrentPlaybackRetry(reason: 'playback_ready_stream');
    if (_audioPlayer?.playing == true) {
      await _scrobble(song.id, submission: false);
      if (isCurrent()) _preCacheNextSong();
    }
  }

  /// 判断格式是否需要强制转码
  /// 返回 null 表示直接使用原始格式，返回格式字符串表示需要转码
  String? _needsTranscoding(String? suffix) {
    if (suffix == null) return null;

    final lowerSuffix = suffix.toLowerCase();

    // macOS/iOS 原生支持 m4a/alac（AVFoundation/CoreAudio），无需转码
    // 所有平台都不支持的格式
    const universallyUnsupported = [
      'ape', // Monkey's Audio
      'wv', // WavPack
      'tta', // True Audio
      'dff', // DSD
      'dsf', // DSD
      'tak', // TAK
    ];

    if (universallyUnsupported.contains(lowerSuffix)) {
      return 'mp3';
    }

    // Android 上 m4a/alac 支持不完整，需要转码
    if (!_isApplePlatform) {
      const androidUnsupported = [
        'm4a', // 可能包含 ALAC 编码，Android 支持不完整
        'alac', // Apple Lossless
      ];
      if (androidUnsupported.contains(lowerSuffix)) {
        return 'mp3';
      }
    }

    // 其他格式优先尝试原始格式播放
    // 支持的格式包括：mp3, aac, flac, ogg, opus, wav 等
    return null;
  }

  int _normalizeBitRateKbps(int? bitRate) {
    if (bitRate == null || bitRate <= 0) return 0;
    // 兼容个别场景可能传入 bps（例如 320000）。
    if (bitRate >= 10000) return bitRate ~/ 1000;
    return bitRate;
  }

  int _parseBitRateFromText(String? text) {
    if (text == null) return 0;
    final match = RegExp(
      r'(\d{2,4})\s*kbps',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return 0;
    return int.tryParse(match.group(1) ?? '') ?? 0;
  }

  int _resolveCurrentBitRateKbps({
    required Song song,
    required AudioQualityLevel quality,
    required PlaybackSource source,
    int? maxBitRate,
  }) {
    final songBitRate = _normalizeBitRateKbps(song.bitRate);
    if (song.isPreview) {
      if (songBitRate > 0) return songBitRate;
      return _parseBitRateFromText(song.previewQualityLabel);
    }

    switch (source) {
      case PlaybackSource.downloaded:
        return songBitRate;
      case PlaybackSource.cached:
        if (quality != AudioQualityLevel.original &&
            quality.maxBitRate != null) {
          return quality.maxBitRate!;
        }
        return songBitRate;
      case PlaybackSource.stream:
        if (maxBitRate != null && maxBitRate > 0) return maxBitRate;
        if (quality != AudioQualityLevel.original &&
            quality.maxBitRate != null) {
          return quality.maxBitRate!;
        }
        return songBitRate;
    }
  }

  void _scheduleSongRemoteRefresh(Song song, int session) {
    unawaited(() async {
      final activeAddress = await _ensureActiveAddressForPlayback(
        session: session,
        reason: 'song_remote_refresh',
        logFailure: false,
      );
      if (activeAddress == null ||
          !mounted ||
          _playDebugSession != session ||
          state.currentSong?.id != song.id) {
        return;
      }
      unawaited(_updateMediaItemArtwork());
      await _enrichSongMetadata(song.id, session);
    }());
  }

  Future<ServerAddress?> _ensureActiveAddressForPlayback({
    required int session,
    required String reason,
    bool logFailure = true,
  }) async {
    if (_ref.read(connectivityMonitorProvider).observedNetworkType ==
        NetworkType.none) {
      return null;
    }
    _ref.read(activeLibrarySynchronizerProvider);
    final pool = _ref.read(addressPoolProvider);
    try {
      if (pool.addresses.isEmpty) {
        await _ref.read(ensureActiveAddressProvider)();
        if (!mounted || session != _playDebugSession) return null;
      }
      final route = pool.readyAddress ?? await pool.waitForReadyAddress();
      if (!mounted ||
          session != _playDebugSession ||
          route == null ||
          route.libraryId != _sessionLibraryId ||
          _ref.read(activeLibraryProvider)?.id != route.libraryId) {
        return null;
      }
      return route;
    } catch (error) {
      if (logFailure) {
        Logger.warnWithTag('API', 'failed to select route for $reason', error);
      }
      return null;
    }
  }

  void setControlCenterLyric(ControlCenterLyric? lyric) {
    _audioHandler?.setControlCenterLyric(lyric);
  }

  /// 更新通知栏媒体信息
  void _updateMediaItem(Song song) {
    final handler = _audioHandler;
    if (handler == null) return;
    final mediaItem = MediaItem(
      id: song.id,
      title: song.title,
      artist: song.artist ?? 'Unknown Artist',
      album: song.album ?? 'Unknown Album',
      duration: song.duration != null
          ? Duration(seconds: song.duration!)
          : null,
    );
    handler.updateMediaItem(mediaItem, position: state.position);
    unawaited(_updateMediaItemArtwork());
  }

  Future<void> _updateMediaItemArtwork({bool coverChanged = false}) async {
    final handler = _audioHandler;
    final libraryId = _sessionLibraryId;
    final song = state.currentSong;
    if (handler == null || libraryId == null || song == null) return;
    final item = handler.originalItem;
    if (item == null || item.id != song.id) return;
    if (item.artUri != null && !coverChanged) return;
    final session = _playDebugSession;
    try {
      final address = _ref.read(activeAddressProvider);
      final hasRoute =
          address?.libraryId == libraryId &&
          address?.status == ServerAddressStatus.ok;
      final uri = await loadMediaItemArtwork(
        song: song,
        libraryId: libraryId,
        cache: AudioService.cacheManager,
        cacheOnly: _restoredSourcePending && !hasRoute,
        serverCoverUrl: (id) {
          if (!_isPlaybackContextCurrent(session: session, songId: song.id)) {
            return null;
          }
          final client = _apiClient;
          final library = client.library;
          if (library == null ||
              library.id != libraryId ||
              !library.addresses.any(
                (address) => address.url == client.dio.options.baseUrl,
              )) {
            return null;
          }
          return client.getCoverArtUrl(id, size: playerArtworkSize);
        },
      );
      if (uri != null &&
          _isPlaybackContextCurrent(session: session, songId: song.id) &&
          state.currentSong?.artworkReference == song.artworkReference) {
        handler.updateArtwork(item, uri);
      }
    } catch (error) {
      Logger.debug(
        'Media session artwork unavailable for song ${song.id}: ${error.runtimeType}',
      );
    }
  }

  /// A paused queue can outlive a server rescan. Refresh its current track as
  /// soon as the library is reachable, without starting playback.
  void refreshCurrentSongWhenOnline() {
    final song = state.currentSong;
    final address = _ref.read(activeAddressProvider);
    if (song == null ||
        song.isPreview ||
        address == null ||
        address.libraryId != _sessionLibraryId ||
        address.status != ServerAddressStatus.ok) {
      return;
    }
    unawaited(_enrichSongMetadata(song.id, _playDebugSession));
  }

  Future<void> _enrichSongMetadata(String songId, int session) async {
    final request = (session, songId);
    if (_metadataRequest == request) return;
    _metadataRequest = request;
    try {
      final fullSong = await _musicRepository.getSong(songId);
      if (fullSong == null) return;
      // 会话已切换 → 丢弃
      if (!mounted || _playDebugSession != session) return;
      final current = state.currentSong;
      if (current == null || current.id != songId) return;
      final coverArt = fullSong.coverArt?.trim();
      final hasNewCover =
          coverArt != null &&
          coverArt.isNotEmpty &&
          coverArt != current.coverArt?.trim();
      final gain = ReplayGain.merge(current.replayGain, fullSong.replayGain);
      final needsUpdate =
          hasNewCover ||
          !identical(gain, current.replayGain) ||
          current.suffix == null ||
          current.bitRate == null ||
          current.bitDepth == null ||
          current.samplingRate == null ||
          current.channelCount == null;
      if (!needsUpdate) return;
      final enriched = current.copyWith(
        replayGain: gain,
        coverArt: hasNewCover ? coverArt : current.coverArt,
        suffix: current.suffix ?? fullSong.suffix,
        bitRate: current.bitRate ?? fullSong.bitRate,
        bitDepth: current.bitDepth ?? fullSong.bitDepth,
        samplingRate: current.samplingRate ?? fullSong.samplingRate,
        channelCount: current.channelCount ?? fullSong.channelCount,
      );
      if (mounted && state.currentSong?.id == songId) {
        final queue = List<Song>.of(state.queue);
        for (var i = 0; i < queue.length; i++) {
          if (queue[i].id != songId) continue;
          if (i == state.currentIndex) {
            queue[i] = enriched;
          } else if (hasNewCover) {
            queue[i] = queue[i].copyWith(coverArt: coverArt);
          }
        }
        state = state.copyWith(currentSong: enriched, queue: queue);
        if (hasNewCover) unawaited(_updateMediaItemArtwork(coverChanged: true));
        if (_currentStreamSongId == songId &&
            _sourcePositionOffset == Duration.zero) {
          final useServerTimeOffsetSeek = shouldUseServerTimeOffsetSeek(
            requestedFormat: _currentStreamFormat,
            requestedMaxBitRate: _currentStreamMaxBitRate,
            sourceFormat: enriched.suffix,
            sourceBitRate: enriched.bitRate,
          );
          if (useServerTimeOffsetSeek != _seekByReloadStream) {
            _seekByReloadStream = useServerTimeOffsetSeek;
            _seekDbg(
              'updated timeOffset seek after metadata refresh '
              'song=$songId bitRate=${enriched.bitRate} '
              'maxBitRate=$_currentStreamMaxBitRate '
              'enabled=$useServerTimeOffsetSeek',
            );
          }
        }
      }
    } catch (e) {
      Logger.debug('Failed to enrich song metadata for $songId: $e');
    } finally {
      if (_metadataRequest == request) _metadataRequest = null;
    }
  }

  /// 启动播放但不阻塞当前流程。
  /// just_audio 的 play() Future 会在暂停/结束时才完成，不能在切歌流程里 await。
  void _startPlayback({bool fadeIn = true}) {
    final player = _audioPlayer;
    _checkSleepDeadline();
    if (player == null || !_playRequested) return;
    if (fadeIn) _volume.fadeIn(_halfCrossfade);
    final generation = _sourceGeneration;
    unawaited(
      player.play().catchError((error) {
        Logger.warn('Failed to start playback', error);
        if (generation == _sourceGeneration &&
            (isPlaybackConnectionError(error) ||
                isAmbiguousPlaybackSourceError(error))) {
          _handleStreamInterruption();
        }
      }),
    );
  }

  void _setPlayRequested(bool requested) {
    _playRequested = requested;
    if (state.pendingPlayIntent != null &&
        state.pendingPlayIntent != requested) {
      state = state.copyWith(pendingPlayIntent: requested);
    }
  }

  void _finishPreparingSong(int session) {
    if (mounted &&
        session == _playDebugSession &&
        state.pendingPlayIntent != null) {
      state = state.copyWith(
        clearPendingPlayIntent: true,
        isPlaying: _audioPlayer?.playing ?? false,
      );
    }
  }

  Future<void> _syncPlaybackAfterSourceReady() async {
    final session = _playDebugSession;
    if (_playRequested) {
      await _applyPendingSeekIfNeeded();
      if (!mounted || _playDebugSession != session) return;
    }
    if (_playRequested) {
      _startPlayback();
      _finishPreparingSong(session);
      return;
    }

    final transport = _transportRequestGeneration;
    final pausing = _audioPlayer?.pause();
    _finishPreparingSong(session);
    await pausing;
    if (!mounted ||
        _playDebugSession != session ||
        _transportRequestGeneration != transport) {
      return;
    }
    _cancelFade();
    if (state.isPlaying) {
      state = state.copyWith(isPlaying: false);
    }
  }

  // ---------------------------------------------------------------------------
  // 淡入淡出
  // ---------------------------------------------------------------------------

  Duration get _halfCrossfade =>
      Duration(milliseconds: _ref.read(crossfadeDurationMsProvider) ~/ 2);

  void _cancelFade() => _volume.restore();

  Future<void> _fadeOut() async {
    final duration = _halfCrossfade;
    if (duration > Duration.zero && _audioPlayer?.playing == true) {
      await _volume.fadeOut(duration);
    }
  }

  void setSleepTimer(Duration duration) {
    if (state.currentSong == null || duration <= Duration.zero) return;
    _setSleepTimer(SleepTimerState(deadlineAt: DateTime.now().add(duration)));
  }

  void setSleepTimerEndOfTrack() {
    if (state.currentSong != null) {
      _setSleepTimer(const SleepTimerState(endOfTrack: true));
    }
  }

  void extendSleepTimer() {
    if (!state.sleepTimer.isActive) return;
    final now = DateTime.now();
    final deadline = state.sleepTimer.deadlineAt;
    final start = deadline != null && deadline.isAfter(now) ? deadline : now;
    _setSleepTimer(
      SleepTimerState(deadlineAt: start.add(const Duration(minutes: 15))),
    );
  }

  void cancelSleepTimer() {
    if (state.sleepTimer.isActive) _setSleepTimer(const SleepTimerState());
  }

  void _setSleepTimer(SleepTimerState timer) {
    _sleepWakeup?.cancel();
    _sleepWakeup = null;
    _stoppingForSleep = false;
    state = state.copyWith(sleepTimer: timer);
    _volume.setSleepLevel(1);
    _checkSleepDeadline();
  }

  void _checkSleepDeadline() {
    final timer = state.sleepTimer;
    final deadline = timer.deadlineAt;
    if (deadline == null || _stoppingForSleep) return;
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _volume.setSleepLevel(0);
      unawaited(_pauseForSleep(timer));
      return;
    }
    Duration next;
    if (remaining > _sleepFadeDuration) {
      if (_sleepWakeup?.isActive == true) return;
      next = remaining - _sleepFadeDuration;
    } else {
      _volume.setSleepLevel(
        remaining.inMicroseconds / _sleepFadeDuration.inMicroseconds,
      );
      const step = Duration(milliseconds: 40);
      next = remaining < step ? remaining : step;
    }
    _sleepWakeup?.cancel();
    _sleepWakeup = Timer(next, _checkSleepDeadline);
  }

  Future<void> _pauseForSleep(SleepTimerState timer) async {
    if (_stoppingForSleep) return;
    _stoppingForSleep = true;
    _setPlayRequested(false);
    ++_transportRequestGeneration;
    _sleepWakeup?.cancel();
    _clearCurrentPlaybackRetry(reason: 'sleep_timer');
    try {
      await _audioPlayer?.pause();
    } finally {
      if (mounted && identical(state.sleepTimer, timer)) {
        _cancelFade();
        cancelSleepTimer();
      }
    }
  }

  String _queueLabel(PlayerState snapshot) => snapshot.sourceLabel.isNotEmpty
      ? snapshot.sourceLabel
      : snapshot.currentSong?.title ?? '播放队列';

  PlayerState _createQueue(
    List<Song> songs,
    int index, {
    required bool albumQueue,
    required String? sourceLabel,
    required bool temporaryPreview,
    required bool shuffle,
  }) {
    final album = songs[index].album;
    final label = sourceLabel?.trim();
    final round = shuffle && !temporaryPreview
        ? const QueueOrder().shuffle(songs, index, _random)
        : null;
    return PlayerState(
      queue: round?.songs ?? List<Song>.of(songs),
      currentIndex: round?.index ?? index,
      order: round?.order ?? const QueueOrder(),
      albumQueue: albumQueue,
      shuffleEnabled: shuffle,
      loopMode: shuffle ? LoopMode.off : state.loopMode,
      sourceLabel: temporaryPreview
          ? '临时试听'
          : label != null && label.isNotEmpty
          ? label
          : albumQueue && album != null
          ? '专辑 · $album'
          : songs.length == 1
          ? songs.first.title
          : '本库音乐',
      isPreviewSession: temporaryPreview,
    );
  }

  /// A replacement is undoable; ordinary transport commands keep this queue.
  Future<void> playQueue(
    List<Song> songs, {
    int startIndex = 0,
    bool albumQueue = false,
    String? sourceLabel,
  }) async {
    if (startIndex < 0 || startIndex >= songs.length) return;
    await playSong(
      songs[startIndex],
      queue: List<Song>.of(songs),
      index: startIndex,
      albumQueue: albumQueue,
      sourceLabel: sourceLabel,
    );
  }

  Future<void> playShuffledQueue(
    List<Song> songs, {
    String? sourceLabel,
  }) async {
    if (songs.isEmpty) return;
    final index = _random.nextInt(songs.length);
    await playSong(
      songs[index],
      queue: List<Song>.of(songs),
      index: index,
      shuffle: true,
      sourceLabel: sourceLabel,
    );
  }

  Future<void> restorePreviousQueue() async {
    final saved = _previousQueue;
    if (saved == null || saved.currentSong == null) return;
    await playSong(
      saved.currentSong!,
      restore: saved,
      startPosition: saved.position,
      autoPlay: saved.isPlaying && _playRequested,
    );
  }

  /// Resolve externally before replacing the source. A slow link must not
  /// interrupt a newer preview, a pause, a library switch, or a formal play.
  Future<void> playPreviewSong(Song song) async {
    final request = ++_previewRequest;
    final session = _playDebugSession;
    final transport = _transportRequestGeneration;
    bool valid() =>
        mounted &&
        request == _previewRequest &&
        session == _playDebugSession &&
        transport == _transportRequestGeneration;
    late final Song resolved;
    try {
      resolved = await _ref
          .read(externalTrackMediaProvider)
          .resolvePreview(song);
    } catch (error) {
      if (!valid()) return;
      Logger.warn('Failed to resolve preview', error);
      ToastNotifier.show('试听链接解析失败');
      if (state.isPreviewSession) await restorePreviousQueue();
      return;
    }
    if (!valid()) return;
    await playSong(resolved, temporaryPreview: true);
  }

  Future<void> _playPreviewSongInternal(
    Song song, {
    required List<Song> queue,
    required int index,
    required int debugSession,
    required PlayerState Function(
      Song, {
      List<Song>? resolvedQueue,
      int? resolvedIndex,
    })
    selectTrack,
    required bool preResolved,
    required Duration startPosition,
    bool autoPlay = true,
    required void Function(String) onNetworkFailure,
  }) async {
    _transportRequestGeneration += 1;
    bool isCurrentSession() =>
        _isPlaybackContextCurrent(session: debugSession, songId: song.id);

    late final Song resolvedSong;
    try {
      resolvedSong = preResolved
          ? song
          : await _ref.read(externalTrackMediaProvider).resolvePreview(song);
    } catch (e) {
      Logger.error('Failed to resolve preview song', e);
      if (_playDebugSession == debugSession) {
        _pendingQueueIndex = null;
        if (state.isPreviewSession && _previousQueue != null) {
          ToastNotifier.show('试听链接解析失败，返回原队列');
          await restorePreviousQueue();
        } else if (_previewConnectionFailed(e)) {
          onNetworkFailure('试听音源暂时无法连接');
        } else {
          ToastNotifier.show('试听链接解析失败');
        }
      }
      return;
    }
    if (_playDebugSession != debugSession) return;

    final streamUrl = resolvedSong.previewStreamUrl?.trim() ?? '';
    final previewHeaders = resolvedSong.previewRequestHeaders;
    await _fadeOut();
    if (_playDebugSession != debugSession) return;
    if (_audioPlayer?.playing == true) {
      await _audioPlayer?.pause();
      if (_playDebugSession != debugSession) return;
    }
    if (!autoPlay) _cancelFade();

    _downloadProgressSubscription?.cancel();
    _downloadProgressSubscription = null;
    _clearPendingSeek();
    _usingLockCachingSource = false;
    _currentStreamUrl = null;
    _invalidateLoadedSource(reason: 'play_preview_started');
    _invalidateSeekRequests();
    _clearStreamContext();
    _isHandlingCompletion = false;
    _completionHandlingSongId = null;
    _lastPolledPlayerPosition = Duration.zero;
    _stagnantPositionTicks = 0;
    _lastStagnantLogTick = -1;
    _lastIgnoredSyntheticPositionLogTick = -1;
    _syntheticPositionFallbackActive = false;
    _loggedDurationUnavailableForSong = false;

    _isRestoringPlaybackSession = false;
    final liveIndex = _pendingQueueIndex;
    final previewQueue = resolvePreviewPlaybackQueue(
      queue: liveIndex == null ? queue : state.queue,
      preferredIndex: liveIndex ?? index,
      unresolvedSong: song,
      resolvedSong: resolvedSong,
    );
    final playQueue = previewQueue.queue;
    final playIndex = previewQueue.index;
    state = selectTrack(
      resolvedSong,
      resolvedQueue: playQueue,
      resolvedIndex: playIndex,
    );

    if (startPosition > Duration.zero) {
      _pendingSeekSongId = resolvedSong.id;
      _pendingSeekPosition = startPosition;
    }
    _updateMediaItem(resolvedSong);

    try {
      _playDbg(
        'sid=$debugSession preview setUrl song=${resolvedSong.id} '
        'queue=${playQueue.length} index=$playIndex '
        'url=${_summarizeStreamUrl(streamUrl)} '
        'headers=${previewHeaders.keys.join(",")}',
      );
      final sourceReady = await _replaceLoadedSource(
        songId: resolvedSong.id,
        label: 'preview',
        ownsSource: () => _isPlaybackContextCurrent(
          session: debugSession,
          songId: resolvedSong.id,
        ),
        setSource: (player) async {
          await player.setUrl(streamUrl, headers: previewHeaders);
        },
      );
      if (!sourceReady) return;
      _usingLockCachingSource = false;
      _currentStreamUrl = streamUrl;
      _setStreamContext(
        songId: resolvedSong.id,
        format: null,
        maxBitRate: null,
        seekByReloadStream: false,
      );
      await _syncPlaybackAfterSourceReady();
      if (!isCurrentSession() || !_hasCurrentLoadedSource) return;
      await _applyPendingSeekIfNeeded();
      if (!isCurrentSession() || !_hasCurrentLoadedSource) return;
      state = state.copyWith(
        currentQuality: AudioQualityLevel.original,
        playbackSource: PlaybackSource.stream,
        currentBitRateKbps: _resolveCurrentBitRateKbps(
          song: resolvedSong,
          quality: AudioQualityLevel.original,
          source: PlaybackSource.stream,
          maxBitRate: _normalizeBitRateKbps(resolvedSong.bitRate),
        ),
      );
      _clearCurrentPlaybackRetry(reason: 'playback_ready_preview');
    } catch (e) {
      Logger.error('Failed to play preview song', e);
      if (_playDebugSession != debugSession) {
        _playDbg(
          'sid=$debugSession preview abandoned after failure '
          '(current=$_playDebugSession)',
        );
        return;
      }
      // Preview URLs belong to the external source, independent of the library.
      if (e is PlayerInterruptedException) return;
      if (state.isPreviewSession && _previousQueue != null) {
        ToastNotifier.show('试听播放失败，返回原队列');
        await restorePreviousQueue();
        return;
      }
      if (_previewConnectionFailed(e)) {
        _scheduleCurrentPlaybackRetry(
          song: resolvedSong,
          isPreview: true,
          autoPlay: _playRequested,
        );
        onNetworkFailure('试听音源暂时无法连接');
        return;
      }
      ToastNotifier.show('试听播放失败');
    }
  }

  /// 试听歌曲可以先作为普通队列项加入；真正轮到播放时再补齐临时 URL。
  /// 播放/暂停
  Future<void> togglePlayPause() async {
    if (state.pauseControlVisible) {
      await pause();
    } else {
      await play();
    }
  }

  /// 暂停（带淡出）
  Future<void> pause() async {
    Logger.infoWithTag(_playerLogTag, 'pause requested');
    _setPlayRequested(false);
    _clearCurrentPlaybackRetry(reason: 'user_paused');
    final playbackSession = _playDebugSession;
    final transport = ++_transportRequestGeneration;
    await _fadeOut();
    if (!mounted ||
        playbackSession != _playDebugSession ||
        transport != _transportRequestGeneration) {
      return;
    }
    await _audioPlayer?.pause();
    if (mounted && transport == _transportRequestGeneration) _cancelFade();
  }

  Future<void> stop() {
    Logger.infoWithTag(_playerLogTag, 'stop requested');
    _playRequested = false;
    _finishPreparingSong(_playDebugSession);
    ++_playDebugSession;
    ++_transportRequestGeneration;
    _pendingQueueIndex = null;
    _cancelFade();
    _clearCurrentPlaybackRetry(reason: 'user_stopped');
    _invalidateLoadedSource(reason: 'user_stopped');
    return _audioStopped =
        _audioHandler?.stopSession() ??
        _audioPlayer?.stop() ??
        Future<void>.value();
  }

  /// 恢复暂停的曲目；已自然播完的曲目从头开始。
  Future<void> play() {
    final song = state.currentSong;
    if (song == null) return Future.value();
    Logger.infoWithTag(_playerLogTag, 'play requested');
    if (_stoppingForSleep) cancelSleepTimer();
    _setPlayRequested(true);
    if (state.pendingPlayIntent != null) {
      ++_transportRequestGeneration;
      return Future.value();
    }
    final completed =
        _audioPlayer?.processingState == ProcessingState.completed;
    if (_restoredSourcePending ||
        _loadedSourceSongId != song.id ||
        _audioPlayer?.processingState == ProcessingState.idle ||
        completed) {
      return playSong(
        song,
        queue: state.queue,
        index: state.currentIndex,
        startPosition: completed ? Duration.zero : state.position,
      );
    }
    ++_transportRequestGeneration;
    _cancelFade();
    _startPlayback(fadeIn: false);
    return Future<void>.value();
  }

  /// 上一首按真正经过的队列条目返回，即使跨过一次洗牌。
  Future<void> previous() async {
    if (!state.hasPrevious) return;
    Logger.infoWithTag(_playerLogTag, 'previous requested');
    final history = state.order.history;
    final index = history.isNotEmpty
        ? history.last
        : (state.currentIndex - 1) % state.queue.length;
    await playSong(
      state.queue[index],
      queue: state.queue,
      index: index,
      previousStep: true,
    );
  }

  Future<void> next() async {
    if (!state.hasNext) return;
    Logger.infoWithTag(_playerLogTag, 'next requested');
    if (state.isPreviewSession && _previousQueue != null) {
      await restorePreviousQueue();
      return;
    }
    final forward = state.order.forward;
    if (forward.isNotEmpty) {
      await skipToQueueItem(forward.last);
      return;
    }
    final index = state.currentIndex + 1;
    if (state.shuffleEnabled &&
        !state.isPreviewSession &&
        index == state.queue.length) {
      final next = state.order.shuffle(
        state.queue,
        state.currentIndex,
        _random,
        nextRound: true,
      );
      await playSong(
        next.songs.first,
        editedQueue: state.copyWith(
          queue: next.songs,
          currentIndex: 0,
          order: next.order,
        ),
      );
      return;
    }
    await skipToQueueItem(index % state.queue.length);
  }

  /// 跳转到指定位置
  Future<void> seek(Duration position) async {
    if (_restoredSourcePending) {
      state = state.copyWith(position: _normalizeSeekPosition(position));
      _persistPlaybackSession();
      return;
    }
    final player = _audioPlayer;
    final currentSongId = state.currentSong?.id;
    if (player == null || currentSongId == null) return;

    final seekGeneration = ++_seekRequestGeneration;
    final playbackSession = _playDebugSession;
    bool isCurrentSeek() => _isSeekRequestCurrent(
      seekGeneration: seekGeneration,
      playbackSession: playbackSession,
      songId: currentSongId,
    );
    bool ownsSource() => _isPlaybackContextCurrent(
      session: playbackSession,
      songId: currentSongId,
    );
    final target = _normalizeSeekPosition(position);
    final canSeekNow = canSeekLoadedPlayerSource(
      processingState: player.processingState,
      loadedSourceSongId: _loadedSourceSongId,
      currentSongId: currentSongId,
    );
    _seekDbg(
      'seek request song=$currentSongId target=$target '
      'playerPos=${player.position} state=${player.processingState.name} '
      'canSeekNow=$canSeekNow loadedSource=$_loadedSourceSongId '
      'lockCache=$_usingLockCachingSource',
    );

    if (!canSeekNow) {
      _pendingSeekSongId = currentSongId;
      _pendingSeekPosition = target;
      _seekDbg('seek queued pendingSong=$_pendingSeekSongId pending=$target');
      if (mounted) {
        state = state.copyWith(position: target);
      }
      return;
    }

    _activeSeekGeneration = seekGeneration;
    _activeSeekSongId = currentSongId;

    // 可立即 seek 时，先把 UI 锚定到目标位置，避免等待底层回调期间回退到旧进度。
    if (mounted) {
      state = state.copyWith(position: target);
    }
    if (_usingLockCachingSource) {
      _syntheticPositionFallbackActive = true;
      _seekDbg('seek anchor synthetic position target=$target');
    }

    _clearPendingSeek();
    try {
      await _seekWithFallback(
        target,
        songId: currentSongId,
        isCurrentSeek: isCurrentSeek,
        ownsSource: ownsSource,
      );
      if (isCurrentSeek() && mounted) {
        state = state.copyWith(position: target);
      }
    } finally {
      _releaseSeekAnchor(seekGeneration);
      _schedulePendingSeekIfReady();
    }
  }

  /// 跳转到队列中的指定歌曲
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    Logger.infoWithTag(_playerLogTag, 'queue select index=$index');

    final song = state.queue[index];
    await playSong(song, queue: state.queue, index: index);
  }

  /// 设置循环模式
  Future<void> setLoopMode(LoopMode mode) async {
    if (mounted) {
      state = state.copyWith(
        loopMode: mode,
        stopAfterQueue: state.stopAfterQueue && mode != LoopMode.one,
      );
    }
    final modeToPersist = state.shuffleEnabled
        ? PlaybackMode.shuffle
        : (mode == LoopMode.one
              ? PlaybackMode.repeatOne
              : PlaybackMode.repeatAll);
    await _persistPlaybackMode(modeToPersist);
  }

  /// 切换循环模式
  Future<void> toggleLoopMode() async {
    final nextMode = switch (state.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    await setLoopMode(nextMode);
  }

  Future<void> setShuffleEnabled(bool enabled) =>
      setPlaybackMode(enabled ? PlaybackMode.shuffle : PlaybackMode.repeatAll);

  Future<void> toggleShuffle() async {
    await setShuffleEnabled(!state.shuffleEnabled);
  }

  bool _previewConnectionFailed(Object error) {
    if (isPlaybackConnectionError(error)) return true;
    // A library ping cannot verify an external preview server.
    return isAmbiguousPlaybackSourceError(error) &&
        _ref.read(connectivityMonitorProvider).observedNetworkType ==
            NetworkType.none;
  }

  /// 当前播放模式（三态）
  PlaybackMode get playbackMode {
    if (state.shuffleEnabled) return PlaybackMode.shuffle;
    if (state.loopMode == LoopMode.one) return PlaybackMode.repeatOne;
    return PlaybackMode.repeatAll;
  }

  /// 设置三态播放模式
  Future<void> setPlaybackMode(PlaybackMode mode, {bool persist = true}) async {
    if (!mounted) return;
    final shuffle = mode == PlaybackMode.shuffle;
    QueueArrangement? layout;
    if (shuffle != state.shuffleEnabled &&
        state.queue.isNotEmpty &&
        !state.isPreviewSession) {
      layout = shuffle
          ? state.order.shuffle(state.queue, state.currentIndex, _random)
          : state.order.unshuffle(state.queue, state.currentIndex);
      final pending = _pendingQueueIndex;
      if (pending != null) _pendingQueueIndex = layout.oldToNew[pending];
    }
    state = state.copyWith(
      shuffleEnabled: shuffle,
      loopMode: mode == PlaybackMode.repeatOne ? LoopMode.one : LoopMode.off,
      stopAfterQueue: state.stopAfterQueue && mode != PlaybackMode.repeatOne,
      queue: layout?.songs,
      albumQueue: state.albumQueue,
      currentIndex: layout?.index,
      order: layout?.order,
    );
    if (persist && !state.isPreviewSession) await _persistPlaybackMode(mode);
  }

  void setStopAfterQueue(bool enabled) {
    state = state.copyWith(
      stopAfterQueue: enabled,
      loopMode: enabled ? LoopMode.off : null,
    );
  }

  /// 循环切换三态播放模式：
  /// 随机 -> 列表循环 -> 单曲循环 -> 随机
  Future<void> cyclePlaybackMode() async {
    final nextMode = switch (playbackMode) {
      PlaybackMode.shuffle => PlaybackMode.repeatAll,
      PlaybackMode.repeatAll => PlaybackMode.repeatOne,
      PlaybackMode.repeatOne => PlaybackMode.shuffle,
    };
    await setPlaybackMode(nextMode);
  }

  Future<void> _restorePlaybackMode() async {
    try {
      final storedMode = await LocalStorage.getPlaybackMode();
      final mode = PlaybackMode.values.firstWhere(
        (item) => item.name == storedMode,
        orElse: () => PlaybackMode.repeatAll,
      );
      await setPlaybackMode(mode, persist: false);
      Logger.infoWithTag(_playerLogTag, 'playback mode restored: ${mode.name}');
    } catch (e) {
      Logger.warnWithTag(_playerLogTag, 'failed to restore playback mode', e);
    }
  }

  Future<void> _persistPlaybackMode(PlaybackMode mode) async {
    try {
      await LocalStorage.setPlaybackMode(mode.name);
    } catch (e) {
      Logger.warnWithTag(
        _playerLogTag,
        'failed to persist playback mode: ${mode.name}',
        e,
      );
    }
  }

  void _switchPlaybackLibrary(String? libraryId) {
    if (_sessionLibraryId == libraryId) return;
    cancelSleepTimer();
    _playRequested = false;
    _playbackSessionPersistTimer?.cancel();
    _playbackSessionPersistTimer = null;
    final hadLibrary = _sessionLibraryId != null;
    _persistPlaybackSession();
    _sessionLibraryId = libraryId;
    _isRestoringPlaybackSession = true;
    _restoredSourcePending = false;
    final generation = ++_playDebugSession;
    _pendingQueueIndex = null;
    ++_transportRequestGeneration;
    _cancelFade();
    _replaceDownloadProgressSubscription(null);
    _clearPendingSeek();
    _clearStreamContext();
    _invalidateLoadedSource(reason: 'library_changed');
    _invalidateSeekRequests();
    _previousQueue = null;
    _clearCurrentPlaybackRetry(reason: 'library_changed');
    _usingLockCachingSource = false;
    _currentStreamUrl = null;
    state = PlayerState(
      loopMode: state.loopMode,
      shuffleEnabled: state.shuffleEnabled,
    );
    final player = _audioPlayer;
    if (player != null && hadLibrary) {
      _audioHandler?.clearMediaItem();
      final stop = _audioHandler?.stopSession() ?? player.stop();
      _audioStopped = Future.wait([_audioStopped, stop]).then<void>(
        (_) {},
        onError: (Object e) {
          Logger.warnWithTag(
            _playerLogTag,
            'failed to stop outgoing library',
            e,
          );
        },
      );
    }
    if (libraryId != null) {
      unawaited(_restorePlaybackSession(libraryId, generation));
    }
  }

  void _schedulePersistPlaybackSession() {
    if (!mounted ||
        _isRestoringPlaybackSession ||
        _sessionLibraryId == null ||
        _playbackSessionPersistTimer != null) {
      return;
    }
    _playbackSessionPersistTimer = Timer(_playbackSessionPersistInterval, () {
      _playbackSessionPersistTimer = null;
      _persistPlaybackSession();
    });
  }

  Map<String, dynamic> _encodeQueue(PlayerState snapshot) => {
    'queue': snapshot.queue
        .map((song) => song.toJson())
        .toList(growable: false),
    'albumQueue': snapshot.albumQueue,
    'sourceLabel': snapshot.sourceLabel,
    'currentIndex': snapshot.currentIndex,
    'currentSongId': snapshot.currentSong?.id,
    'positionMs': snapshot.position.inMilliseconds,
    'isPlaying': snapshot.pauseControlVisible,
    'shuffle': snapshot.shuffleEnabled,
    'repeatOne': snapshot.loopMode == LoopMode.one,
    'stopAfterQueue': snapshot.stopAfterQueue,
    'order': snapshot.order.toJson(),
  };

  PlayerState? _decodeQueue(
    Map<String, dynamic> session, {
    bool previous = false,
  }) {
    final queue = _parsePlaybackSessionQueue(session['queue']);
    if (queue.isEmpty) return null;
    final index = _resolveRestoredQueueIndex(
      queue: queue,
      preferredIndex: _parseStoredInt(session['currentIndex']) ?? 0,
      currentSongId: session['currentSongId']?.toString(),
    );
    final song = queue[index];
    final storedMs = max(0, _parseStoredInt(session['positionMs']) ?? 0);
    final duration = Duration(seconds: song.duration ?? 0);
    final position = Duration(
      milliseconds: duration > Duration.zero
          ? min(duration.inMilliseconds, storedMs)
          : storedMs,
    );
    final shuffled = session['shuffle'] == null
        ? state.shuffleEnabled
        : session['shuffle'] == true;
    final repeatOne = session['repeatOne'] == null
        ? state.loopMode == LoopMode.one
        : session['repeatOne'] == true;
    final order = QueueOrder.restore(
      session['order'],
      queue.length,
      index,
      shuffled,
    );
    // A v2 queue has no explicit permutation. Start its first full round at
    // the remembered song rather than treating earlier rows as already heard.
    final round = shuffled && session['order'] == null
        ? order.shuffle(queue, index, _random)
        : null;
    return PlayerState(
      currentSong: song,
      queue: round?.songs ?? queue,
      currentIndex: round?.index ?? index,
      order: round?.order ?? order,
      shuffleEnabled: shuffled,
      loopMode: !shuffled && repeatOne ? LoopMode.one : LoopMode.off,
      stopAfterQueue: session['stopAfterQueue'] == true,
      albumQueue: session['albumQueue'] == true,
      sourceLabel: session['sourceLabel']?.toString() ?? '',
      position: position,
      duration: duration,
      isPlaying: previous && session['isPlaying'] == true,
    );
  }

  void _persistPlaybackSession() {
    final libraryId = _sessionLibraryId;
    if (!mounted || libraryId == null || _isRestoringPlaybackSession) return;
    // Snapshot now: a library switch or disposal can happen before the write.
    // Transient previews never replace the actual queue on disk.
    final current = state.isPreviewSession ? _previousQueue : state;
    final saved = state.isPreviewSession ? null : _previousQueue;
    final revision = _queueRevision;
    _sessionWrites = _sessionWrites
        .then((_) async {
          if (current == null || current.queue.isEmpty) {
            await LocalStorage.clearPlaybackSession(libraryId);
            _persistedQueueRevision = null;
          } else if (_persistedQueueRevision == revision) {
            await LocalStorage.savePlaybackProgress(
              libraryId,
              revision: revision,
              positionMs: current.position.inMilliseconds,
              playing: current.pauseControlVisible,
            );
          } else {
            await LocalStorage.savePlaybackSession(libraryId, {
              'version': 3,
              'revision': revision,
              ..._encodeQueue(current),
              if (saved != null) 'previous': _encodeQueue(saved),
              'updatedAt': DateTime.now().millisecondsSinceEpoch,
            });
            _persistedQueueRevision = revision;
          }
        })
        .catchError((Object e) {
          Logger.warnWithTag(
            _playerLogTag,
            'failed to persist playback session',
            e,
          );
        });
  }

  Future<void> _restorePlaybackSession(String libraryId, int generation) async {
    bool isCurrent() => mounted && _playDebugSession == generation;
    try {
      await Future.wait([_sessionWrites, _audioReady, _audioStopped]);
      if (!isCurrent()) return;
      final session = await LocalStorage.getPlaybackSession(libraryId);
      if (!isCurrent() || session == null) return;

      final current = _decodeQueue(session);
      if (current == null) return;
      final previous = session['previous'];
      final saved = previous is Map<String, dynamic>
          ? _decodeQueue(previous, previous: true)
          : null;
      _previousQueue = saved;
      // Never open audio or start playback just because the library changed.
      _restoredSourcePending = true;
      state = current.copyWith(
        restoreLabel: saved == null ? null : _queueLabel(saved),
      );
      _updateMediaItem(current.currentSong!);
      refreshCurrentSongWhenOnline();
      Logger.infoWithTag(
        _playerLogTag,
        'restored library=$libraryId queue=${current.queue.length} index=${current.currentIndex}',
      );
    } catch (e) {
      Logger.warnWithTag(
        _playerLogTag,
        'failed to restore playback session',
        e,
      );
    } finally {
      if (isCurrent()) _isRestoringPlaybackSession = false;
    }
  }

  List<Song> _parsePlaybackSessionQueue(Object? rawQueue) {
    if (rawQueue is! List) return const [];

    final queue = <Song>[];
    for (final item in rawQueue) {
      try {
        if (item is Map<String, dynamic>) {
          queue.add(Song.fromJson(item));
          continue;
        }
        if (item is Map) {
          final mapped = item.map(
            (key, value) => MapEntry(key.toString(), value),
          );
          queue.add(Song.fromJson(mapped));
        }
      } catch (e) {
        Logger.warnWithTag(
          _playerLogTag,
          'skip invalid song in playback session',
          e,
        );
      }
    }
    return queue;
  }

  int? _parseStoredInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  int _resolveRestoredQueueIndex({
    required List<Song> queue,
    required int preferredIndex,
    required String? currentSongId,
  }) {
    if (queue.isEmpty) return 0;

    if (currentSongId != null && currentSongId.isNotEmpty) {
      if (preferredIndex >= 0 &&
          preferredIndex < queue.length &&
          queue[preferredIndex].id == currentSongId) {
        return preferredIndex;
      }

      final matched = queue.indexWhere((song) => song.id == currentSongId);
      if (matched >= 0) return matched;
    }

    if (preferredIndex < 0) return 0;
    if (preferredIndex >= queue.length) return queue.length - 1;
    return preferredIndex;
  }

  bool _isSameQueueBySongId(List<Song> currentQueue, List<Song> nextQueue) {
    if (identical(currentQueue, nextQueue)) return true;
    if (currentQueue.length != nextQueue.length) return false;

    for (var i = 0; i < currentQueue.length; i++) {
      if (currentQueue[i].id != nextQueue[i].id) {
        return false;
      }
    }
    return true;
  }

  void _remapQueueReferences(int? Function(int) mapIndex) {
    final pending = _pendingQueueIndex;
    if (pending != null) {
      _pendingQueueIndex = mapIndex(pending);
      if (_pendingQueueIndex == null) {
        _finishPreparingSong(_playDebugSession);
        ++_playDebugSession;
        _cancelFade();
      }
    }
  }

  /// Move one occurrence to its final queue index without reloading the track.
  void moveQueueItem(int from, int to) {
    final queue = state.queue;
    if (from == to ||
        from < 0 ||
        to < 0 ||
        from >= queue.length ||
        to >= queue.length) {
      return;
    }
    int remap(int index) {
      if (index == from) return to;
      if (from < index && index <= to) return index - 1;
      if (to <= index && index < from) return index + 1;
      return index;
    }

    Logger.infoWithTag(_playerLogTag, 'queue move from=$from to=$to');
    final reordered = [...queue];
    reordered.insert(to, reordered.removeAt(from));
    _remapQueueReferences(remap);
    state = state.copyWith(
      queue: reordered,
      currentIndex: remap(state.currentIndex),
      order: state.order.move(from, to, remap),
    );
  }

  void addToQueue(Song song) => addAllToQueue([song]);

  // Edits initiated from the preview target the real queue, not the
  // disposable one-track preview that disappears as soon as it ends.
  PlayerState get _editableQueue =>
      state.isPreviewSession && _previousQueue != null
      ? _previousQueue!
      : state;

  void _updateEditedQueue(PlayerState updated) {
    if (state.isPreviewSession) {
      _previousQueue = updated;
      _queueRevision++;
      state = state.copyWith(restoreLabel: _queueLabel(updated));
      _persistPlaybackSession();
    } else {
      state = updated;
    }
  }

  void addAllToQueue(List<Song> songs, {bool albumQueue = false}) {
    if (songs.isEmpty) return;
    Logger.infoWithTag(_playerLogTag, 'queue add count=${songs.length}');
    final base = _editableQueue;
    if (base.queue.isEmpty || base.isPreviewSession) {
      final first = songs.first;
      final initial =
          _createQueue(
            songs,
            0,
            albumQueue: albumQueue,
            sourceLabel: '手动添加',
            temporaryPreview: false,
            shuffle: state.shuffleEnabled,
          ).copyWith(
            currentSong: first,
            duration: Duration(seconds: first.duration ?? 0),
            isPlaying: state.isPreviewSession,
          );
      if (!state.isPreviewSession) _restoredSourcePending = true;
      _updateEditedQueue(initial);
      if (!state.isPreviewSession) _updateMediaItem(first);
      return;
    }
    _updateEditedQueue(
      base.copyWith(
        queue: [...base.queue, ...songs],
        order: base.order.append(songs.length),
        albumQueue: base.shuffleEnabled ? false : null,
      ),
    );
  }

  Future<void> playNext(Song song) async {
    final base = _editableQueue;
    if (base.isPreviewSession) {
      addToQueue(song);
      return;
    }
    if (base.queue.isEmpty || base.currentSong == null) {
      await playQueue([song]);
      return;
    }
    final insertIndex = base.currentIndex + 1 + base.order.upNext;
    Logger.infoWithTag(_playerLogTag, 'queue play next index=$insertIndex');
    final queue = [...base.queue]..insert(insertIndex, song);
    if (identical(base, state)) {
      _remapQueueReferences((i) => i >= insertIndex ? i + 1 : i);
    }
    _updateEditedQueue(
      base.copyWith(
        queue: queue,
        order: base.order.insertNext(insertIndex),
        albumQueue: base.shuffleEnabled ? false : null,
      ),
    );
  }

  /// 清空后续，不中断本曲、不移除已播放的条目或取消睡眠定时。
  Future<void> clearQueue() async {
    final keep = state.currentSong == null ? 0 : state.currentIndex + 1;
    if (keep >= state.queue.length) return;
    Logger.infoWithTag(
      _playerLogTag,
      'queue clear upcoming count=${state.queue.length - keep}',
    );
    _remapQueueReferences((index) => index < keep ? index : null);
    state = state.copyWith(
      queue: state.queue.take(keep).toList(),
      order: state.order.truncate(keep),
      albumQueue: state.shuffleEnabled ? false : null,
    );
  }

  /// An undo belongs only to the specific edit, not to a later queue or
  /// another library. Never restart audio when undoing an unrelated row.
  void Function()? removeQueueItemWithUndo(int index) {
    if (index < 0 || index >= state.queue.length) return null;
    final before = state;
    removeFromQueue(index);
    final after = state;
    final library = _sessionLibraryId;
    return () {
      if (!mounted ||
          library != _sessionLibraryId ||
          state.currentIndex != after.currentIndex ||
          state.shuffleEnabled != after.shuffleEnabled ||
          !_isSameQueueBySongId(after.queue, state.queue)) {
        return;
      }
      if (index == before.currentIndex) {
        unawaited(
          playSong(
            before.currentSong!,
            editedQueue: before,
            startPosition: before.position,
            autoPlay: before.pauseControlVisible && _playRequested,
          ),
        );
      } else {
        _remapQueueReferences((i) => i >= index ? i + 1 : i);
        state = state.copyWith(
          queue: [...state.queue]..insert(index, before.queue[index]),
          currentIndex: before.currentIndex,
          albumQueue: before.albumQueue,
          order: before.order,
        );
      }
    };
  }

  /// 从队列移除
  void removeFromQueue(int index) {
    if (index < 0 || index >= state.queue.length) return;
    Logger.infoWithTag(_playerLogTag, 'queue remove index=$index');
    final resume =
        state.pauseControlVisible ||
        (_pendingQueueIndex != null && _playRequested);
    final newQueue = [...state.queue]..removeAt(index);
    final order = state.order.remove(index, state.currentIndex);
    if (newQueue.isEmpty) cancelSleepTimer();
    int? remap(int i) => i == index
        ? null
        : i > index
        ? i - 1
        : i;
    _remapQueueReferences(remap);
    if (state.currentSong == null || index != state.currentIndex) {
      state = state.copyWith(
        queue: newQueue,
        currentIndex: remap(state.currentIndex) ?? 0,
        order: order,
        albumQueue: state.shuffleEnabled ? false : null,
      );
      return;
    }

    final replacementIndex =
        _pendingQueueIndex ?? max(0, min(index, newQueue.length - 1));
    final replacement = newQueue.isEmpty ? null : newQueue[replacementIndex];
    _pendingQueueIndex = null;
    ++_playDebugSession;
    ++_transportRequestGeneration;
    _cancelFade();
    _replaceDownloadProgressSubscription(null);
    _clearPendingSeek();
    _clearStreamContext();
    _invalidateLoadedSource(reason: 'current_queue_item_removed');
    _invalidateSeekRequests();
    _clearCurrentPlaybackRetry(reason: 'current_queue_item_removed');
    _restoredSourcePending = true;
    final stop = _audioHandler?.stopSession() ?? _audioPlayer?.stop();
    if (stop != null) {
      _audioStopped = Future.wait([_audioStopped, stop]).then<void>(
        (_) {},
        onError: (Object error) {
          Logger.warnWithTag(
            _playerLogTag,
            'failed to stop removed song',
            error,
          );
        },
      );
    }
    state = PlayerState(
      queue: newQueue,
      albumQueue: state.albumQueueAfterEdit(newQueue),
      sleepTimer: state.sleepTimer,
      currentSong: replacement,
      currentIndex: replacementIndex,
      duration: Duration(seconds: replacement?.duration ?? 0),
      loopMode: state.loopMode,
      shuffleEnabled: state.shuffleEnabled,
      order: order,
      stopAfterQueue: state.stopAfterQueue,
      sourceLabel: state.sourceLabel,
      restoreLabel: state.restoreLabel,
      isPreviewSession: state.isPreviewSession,
    );
    if (replacement == null) {
      _audioHandler?.clearMediaItem();
    } else {
      _updateMediaItem(replacement);
      if (resume) unawaited(play());
    }
  }

  /// 歌曲播放完成
  Future<void> _onSongCompleted(String completedSongId) async {
    if (state.currentSong?.id != completedSongId) return;

    // 不阻塞切歌流程，避免完成态停留过久导致竞态。
    if (state.currentSong?.isPreview != true) {
      unawaited(_scrobble(completedSongId, submission: true));
    }
    if (state.sleepTimer.endOfTrack) {
      await _pauseForSleep(state.sleepTimer);
      return;
    }
    _checkSleepDeadline();
    if (!_playRequested) return;

    if (state.isPreviewSession) {
      if (_previousQueue != null) {
        await restorePreviousQueue();
      } else {
        await pause();
      }
      return;
    }
    if (state.stopAfterQueue &&
        state.currentIndex == state.queue.length - 1 &&
        state.order.forward.isEmpty) {
      await pause();
      return;
    }

    // Explicit insertions take precedence over repeat-one. Once the FIFO
    // is exhausted, the selected playback mode applies to the new song.
    if (state.shuffleEnabled || state.order.upNext > 0) {
      await next();
      return;
    }

    // 根据循环模式决定下一步
    if (state.loopMode == LoopMode.one) {
      // 单曲循环
      _seekDbg('completed -> repeat one song=$completedSongId');
      final session = _playDebugSession;
      await seek(Duration.zero);
      if (_isPlaybackContextCurrent(
        session: session,
        songId: completedSongId,
      )) {
        _startPlayback(fadeIn: false);
      }
    } else if (state.hasNext) {
      // 播放下一首
      _seekDbg('completed -> sequential next song=$completedSongId');
      await next();
    }
  }

  /// 上报播放记录（Scrobble）
  Future<void> _scrobble(String songId, {required bool submission}) =>
      _favoriteHandler.scrobble(songId, submission: submission);

  Future<void> _recordMobileCacheSavedBytesForHit({
    required String songId,
    required String cacheFilePath,
    required String libraryId,
  }) => _favoriteHandler.recordMobileCacheSavedBytesForHit(
    songId: songId,
    cacheFilePath: cacheFilePath,
    libraryId: libraryId,
  );

  /// 切换当前歌曲的收藏状态
  Future<void> toggleFavorite() async {
    final currentSong = state.currentSong;
    if (currentSong == null) return;
    await toggleSongFavorite(currentSong);
  }

  /// 切换指定歌曲的收藏状态
  Future<bool?> toggleSongFavorite(Song song) async {
    final libraryId = _sessionLibraryId;
    final newStarred = await _favoriteHandler.toggleSongFavorite(
      song: song,
      currentSong: state.currentSong,
      queue: state.queue,
    );
    if (!mounted || newStarred == null || _sessionLibraryId != libraryId) {
      return null;
    }

    final updatedQueue = _favoriteHandler.updateQueueStarred(
      state.queue,
      song.id,
      newStarred,
    );
    final currentSong = state.currentSong;
    final updatedCurrentSong = currentSong != null && currentSong.id == song.id
        ? currentSong.copyWith(starred: newStarred)
        : currentSong;

    state = state.copyWith(
      currentSong: updatedCurrentSong,
      queue: updatedQueue,
    );
    _favoriteHandler.invalidateFavoriteProviders(albumId: song.albumId);
    return newStarred;
  }

  Future<void> refreshSongMetadata(String songId) async {
    if (songId.trim().isEmpty) return;
    final libraryId = _sessionLibraryId;
    try {
      final fullSong = await _musicRepository.getSong(songId);
      if (!mounted || fullSong == null || _sessionLibraryId != libraryId) {
        return;
      }

      final currentSong = state.currentSong;
      final updatedQueue = List<Song>.from(state.queue);
      var queueChanged = false;
      for (var i = 0; i < updatedQueue.length; i++) {
        if (updatedQueue[i].id != songId) continue;
        updatedQueue[i] = fullSong;
        queueChanged = true;
      }

      if (currentSong != null && currentSong.id == songId) {
        state = state.copyWith(
          currentSong: fullSong,
          queue: queueChanged ? updatedQueue : state.queue,
        );
        _updateMediaItem(fullSong);
        return;
      }

      if (queueChanged) {
        state = state.copyWith(queue: updatedQueue);
      }
    } catch (e) {
      Logger.warnWithTag(_playerLogTag, 'failed to refresh song metadata', e);
    }
  }

  Duration _normalizeSeekPosition(Duration position) {
    if (position < Duration.zero) return Duration.zero;
    final duration = state.duration;
    if (duration > Duration.zero && position > duration) {
      return duration;
    }
    return position;
  }

  Future<void> _applyPendingSeekIfNeeded() async {
    if (_isApplyingPendingSeek) return;

    final player = _audioPlayer;
    final pending = _pendingSeekPosition;
    final pendingSongId = _pendingSeekSongId;
    final currentSongId = state.currentSong?.id;
    if (player == null ||
        pending == null ||
        pendingSongId == null ||
        currentSongId == null) {
      return;
    }
    if (pendingSongId != currentSongId) return;

    final canSeekNow = canSeekLoadedPlayerSource(
      processingState: player.processingState,
      loadedSourceSongId: _loadedSourceSongId,
      currentSongId: currentSongId,
    );
    if (!canSeekNow) return;

    _isApplyingPendingSeek = true;
    final seekGeneration = ++_seekRequestGeneration;
    final playbackSession = _playDebugSession;
    bool isCurrentSeek() => _isSeekRequestCurrent(
      seekGeneration: seekGeneration,
      playbackSession: playbackSession,
      songId: currentSongId,
    );
    bool ownsSource() => _isPlaybackContextCurrent(
      session: playbackSession,
      songId: currentSongId,
    );
    final target = _normalizeSeekPosition(pending);
    _activeSeekGeneration = seekGeneration;
    _activeSeekSongId = currentSongId;
    _seekDbg(
      'applyPendingSeek song=$currentSongId target=$target '
      'playerPos=${player.position} state=${player.processingState.name}',
    );
    _clearPendingSeek();
    try {
      await _seekWithFallback(
        target,
        songId: currentSongId,
        isCurrentSeek: isCurrentSeek,
        ownsSource: ownsSource,
      );
      if (isCurrentSeek() && mounted) {
        state = state.copyWith(position: target);
      }
    } finally {
      _releaseSeekAnchor(seekGeneration);
      _isApplyingPendingSeek = false;
      _schedulePendingSeekIfReady();
    }
  }

  Future<void> _seekWithFallback(
    Duration target, {
    required String songId,
    required bool Function() isCurrentSeek,
    required bool Function() ownsSource,
  }) async {
    final player = _audioPlayer;
    if (player == null || !isCurrentSeek()) return;

    if (_seekByReloadStream &&
        _currentStreamSongId == songId &&
        _currentStreamUrl != null) {
      final shouldResume = player.playing;
      final seekTarget = TranscodedStreamSeekTarget.fromLogical(target);
      final streamFormat = _currentStreamFormat;
      final streamMaxBitRate = _currentStreamMaxBitRate;
      final wasUsingLockCachingSource = _usingLockCachingSource;
      _seekDbg(
        'seek reload-stream song=$songId '
        'target=$target serverOffset=${seekTarget.serverOffset} '
        'sourcePosition=${seekTarget.sourcePosition} format=$streamFormat '
        'maxBitRate=$streamMaxBitRate wasPlaying=$shouldResume '
        'lockCache=$wasUsingLockCachingSource',
      );
      try {
        final route = await _ensureActiveAddressForPlayback(
          session: _playDebugSession,
          reason: 'seek_reload',
        );
        if (!isCurrentSeek()) return;
        if (route == null) throw const PlaybackRouteUnavailable();
        final reloadUrl = _apiClient.getStreamUrl(
          songId,
          baseUrl: route.url,
          maxBitRate: streamMaxBitRate,
          format: streamFormat,
          timeOffset: seekTarget.serverOffset.inSeconds,
        );
        var reloadedWithLockCaching = false;
        final sourceReady = await _replaceLoadedSource(
          songId: songId,
          label: 'seek_reload_stream',
          ownsSource: ownsSource,
          setSource: (sourcePlayer) async {
            if (wasUsingLockCachingSource && _isAppleHttpUrl(reloadUrl)) {
              // Apple HTTP streams may require just_audio's local proxy. Do
              // not reuse the full-song cache file: this URL contains only a
              // timeOffset tail segment.
              // ignore: experimental_member_use
              final audioSource = LockCachingAudioSource(Uri.parse(reloadUrl));
              await sourcePlayer.setAudioSource(
                audioSource,
                initialPosition: seekTarget.sourcePosition,
              );
              reloadedWithLockCaching = true;
              return;
            }
            await sourcePlayer.setUrl(
              reloadUrl,
              initialPosition: seekTarget.sourcePosition,
            );
          },
        );
        if (!sourceReady) return;
        if (reloadedWithLockCaching) {
          // A tail segment must not be registered as a complete song cache.
          _replaceDownloadProgressSubscription(null);
        }
        _usingLockCachingSource = reloadedWithLockCaching;
        _currentStreamUrl = reloadUrl;
        _setStreamContext(
          songId: songId,
          format: streamFormat,
          maxBitRate: streamMaxBitRate,
          seekByReloadStream: true,
          sourcePositionOffset: seekTarget.serverOffset,
        );
        if (!isCurrentSeek()) {
          _schedulePendingSeekIfReady();
          return;
        }
        if (mounted) {
          state = state.copyWith(position: target, bufferedPosition: target);
        }
        if (shouldResume) {
          _startPlayback(fadeIn: false);
        }
        await Future<void>.delayed(const Duration(milliseconds: 220));
        if (!isCurrentSeek()) return;
        final actualReload = _logicalPlayerPosition(player.position);
        final reloadDrift = (actualReload - target).inMilliseconds.abs();
        _seekDbg(
          'seek reload-stream verify target=$target '
          'sourceActual=${player.position} actual=$actualReload '
          'sourceOffset=$_sourcePositionOffset driftMs=$reloadDrift',
        );
        if (reloadDrift <= 2000) return;
        Logger.warn(
          'Reload-stream seek drift still high '
          '(target=$target, actual=$actualReload), retrying plain seek',
        );
        if (!isCurrentSeek()) return;
        await player.seek(seekTarget.sourcePosition);
        return;
      } catch (e) {
        if (!isCurrentSeek()) return;
        Logger.warn('Reload-stream seek failed, fallback to plain seek', e);
        await player.seek(_sourceSeekPosition(target));
        return;
      }
    }

    final sourceTarget = _sourceSeekPosition(target);
    _seekDbg(
      'seek execute target=$target sourceTarget=$sourceTarget '
      'sourceFrom=${player.position} '
      'from=${_logicalPlayerPosition(player.position)} '
      'sourceOffset=$_sourcePositionOffset '
      'state=${player.processingState.name} lockCache=$_usingLockCachingSource',
    );
    await player.seek(sourceTarget);
    if (!isCurrentSeek()) return;

    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!isCurrentSeek()) return;
    final actual = _logicalPlayerPosition(player.position);
    final drift = (actual - target).inMilliseconds.abs();
    _seekDbg(
      'seek verify target=$target sourceActual=${player.position} '
      'actual=$actual driftMs=$drift',
    );
    if (drift <= 2000) return;

    // LockCachingAudioSource 在刚开始下载时，远跳转可能出现“位置变化但音频仍从头播放”。
    // 检测到明显偏差时切换到直连流并携带 initialPosition，保证实际音频位置正确。
    if (_usingLockCachingSource && _currentStreamUrl != null) {
      final shouldResume = player.playing;
      final isAppleHttpStream = _isAppleHttpUrl(_currentStreamUrl);
      if (isAppleHttpStream) {
        Logger.warn(
          'Lock cache seek drift detected on Apple HTTP '
          '(target=$target, actual=$actual), trying lock-cache reload',
        );
        try {
          final reloaded = await _trySeekByReloadingLockCache(
            player: player,
            target: target,
            shouldResume: shouldResume,
            songId: songId,
            isCurrentSeek: isCurrentSeek,
            ownsSource: ownsSource,
          );
          if (!isCurrentSeek()) return;
          if (reloaded) return;
        } catch (e) {
          if (!isCurrentSeek()) return;
          Logger.warn('Lock-cache reload seek failed on Apple HTTP', e);
        }
        _seekDbg(
          'seek fallback lock-cache reload unavailable, '
          'keep synthetic position target=$target',
        );
        _syntheticPositionFallbackActive = true;
        if (isCurrentSeek() && mounted) {
          state = state.copyWith(position: target);
        }
        return;
      }

      Logger.warn(
        'Lock cache seek drift detected (target=$target, actual=$actual), '
        'switching to direct stream source',
      );
      _seekDbg(
        'seek fallback -> direct stream initialPosition=$target '
        'wasPlaying=$shouldResume',
      );
      try {
        final streamUrl = _currentStreamUrl!;
        final streamFormat = _currentStreamFormat;
        final streamMaxBitRate = _currentStreamMaxBitRate;
        final reloadStreamSeek = _seekByReloadStream;
        final sourceReady = await _replaceLoadedSource(
          songId: songId,
          label: 'seek_direct_stream_fallback',
          ownsSource: ownsSource,
          setSource: (sourcePlayer) async {
            await sourcePlayer.setUrl(streamUrl, initialPosition: target);
          },
        );
        if (!sourceReady) return;
        _replaceDownloadProgressSubscription(null);
        _usingLockCachingSource = false;
        _currentStreamUrl = streamUrl;
        _setStreamContext(
          songId: songId,
          format: streamFormat,
          maxBitRate: streamMaxBitRate,
          seekByReloadStream: reloadStreamSeek,
        );
        if (!isCurrentSeek()) {
          _schedulePendingSeekIfReady();
          return;
        }
        if (shouldResume) {
          _startPlayback(fadeIn: false);
        }
        _seekDbg('seek fallback completed now=${player.position}');
        return;
      } catch (e) {
        if (!isCurrentSeek()) return;
        Logger.warn('Seek fallback direct stream failed, keep lock cache', e);
        _seekDbg(
          'seek fallback direct stream failed, '
          'keep synthetic position target=$target',
        );
        _syntheticPositionFallbackActive = true;
        if (isCurrentSeek() && mounted) {
          state = state.copyWith(position: target);
        }
        return;
      }
    }

    // 直连流/本地文件也做一次强制重试，规避解码器刚起播时的 seek 抖动。
    final shouldResume = player.playing;
    Logger.warn(
      'Seek drift detected on non-lock source (target=$target, actual=$actual), '
      'retrying seek',
    );
    if (shouldResume) {
      await player.pause();
      if (!isCurrentSeek()) return;
    }
    await player.seek(sourceTarget);
    if (!isCurrentSeek()) return;
    if (shouldResume) {
      _startPlayback(fadeIn: false);
    }
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!isCurrentSeek()) return;
    _seekDbg('seek retry completed now=${player.position}');
  }

  Future<bool> _trySeekByReloadingLockCache({
    required AudioPlayer player,
    required Duration target,
    required bool shouldResume,
    required String songId,
    required bool Function() isCurrentSeek,
    required bool Function() ownsSource,
  }) async {
    if (!isCurrentSeek()) return false;

    final currentStreamUrl = _currentStreamUrl;
    if (currentStreamUrl == null) return false;
    final reloadUrl = _withoutTimeOffset(currentStreamUrl);
    final streamFormat = _currentStreamFormat;
    final streamMaxBitRate = _currentStreamMaxBitRate;
    final reloadStreamSeek = _seekByReloadStream;

    _seekDbg(
      'seek fallback -> lock-cache reload target=$target '
      'format=$streamFormat maxBitRate=$streamMaxBitRate cache=temporary',
    );
    _playDbg(
      'seek_lock_cache_reload '
      'url=${_summarizeStreamUrl(reloadUrl)} cache=temporary',
    );

    // ignore: experimental_member_use
    final audioSource = LockCachingAudioSource(Uri.parse(reloadUrl));
    final sourceReady = await _replaceLoadedSource(
      songId: songId,
      label: 'seek_lock_cache_reload',
      ownsSource: ownsSource,
      setSource: (sourcePlayer) async {
        await sourcePlayer.setAudioSource(audioSource, initialPosition: target);
      },
    );
    if (!sourceReady) return false;
    // This is a temporary retry source. Do not let it replace or register the
    // normal full-song cache entry; bufferedPositionStream is sufficient.
    _replaceDownloadProgressSubscription(null);
    _usingLockCachingSource = true;
    _currentStreamUrl = reloadUrl;
    _setStreamContext(
      songId: songId,
      format: streamFormat,
      maxBitRate: streamMaxBitRate,
      seekByReloadStream: reloadStreamSeek,
    );
    if (!isCurrentSeek()) {
      _schedulePendingSeekIfReady();
      return true;
    }
    if (shouldResume) {
      _startPlayback();
    }

    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!isCurrentSeek()) return true;
    final actual = _logicalPlayerPosition(player.position);
    final drift = (actual - target).inMilliseconds.abs();
    _seekDbg(
      'seek fallback lock-cache reload verify target=$target '
      'sourceActual=${player.position} actual=$actual driftMs=$drift',
    );

    if (actual <= const Duration(milliseconds: 50)) {
      // 底层 position 仍可能卡 0，保持 UI 在用户拖动位置，后续由合成进度推进。
      _syntheticPositionFallbackActive = true;
      if (isCurrentSeek() && mounted) {
        state = state.copyWith(position: target);
      }
      _seekDbg(
        'seek fallback lock-cache reload position still zero, '
        'keep synthetic position target=$target',
      );
    }
    return true;
  }

  bool _isAppleHttpUrl(String? url) {
    if (url == null || url.isEmpty || kIsWeb) return false;
    return _isApplePlatform && url.startsWith('http://');
  }

  void _clearPendingSeek() {
    if (_pendingSeekPosition != null || _pendingSeekSongId != null) {
      _seekDbg(
        'clearPendingSeek pending=$_pendingSeekPosition pendingSong=$_pendingSeekSongId',
      );
    }
    _pendingSeekPosition = null;
    _pendingSeekSongId = null;
  }

  void _setStreamContext({
    required String songId,
    required String? format,
    required int? maxBitRate,
    required bool seekByReloadStream,
    Duration sourcePositionOffset = Duration.zero,
  }) {
    _currentStreamSongId = songId;
    _currentStreamFormat = format;
    _currentStreamMaxBitRate = maxBitRate;
    _seekByReloadStream = seekByReloadStream;
    _setSourcePositionOffset(sourcePositionOffset);
  }

  void _clearStreamContext() {
    _currentStreamSongId = null;
    _currentStreamFormat = null;
    _currentStreamMaxBitRate = null;
    _seekByReloadStream = false;
    _setSourcePositionOffset(Duration.zero);
  }

  void _setSourcePositionOffset(Duration offset) {
    final normalized = offset < Duration.zero ? Duration.zero : offset;
    if (_sourcePositionOffset == normalized) return;
    _sourcePositionOffset = normalized;
    _audioHandler?.setPositionOffset(normalized);
    _seekDbg('source timeline offset updated: $normalized');
  }

  Duration _logicalPlayerPosition(Duration sourcePosition) {
    return addPlaybackPositionOffset(
      sourcePosition,
      _sourcePositionOffset,
      maximum: state.duration > Duration.zero ? state.duration : null,
    );
  }

  Duration _sourceSeekPosition(Duration logicalPosition) {
    final sourcePosition = logicalPosition - _sourcePositionOffset;
    return sourcePosition < Duration.zero ? Duration.zero : sourcePosition;
  }

  String _withoutTimeOffset(String url) {
    final uri = Uri.parse(url);
    final query = Map<String, String>.from(uri.queryParameters)
      ..remove('timeOffset');
    return uri.replace(queryParameters: query).toString();
  }

  bool _isPlaybackContextCurrent({
    required int session,
    required String songId,
  }) {
    return mounted &&
        _playDebugSession == session &&
        state.currentSong?.id == songId;
  }

  void _invalidateLoadedSource({required String reason}) {
    _listeningTime.setPlayingLibrary(null);
    _sourceGeneration += 1;
    _loadedSourceSongId = null;
    _playDbg('source invalidated generation=$_sourceGeneration reason=$reason');
  }

  Future<bool> _replaceLoadedSource({
    required String songId,
    required String label,
    required bool Function() ownsSource,
    required Future<void> Function(AudioPlayer player) setSource,
  }) async {
    final player = _audioPlayer;
    if (player == null || !ownsSource()) {
      _playDbg('source=$label setup abandoned before load song=$songId');
      return false;
    }

    final generation = ++_sourceGeneration;
    _loadedSourceSongId = null;
    _listeningTime.setPlayingLibrary(null);
    _playDbg('source=$label load begin song=$songId generation=$generation');

    try {
      // just_audio may keep playing across a source replacement. Set the
      // incoming level before loading, including local/offline sources.
      _updateTargetVolume(_ref.read(replayGainSettingsProvider), smooth: false);
      await (_audioHandler?.loadSource(setSource) ?? setSource(player));
    } catch (_) {
      if (_sourceGeneration == generation) {
        _loadedSourceSongId = null;
      }
      rethrow;
    }

    if (_sourceGeneration != generation ||
        !ownsSource() ||
        player.audioSource == null) {
      _playDbg(
        'source=$label load abandoned song=$songId generation=$generation '
        'currentGeneration=$_sourceGeneration',
      );
      return false;
    }

    _loadedSourceSongId = songId;
    _loadedPlaybackSession = _playDebugSession;
    _updateSourceDuration(player.duration);
    // Metadata or settings may have changed while the decoder was loading.
    _updateTargetVolume(
      _ref.read(replayGainSettingsProvider),
      smooth: player.playing,
    );
    _recordHistoryIfPlaying();
    _playDbg('source=$label load ready song=$songId generation=$generation');
    return true;
  }

  void _recordHistoryIfPlaying() {
    final libraryId = _sessionLibraryId;
    final song = state.currentSong;
    final player = _audioPlayer;
    if (libraryId == null ||
        song == null ||
        song.isPreview ||
        _loadedPlaybackSession != _playDebugSession ||
        _loadedSourceSongId != song.id ||
        player == null ||
        !player.playing ||
        player.processingState != ProcessingState.ready) {
      _listeningTime.setPlayingLibrary(null);
      return;
    }
    _listeningTime.setPlayingLibrary(libraryId);
    if (_lastRecordedSession == _playDebugSession) return;
    _lastRecordedSession = _playDebugSession;
    unawaited(_ref.read(songHistoryProvider(libraryId).notifier).record(song));
  }

  void _replaceDownloadProgressSubscription(StreamSubscription? next) {
    final previous = _downloadProgressSubscription;
    _downloadProgressSubscription = next;
    if (previous != null && !identical(previous, next)) {
      unawaited(previous.cancel());
    }
  }

  void _invalidateSeekRequests() {
    _seekRequestGeneration += 1;
    _activeSeekGeneration = null;
    _activeSeekSongId = null;
  }

  bool _isSeekRequestCurrent({
    required int seekGeneration,
    required int playbackSession,
    required String songId,
  }) {
    return _seekRequestGeneration == seekGeneration &&
        _isPlaybackContextCurrent(session: playbackSession, songId: songId);
  }

  void _releaseSeekAnchor(int seekGeneration) {
    if (_activeSeekGeneration != seekGeneration) return;
    _activeSeekGeneration = null;
    _activeSeekSongId = null;
  }

  void _schedulePendingSeekIfReady() {
    if (!mounted || _isApplyingPendingSeek) return;
    final player = _audioPlayer;
    final currentSongId = state.currentSong?.id;
    if (player == null || currentSongId == null) return;
    if (!shouldPreservePendingSeekPosition(
      pendingPosition: _pendingSeekPosition,
      pendingSongId: _pendingSeekSongId,
      currentSongId: currentSongId,
    )) {
      return;
    }
    if (!canSeekLoadedPlayerSource(
      processingState: player.processingState,
      loadedSourceSongId: _loadedSourceSongId,
      currentSongId: currentSongId,
    )) {
      return;
    }
    unawaited(_applyPendingSeekIfNeeded());
  }

  bool _shouldPreserveSeekPosition() {
    final currentSongId = state.currentSong?.id;
    return shouldPreservePendingSeekPosition(
          pendingPosition: _pendingSeekPosition,
          pendingSongId: _pendingSeekSongId,
          currentSongId: currentSongId,
        ) ||
        (_activeSeekGeneration == _seekRequestGeneration &&
            _activeSeekSongId != null &&
            _activeSeekSongId == currentSongId);
  }

  void _startPositionPolling(AudioPlayer player) {
    const interval = Duration(milliseconds: 500);
    const stallTimeout = Duration(seconds: 15);
    Record? lastBufferingSample;
    var lastBufferProgressTick = 0;
    _positionPollTimer?.cancel();
    _positionPollTimer = Timer.periodic(interval, (timer) {
      if (!mounted) return;
      if (!_hasCurrentLoadedSource || _shouldPreserveSeekPosition()) {
        lastBufferingSample = null;
        return;
      }

      final sourcePlayerPos = player.position;
      final playerPos = _logicalPlayerPosition(sourcePlayerPos);
      final processing = player.processingState;
      final isReadyPlaying =
          player.playing && processing == ProcessingState.ready;

      // A network stream can exhaust its buffer without reporting an error.
      // Allow slow downloads to continue as long as either buffer advances.
      if (processing == ProcessingState.buffering &&
          player.playing &&
          _playRequested &&
          _loadedPlaybackSession == _playDebugSession &&
          _currentStreamUrl != null &&
          state.currentSong?.isPreview == false) {
        final sample = (
          source: _sourceGeneration,
          transport: _transportRequestGeneration,
          seek: _seekRequestGeneration,
          position: sourcePlayerPos,
          decoderBuffer: player.bufferedPosition,
          downloadBuffer: state.bufferedPosition,
        );
        if (sample != lastBufferingSample) {
          lastBufferingSample = sample;
          lastBufferProgressTick = timer.tick;
        } else if (interval * (timer.tick - lastBufferProgressTick) >=
            stallTimeout) {
          _playDbg(
            'stream buffer stalled at $playerPos song=${state.currentSong?.id}',
          );
          _handleStreamInterruption(stalledBuffer: true);
          return;
        }
      } else {
        lastBufferingSample = null;
      }

      final deltaFromLast = (sourcePlayerPos - _lastPolledPlayerPosition)
          .inMilliseconds
          .abs();
      if (deltaFromLast <= 150) {
        _stagnantPositionTicks += 1;
      } else {
        _stagnantPositionTicks = 0;
      }
      _lastPolledPlayerPosition = sourcePlayerPos;

      // 正常情况下用底层播放器位置对齐 UI 进度。
      final drift = (playerPos - state.position).inMilliseconds.abs();
      final keepSyntheticProgress =
          _syntheticPositionFallbackActive &&
          _usingLockCachingSource &&
          isReadyPlaying &&
          sourcePlayerPos <= const Duration(milliseconds: 50);
      final preserveSyntheticPosition =
          _syntheticPositionFallbackActive &&
          _usingLockCachingSource &&
          state.position > const Duration(milliseconds: 250) &&
          (!isReadyPlaying ||
              playerPos + const Duration(seconds: 5) < state.position);

      if (drift >= 250 &&
          !keepSyntheticProgress &&
          !preserveSyntheticPosition) {
        final canDeactivateSynthetic =
            _syntheticPositionFallbackActive &&
            isReadyPlaying &&
            sourcePlayerPos > Duration.zero &&
            drift <= 3000;
        if (canDeactivateSynthetic) {
          _syntheticPositionFallbackActive = false;
          _seekDbg('position fallback deactivated, player position recovered');
        }
        state = state.copyWith(position: playerPos);
        return;
      }
      if (drift >= 250 &&
          preserveSyntheticPosition &&
          _stagnantPositionTicks != _lastStagnantLogTick &&
          _stagnantPositionTicks % 6 == 0) {
        _playDbg(
          'position sync skipped to preserve synthetic '
          'sourcePlayerPos=$sourcePlayerPos playerPos=$playerPos '
          'statePos=${state.position} '
          'driftMs=$drift playing=${player.playing} '
          'processing=${processing.name} song=${state.currentSong?.id}',
        );
      }
      if (drift >= 250 &&
          keepSyntheticProgress &&
          _stagnantPositionTicks != _lastStagnantLogTick &&
          _stagnantPositionTicks % 6 == 0) {
        _playDbg(
          'position drift sync skipped while synthetic active '
          'sourcePlayerPos=$sourcePlayerPos playerPos=$playerPos '
          'statePos=${state.position} '
          'driftMs=$drift song=${state.currentSong?.id}',
        );
      }

      // iOS + LockCachingAudioSource 某些流上 position 可能卡在 0。
      // 当确认持续卡住时，按时间片推进 UI 进度，避免进度条一直 0:00。
      final shouldUseSyntheticPosition =
          _usingLockCachingSource &&
          isReadyPlaying &&
          sourcePlayerPos <= const Duration(milliseconds: 50) &&
          state.duration > Duration.zero &&
          _stagnantPositionTicks >= 6;
      if (shouldUseSyntheticPosition &&
          _stagnantPositionTicks != _lastStagnantLogTick &&
          _stagnantPositionTicks % 6 == 0) {
        _lastStagnantLogTick = _stagnantPositionTicks;
        _playDbg(
          'position_stagnant ticks=$_stagnantPositionTicks '
          'sourcePlayerPos=$sourcePlayerPos playerPos=$playerPos '
          'statePos=${state.position} '
          'buffered=${player.bufferedPosition} duration=${state.duration} '
          'processing=${processing.name} playing=${player.playing} '
          'song=${state.currentSong?.id} '
          'format=$_currentStreamFormat maxBitRate=$_currentStreamMaxBitRate '
          'stream=${_summarizeStreamUrl(_currentStreamUrl)}',
        );
      }
      if (!shouldUseSyntheticPosition) return;

      final next = _normalizeSeekPosition(
        state.position + const Duration(milliseconds: 500),
      );
      if (next <= state.position) return;

      if (!_syntheticPositionFallbackActive) {
        _syntheticPositionFallbackActive = true;
        _seekDbg(
          'position fallback activated for lock_cache source '
          'song=${state.currentSong?.id}',
        );
      }
      state = state.copyWith(position: next);
    });
  }

  void _seekDbg(String message) {
    Logger.info('[SEEKDBG] $message');
  }

  void _playDbg(String message) {
    Logger.infoWithTag(_playDbgTag, message);
  }

  String _summarizeStreamUrl(String? url) {
    if (url == null || url.isEmpty) return 'none';
    try {
      final uri = Uri.parse(url);
      final host = uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
      final q = uri.queryParameters;
      final id = q['id'] ?? '-';
      final format = q['format'] ?? '-';
      final maxBitRate = q['maxBitRate'] ?? '-';
      final timeOffset = q['timeOffset'] ?? '-';
      return '${uri.scheme}://$host${uri.path} '
          'id=$id format=$format maxBitRate=$maxBitRate timeOffset=$timeOffset';
    } catch (_) {
      return 'invalid_url';
    }
  }

  /// 从缓存文件注册缓存元数据（downloadProgressStream 到 1.0 时调用）
  Future<void> _registerCacheFromFile(
    String cacheFilePath,
    String songId,
    String libraryId,
    AudioQualityLevel quality,
  ) => _cacheHandler.registerCacheFromFile(
    cacheFilePath,
    songId,
    libraryId,
    quality,
  );

  /// 预缓存队列中下一首歌
  void _preCacheNextSong() => _cacheHandler.preCacheNextSong(
    state: state,
    needsTranscoding: _needsTranscoding,
    seekDbg: _seekDbg,
  );

  @override
  void dispose() {
    _listeningTime.setPlayingLibrary(null);
    ++_playDebugSession;
    _playbackSessionPersistTimer?.cancel();
    _persistPlaybackSession();
    _positionPollTimer?.cancel();
    _sleepWakeup?.cancel();
    _playbackRetryTimer?.cancel();
    _volume.dispose();
    _downloadProgressSubscription?.cancel();
    _networkTypeSubscription?.cancel();
    // Check if initialized/assigned before disposing
    // Since it was 'late', we can't check.
    // Converting to nullable field:
    _audioPlayer?.dispose();
    _audioHandler?.stopSession();
    super.dispose();
  }
}
