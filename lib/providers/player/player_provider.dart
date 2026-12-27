import 'dart:async';

import '../../data/services/android_documents.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/anime.dart';
import '../../data/repositories/anime_repository.dart';
import '../../data/services/aniskip_service.dart';
import '../../data/services/anime_filename_parser.dart';
import '../../data/services/playback_progress_service.dart';
import '../../data/services/preferences_store.dart';
import '../../providers/repositories_provider.dart';
import 'desktop_window_controller.dart';
import 'playback_backend.dart';
import 'playback_engine.dart';
import 'playback_types.dart';
import 'playback_video.dart';
import 'external_media_discovery.dart';
import 'playback_progress_tracker.dart';
import 'player_lifecycle.dart';
import 'player_overlay_controller.dart';
import 'player_state.dart';
import 'anime_track_preferences.dart';
import '../../core/logger.dart';
import '../../core/operation.dart';
import '../library_provider.dart';
import '../settings_provider.dart';
import '../standalone_notifier.dart';
import '../../data/services/discord_service.dart';

final playbackBackendFactoryProvider = Provider<PlaybackBackend Function()>(
  (ref) =>
      () => PlaybackEngine(),
);

final desktopWindowControllerProvider = Provider<DesktopWindowController>(
  (ref) => WindowManagerDesktopWindowController(),
);

final aniSkipServiceProvider = Provider<AniSkipService>(
  (ref) => AniSkipService(),
);

final discordServiceProvider = Provider<DiscordService>(
  (ref) => DiscordService(),
);

final externalMediaDiscoveryProvider = Provider<ExternalMediaDiscovery>(
  (ref) => ExternalMediaDiscovery(),
);

final playerProvider =
    NotifierProvider.autoDispose<PlayerNotifier, AppPlayerState>(
      PlayerNotifier.fromProvider,
    );

/// Owns one playback session: load cancellation and ordering, episode
/// identity, track selection, progress writes ([PlaybackProgressTracker]) and
/// engine lifecycle.
///
/// Responsibilities delegated to focused collaborators:
/// - [PlayerOverlayController]: visibility, auto-hide timer, interaction lock,
///   sidebar and scrub state (disposed with the session).
/// - [DesktopWindowController]: desktop fullscreen/PiP window calls.
/// - [PlayerLifecycle]: backend stream subscriptions and next-episode timer
///   (disposed with the session).
class PlayerNotifier extends StandaloneNotifier<AppPlayerState> {
  /// Serializes dispose/finalize work across notifier instances that share a
  /// repository (for example rapid close and reopen of the player screen).
  static final Map<AnimeRepository, Future<void>> _pendingCleanups = {};

  late SharedPreferences _prefs;
  late PreferencesStore _store;
  late AppSettings _settings;
  late AnimeRepository _repository;
  late PlaybackProgressTracker _progress;
  late PlaybackBackend _engine;
  late PlayerLifecycle _lifecycle;
  late PlayerOverlayController _overlay;
  late DesktopWindowController _desktopWindow;
  late DiscordService _discordService;
  late AniSkipService _aniSkipService;
  late ExternalMediaDiscovery _externalMedia;
  late bool _rpcEnabled;
  bool _initialized = false;
  bool _disposed = false;
  final bool _providerCreated;
  int _loadGeneration = 0;
  Future<void> _loadQueue = Future.value();
  Completer<void>? _durationWaitCancelled;
  Completer<void>? _documentProbeCancelled;
  OperationAttempt? _probeRetryOf;
  Timer? _volumeSaveTimer;
  double? _pendingVolume;
  bool _audioRestored = false;
  bool _subtitleRestored = false;
  bool _acceptTrackEvents = false;
  bool _mediaOpened = false;

  /// False while a newly opened file is waiting for the engine to confirm
  /// playback. Events queued by the previous episode are dropped until the
  /// new session emits [playingStream] true.
  bool _sessionConfirmed = true;
  bool _current(int generation) => mounted && generation == _loadGeneration;

  int _lastStateSeconds = -1; // Throttle UI updates to one per second.
  bool _isAutoSkipping = false;
  double _lastVolume = 100.0;

  Stream<Duration> get positionStream => _engine.positionStream;
  Stream<List<String>> get subtitleStream => _engine.subtitleStream;
  List<String> get currentSubtitleLines => _engine.currentSubtitleLines;

  PlaybackVideoOutput createVideoOutput(PlaybackVideoConfig config) {
    try {
      return _engine.createVideoOutput(config);
    } on PlaybackException catch (error, stack) {
      if (error.failure != PlaybackFailure.unsupported) {
        AppLog.error(
          'Failed to create video output.',
          event: 'player.video.output.create.failed',
          source: 'player_provider',
          data: {'failure': error.failure.name},
          error: error,
          stackTrace: stack,
        );
        rethrow;
      }
      AppLog.warning(
        'Video output is unsupported by the playback backend.',
        event: 'player.video.output.unsupported',
        source: 'player_provider',
        data: {'failure': error.failure.name},
        error: error,
        stackTrace: stack,
      );
      return const UnsupportedPlaybackVideoOutput();
    }
  }

  void _runOptionalEngineOperation(String name, void Function() operation) {
    try {
      operation();
    } on PlaybackException catch (error, stack) {
      if (error.failure == PlaybackFailure.unsupported) {
        AppLog.warning(
          'Playback operation is unsupported by the playback backend.',
          event: 'player.operation.unsupported',
          source: 'player_provider',
          data: {
            ...OperationAttempt(name).fields,
            'reason': error.failure.name,
          },
          error: error,
          stackTrace: stack,
        );
        return;
      }
      AppLog.error(
        'Playback operation failed.',
        event: 'player.operation.failed',
        source: 'player_provider',
        data: {...OperationAttempt(name).fields, 'reason': error.failure.name},
        error: error,
        stackTrace: stack,
      );
      Error.throwWithStackTrace(error, stack);
    }
  }

  @override
  bool get mounted => !_disposed && super.mounted;

  PlayerNotifier(
    AnimeRepository repository,
    SharedPreferences prefs, {
    PlaybackProgressTracker? progress,
    PlaybackBackend? engine,
    DiscordService? discordService,
    ExternalMediaDiscovery? externalMedia,
    DesktopWindowController? desktopWindow,
    AniSkipService? aniSkipService,
    AppSettings? settings,
  }) : _providerCreated = false {
    _configure(
      repository,
      prefs,
      progress: progress,
      engine: engine,
      discordService: discordService,
      externalMedia: externalMedia,
      desktopWindow: desktopWindow,
      aniSkipService: aniSkipService,
      settings: settings,
    );
    initDetached(_initialState());
    _startPlayer();
    _initialized = true;
  }

  PlayerNotifier.fromProvider() : _providerCreated = true;

  AppPlayerState _initialState() =>
      AppPlayerState(tracks: PlayerTracksState(volume: _settings.playerVolume));

  void _configure(
    AnimeRepository repository,
    SharedPreferences prefs, {
    PlaybackProgressTracker? progress,
    PlaybackBackend? engine,
    DiscordService? discordService,
    ExternalMediaDiscovery? externalMedia,
    DesktopWindowController? desktopWindow,
    AniSkipService? aniSkipService,
    AppSettings? settings,
  }) {
    _repository = repository;
    _prefs = prefs;
    _store = PreferencesStore(prefs);
    _settings = settings ?? AppSettings.fromPreferences(_store);
    _progress =
        progress ??
        PlaybackProgressTracker(PlaybackProgressService(repository));
    _engine = engine ?? PlaybackEngine();
    _discordService = discordService ?? DiscordService();
    _externalMedia = externalMedia ?? ExternalMediaDiscovery();
    _desktopWindow = desktopWindow ?? WindowManagerDesktopWindowController();
    _aniSkipService = aniSkipService ?? AniSkipService();
    _overlay = PlayerOverlayController(
      readState: () => state.ui,
      writeState: (ui) {
        if (!mounted) return;
        state = state.copyWith(ui: ui);
      },
      isPlaying: () => state.isPlaying,
    );
  }

  void _startPlayer() {
    _lifecycle = PlayerLifecycle(
      positionStream: _engine.positionStream,
      durationStream: _engine.durationStream,
      playingStream: _engine.playingStream,
      volumeStream: _engine.volumeStream,
      tracksStream: _engine.tracksStream,
      trackStream: _engine.trackStream,
      completedStream: _engine.completedStream,
      logStream: _engine.logStream,
      handlers: PlayerLifecycleHandlers(
        onPosition: _handlePosition,
        onDuration: _handleDuration,
        onPlaying: _handlePlaying,
        onVolume: _handleVolume,
        onTracks: _handleTracks,
        onTrack: _handleTrack,
        onCompleted: _handleCompleted,
        onLog: _handleLog,
      ),
    );
    _initPlayer();
  }

  @override
  AppPlayerState build() {
    if (_providerCreated) {
      final repository = ref.watch(animeRepoProvider);
      final prefs = ref.watch(sharedPrefsProvider);
      if (!_initialized || _disposed) {
        if (_initialized) _resetForRebuild();
        _disposed = false;
        _configure(
          repository,
          prefs,
          engine: ref.read(playbackBackendFactoryProvider)(),
          desktopWindow: ref.read(desktopWindowControllerProvider),
          aniSkipService: ref.read(aniSkipServiceProvider),
          discordService: ref.read(discordServiceProvider),
          externalMedia: ref.read(externalMediaDiscoveryProvider),
          settings: ref.read(settingsProvider),
        );
        initDetached(_initialState());
        _startPlayer();
        _initialized = true;
      }
      ref.listen(
        settingsProvider.select(
          (s) => (
            s.audioLanguage,
            s.subLanguage,
            s.discordRpcEnabled,
            s.autoSkipEnabled,
          ),
        ),
        (_, next) {
          applyPreferences(
            audioLanguage: next.$1,
            subtitleLanguage: next.$2,
            discordEnabled: next.$3,
            autoSkipEnabled: next.$4,
          );
        },
      );
    }
    ref.onDispose(_disposeFromProvider);
    return attach(latestState);
  }

  void _resetForRebuild() {
    _lifecycle.dispose();
    _overlay.dispose();
    _loadGeneration++;
    _loadQueue = Future.value();
    _durationWaitCancelled = null;
    _documentProbeCancelled = null;
    _probeRetryOf = null;
    _volumeSaveTimer?.cancel();
    _volumeSaveTimer = null;
    _pendingVolume = null;
    _audioRestored = false;
    _subtitleRestored = false;
    _acceptTrackEvents = false;
    _mediaOpened = false;
    _sessionConfirmed = true;
    _lastStateSeconds = -1;
    _isAutoSkipping = false;
    _lastVolume = 100.0;
  }

  void _initPlayer() {
    _rpcEnabled = _settings.discordRpcEnabled;
    _engine.initialize(
      volume: _settings.playerVolume,
      audioLanguages: _settings.audioLanguage,
      subtitleLanguages: _settings.subLanguage,
    );
    _lifecycle.start();
  }

  void _handlePosition(Duration pos) {
    if (!_sessionConfirmed ||
        !_mediaOpened ||
        state.isLoading ||
        state.errorCode != null ||
        !_current(state.playback.sessionId)) {
      return;
    }
    final currentSeconds = pos.inSeconds;
    SkipInterval? currentActiveSkip;
    final currentPosInDouble = pos.inMilliseconds / 1000.0;

    for (var skip in state.skipIntervals) {
      if (currentPosInDouble >= skip.startTime &&
          currentPosInDouble <= skip.endTime) {
        currentActiveSkip = skip;

        if (_settings.autoSkipEnabled && !_isAutoSkipping) {
          _isAutoSkipping = true;
          AppLog.info(
            'Auto-skipping active skip interval.',
            event: 'player.autoskip.applied',
            source: 'player_provider',
            data: {
              'skipType': skip.type,
              'startSeconds': skip.startTime,
              'endSeconds': skip.endTime,
            },
          );

          _engine.seek(
            Duration(milliseconds: (skip.endTime * 1000).toInt() + 500),
          );

          Future.delayed(const Duration(seconds: 2), () {
            _isAutoSkipping = false;
          });
        }
        break;
      }
    }

    if (state.activeSkip != currentActiveSkip) {
      AppLog.debug(
        'AniSkip control visibility changed.',
        event: 'player.skip.control.changed',
        source: 'player_provider',
        data: {'skipType': currentActiveSkip?.type ?? 'hidden'},
      );
      state = state.copyWith(
        playback: state.playback.copyWith(
          activeSkip: currentActiveSkip,
          clearActiveSkip: currentActiveSkip == null,
        ),
      );
    }

    if (currentSeconds != _lastStateSeconds) {
      _lastStateSeconds = currentSeconds;
      state = state.copyWith(playback: state.playback.copyWith(position: pos));
    }

    unawaited(
      _progress.onPosition(
        animeId: state.animeId,
        videoPath: state.videoPath,
        position: state.position,
        duration: state.duration,
      ),
    );
  }

  void _handleDuration(Duration dur) {
    if (!_mediaOpened || !_current(state.playback.sessionId)) return;
    state = state.copyWith(playback: state.playback.copyWith(duration: dur));
  }

  void _handlePlaying(bool playing) {
    if (_disposed || !_current(state.playback.sessionId)) return;
    if (state.isLoading) {
      // The engine can confirm playback while loadVideo is finishing its
      // state transition. Record the confirmation without exposing a
      // half-loaded playback state.
      if (playing) _sessionConfirmed = true;
      return;
    }
    if (!playing && !_sessionConfirmed) return;
    if (playing) _sessionConfirmed = true;
    state = state.copyWith(
      playback: state.playback.copyWith(isPlaying: playing),
    );
    if (playing) {
      _overlay.notifyPlayingChanged(true);
    } else {
      _overlay.notifyPlayingChanged(false);
      unawaited(
        _progress.saveNow(
          animeId: state.animeId,
          videoPath: state.videoPath,
          position: state.position,
        ),
      );
    }
  }

  void _handleVolume(double vol) {
    state = state.copyWith(tracks: state.tracks.copyWith(volume: vol));
  }

  void _handleTracks(PlaybackTracks tracks) {
    if (!_acceptTrackEvents) return;
    state = state.copyWith(
      tracks: state.tracks.copyWith(
        audioTracks: tracks.audio,
        subtitleTracks: tracks.subtitle,
      ),
    );
    if (_mediaOpened) _restoreTrackPreferences();
  }

  void _restoreTrackPreferences() {
    final animeId = state.animeId;
    if (animeId == null) return;
    final preferences = AnimeTrackPreferences(_prefs);
    if (!_audioRestored) {
      final index = preferences.match(animeId, 'audio', [
        for (final t in state.audioTracks)
          (id: t.id, title: t.title, language: t.language),
      ]);
      if (index != null) {
        _audioRestored = true;
        unawaited(
          _applySavedTrack(
            () => _engine.setAudioTrack(state.audioTracks[index]),
          ),
        );
      }
    }
    if (!_subtitleRestored) {
      final index = preferences.match(animeId, 'subtitle', [
        for (final t in state.subtitleTracks)
          (id: t.id, title: t.title, language: t.language),
      ]);
      if (index != null) {
        _subtitleRestored = true;
        unawaited(
          _applySavedTrack(
            () => _engine.setSubtitleTrack(state.subtitleTracks[index]),
          ),
        );
      }
    }
  }

  Future<void> _applySavedTrack(Future<void> Function() apply) async {
    try {
      await apply();
    } catch (error, stack) {
      AppLog.error(
        'Failed to restore saved track preference.',
        event: 'player.track.restore.failed',
        source: 'player_provider',
        error: error,
        stackTrace: stack,
      );
    }
  }

  void _handleTrack(PlaybackTrackSelection track) {
    if (!_acceptTrackEvents) return;
    state = state.copyWith(
      tracks: state.tracks.copyWith(
        currentAudio: track.audio,
        currentSubtitle: track.subtitle,
      ),
    );
  }

  void _handleCompleted(bool completed) {
    if (!_sessionConfirmed ||
        state.isLoading ||
        !_current(state.playback.sessionId)) {
      return;
    }
    if (!completed || !hasNextEpisode) return;
    final durationSeconds = state.duration.inSeconds;
    if (durationSeconds > 0 &&
        state.position.inSeconds * 10 < durationSeconds * 9) {
      // A completion signal for a freshly opened episode is stale when the
      // current session has not reached the end yet.
      return;
    }

    state = state.copyWith(
      playback: state.playback.copyWith(isVideoCompleted: true),
    );

    _lifecycle.scheduleNextEpisode(const Duration(seconds: 5), () {
      if (mounted && state.isVideoCompleted) {
        playNext();
      }
    });
  }

  void _handleLog(PlaybackLogEvent event) {
    final data = <String, Object?>{
      'prefix': event.prefix,
      'mpvLevel': event.level.name,
    };
    switch (event.level) {
      case PlaybackLogLevel.fatal:
      case PlaybackLogLevel.error:
        AppLog.error(
          event.text,
          event: 'player.mpv.log',
          source: 'player_provider',
          data: data,
        );
      case PlaybackLogLevel.warning:
        AppLog.warning(
          event.text,
          event: 'player.mpv.log',
          source: 'player_provider',
          data: data,
        );
      case PlaybackLogLevel.info:
        AppLog.info(
          event.text,
          event: 'player.mpv.log',
          source: 'player_provider',
          data: data,
        );
      case PlaybackLogLevel.verbose:
        AppLog.debug(
          event.text,
          event: 'player.mpv.log',
          source: 'player_provider',
          data: data,
        );
    }
  }

  void setVolume(double value) {
    _engine.setVolume(value);
    _pendingVolume = value;
    _volumeSaveTimer?.cancel();
    _volumeSaveTimer = Timer(const Duration(milliseconds: 500), _saveVolume);
    showUi();
  }

  void _saveVolume() {
    _volumeSaveTimer?.cancel();
    _volumeSaveTimer = null;
    final value = _pendingVolume;
    _pendingVolume = null;
    if (value != null) unawaited(_persistVolume(value));
  }

  Future<void> _persistVolume(double value) async {
    final attempt = OperationAttempt('volume');
    try {
      final saved = await _store.writePlayerVolume(value);
      if (!saved) throw const WriteRejected();
    } catch (error, stack) {
      AppLog.error(
        'Failed to save player volume.',
        event: 'player.volume.save.failed',
        source: 'player_provider',
        data: {
          ...attempt.fields,
          'stage': 'volume',
          'reason': failureReason(error).name,
        },
        error: error,
        stackTrace: stack,
      );
    }
  }

  void changeVolume(double delta) {
    double newVolume = (state.volume + delta).clamp(0.0, 100.0);
    setVolume(newVolume);
  }

  void toggleMute() {
    if (state.volume > 0) {
      _lastVolume = state.volume;
      setVolume(0.0);
    } else {
      // Restore the previous volume, or 100 if it was zero.
      setVolume(_lastVolume > 0 ? _lastVolume : 100.0);
    }
  }

  void cancelAutoPlay() {
    _lifecycle.cancelNextEpisode();
    state = state.copyWith(
      playback: state.playback.copyWith(isVideoCompleted: false),
    );
  }

  bool get hasNextEpisode {
    final currentIndex = state.playlist.indexOf(state.videoPath ?? '');
    return currentIndex != -1 && currentIndex + 1 < state.playlist.length;
  }

  Future<void> playNext() async {
    if (!hasNextEpisode || state.animeId == null) return;

    final currentIndex = state.playlist.indexOf(state.videoPath!);
    final nextPath = state.playlist[currentIndex + 1];

    await loadVideo(state.animeId!, nextPath);
  }

  /// Invalidates the active request even while its player route is popping.
  void cancelPendingLoad() {
    ++_loadGeneration;
    _durationWaitCancelled?.complete();
    _durationWaitCancelled = null;
    if (_documentProbeCancelled?.isCompleted == false) {
      _documentProbeCancelled!.complete();
    }
    _documentProbeCancelled = null;
    _acceptTrackEvents = false;
    _mediaOpened = false;
    _sessionConfirmed = false;
    _lifecycle.cancelNextEpisode();
  }

  Future<void> loadVideo(int animeId, String path) {
    showUi();
    cancelPendingLoad();
    if (animeId != state.animeId || path != state.videoPath) {
      _probeRetryOf = null;
    }
    _audioRestored = false;
    _subtitleRestored = false;
    final previous = state;
    final generation = _loadGeneration;
    state = state.copyWith(
      playback: state.playback.copyWith(
        isLoading: true,
        isPlaying: false,
        duration: Duration.zero,
        clearError: true,
        isVideoCompleted: false,
      ),
      ui: state.ui.copyWith(clearScrubPosition: true),
    );
    final operation = _loadQueue.then(
      (_) => _loadVideo(generation, animeId, path, previous),
    );
    _loadQueue = operation;
    return operation;
  }

  Future<Duration?> _waitForDuration() async {
    final cancelled = _durationWaitCancelled = Completer<void>();
    try {
      return await _engine.waitForDuration(cancelled: cancelled.future);
    } finally {
      _durationWaitCancelled = null;
    }
  }

  Future<void> _awaitPendingCleanup() async {
    final pending = _pendingCleanups[_repository];
    if (pending != null) await pending;
  }

  Future<void> _loadVideo(
    int generation,
    int animeId,
    String path,
    AppPlayerState previous,
  ) async {
    if (!_current(generation)) return;
    await _awaitPendingCleanup();
    if (!_current(generation)) return;
    final attempt = OperationAttempt('openVideo');
    var stage = 'pause';
    try {
      await _engine.pause();
      if (!_current(generation)) return;
      if (!previous.isLoading && previous.errorCode == null) {
        stage = 'persistProgress';
        await _progress.saveNow(
          animeId: previous.animeId,
          videoPath: previous.videoPath,
          position: previous.position,
        );
      }
      if (!_current(generation)) return;
      stage = 'probe';
      final probeCancelled = _documentProbeCancelled = Completer<void>();
      final probe = await AndroidDocuments.probe(
        path,
        cancellation: probeCancelled.future,
        retryOf: _probeRetryOf,
      );
      if (!_current(generation)) return;
      if (probe is Cancelled<void>) return;
      if (probe is OperationFailure) {
        _probeRetryOf = probe.attempt;
        Error.throwWithStackTrace(probe, probe.stack);
      }
      _probeRetryOf = null;
      stage = 'library';
      final anime = await _repository.getAnimeById(animeId);
      if (!_current(generation)) return;
      final savedSeconds = _progress.restore(anime, path);
      stage = 'tracks';
      final subsMap = AndroidDocuments.isDocumentUri(path)
          ? <String, List<String>>{}
          : await _applyExternalMedia(path, generation);
      if (!_current(generation)) return;
      final cached = anime?.skipData
          .where((s) => s.episodePath == path)
          .firstOrNull;
      final skips =
          cached?.intervals
              .map(
                (s) => SkipInterval(
                  type: s.type ?? 'op',
                  startTime: s.startTime ?? 0,
                  endTime: s.endTime ?? 0,
                ),
              )
              .toList() ??
          <SkipInterval>[];
      _lastStateSeconds = -1;
      state = state.copyWith(
        playback: PlayerPlaybackState(
          sessionId: generation,
          animeId: animeId,
          videoPath: path,
          windowTitle: anime?.title,
          isLoading: true,
          playlist: anime?.sortedEpisodes ?? [],
          skipIntervals: skips,
        ),
        tracks: PlayerTracksState(
          volume: state.volume,
          externalSubsMap: subsMap,
        ),
      );
      _runOptionalEngineOperation(
        'resetTrackSelection',
        _engine.resetTrackSelection,
      );
      _acceptTrackEvents = true;
      stage = 'open';
      await _engine.open(path).timeout(const Duration(seconds: 10));
      if (!_current(generation)) return;
      _mediaOpened = true;
      _restoreTrackPreferences();
      stage = 'duration';
      final duration = savedSeconds > 0
          ? await _waitForDuration()
          : await _engine.currentDuration;
      if (!_current(generation) || duration == null) return;
      if (savedSeconds > 0) {
        stage = 'seek';
        await _engine.seek(Duration(seconds: savedSeconds));
      }
      if (!_current(generation)) return;
      stage = 'play';
      await _engine.play();
      if (!_current(generation)) return;
      state = state.copyWith(
        playback: state.playback.copyWith(
          isLoading: false,
          isPlaying: true,
          position: Duration(seconds: savedSeconds),
          duration: state.duration == Duration.zero ? duration : state.duration,
        ),
      );
      _overlay.notifyPlayingChanged(true);
      _updatePresence(
        title: anime?.title ?? 'Anime',
        episode: 'Watching',
        currentPositionSeconds: savedSeconds,
        durationSeconds: state.duration.inSeconds,
      );
      if (cached == null && anime?.shikimoriId != null) {
        unawaited(_fetchSkipTimes(generation, anime!, path));
      }
    } catch (error, stack) {
      if (!_current(generation)) return;
      cancelPendingLoad();
      AppLog.error(
        'Video load failed.',
        event: 'player.video.load.failed',
        source: 'player_provider',
        data: {
          ...attempt.fields,
          'stage': stage,
          'reason': error is PlaybackException
              ? error.failure.name
              : failureReason(error).name,
          'animeId': stage == 'persistProgress' ? previous.animeId : animeId,
          'generation': generation,
        },
        error: error,
        stackTrace: stack,
      );
      state = state.copyWith(
        playback: state.playback.copyWith(
          animeId: animeId,
          videoPath: path,
          isLoading: false,
          isPlaying: false,
          errorCode: error is OperationFailure
              ? switch (error.reason) {
                  FailureReason.missing => 'missing',
                  FailureReason.accessDenied => 'accessDenied',
                  FailureReason.unavailable => 'unavailable',
                  FailureReason.timeout => 'timeout',
                  FailureReason.incomplete => 'incomplete',
                  _ => 'load',
                }
              : 'load',
          position: Duration.zero,
          duration: Duration.zero,
        ),
      );
    }
  }

  Future<void> _fetchSkipTimes(int generation, Anime anime, String path) async {
    final episode = AnimeFilenameParser.parseEpisodeNumber(
      AndroidDocuments.displayName(path),
    );
    if (episode == null) return;
    try {
      final malId = anime.shikimoriId!;
      final skips = (await _aniSkipService.getSkipTimes(
        malId,
        episode,
      )).intervals;
      if (!_current(generation) || skips.isEmpty) return;
      final accepted = await _repository.cacheSkipData(
        anime.id,
        EpisodeSkipData()
          ..episodePath = path
          ..intervals = skips
              .map(
                (s) => SkipIntervalDb()
                  ..type = s.type
                  ..startTime = s.startTime
                  ..endTime = s.endTime,
              )
              .toList(),
        expectedMalId: malId,
        isCurrent: () => _current(generation),
      );
      if (!accepted || !_current(generation)) return;
      state = state.copyWith(
        playback: state.playback.copyWith(skipIntervals: skips),
      );
    } catch (error, stack) {
      AppLog.error(
        'Skip metadata unavailable.',
        event: 'player.skip.metadata.failed',
        source: 'player_provider',
        data: {
          'animeId': anime.id,
          'malId': anime.shikimoriId,
          'episode': episode,
        },
        error: error,
        stackTrace: stack,
      );
    }
  }

  void _updatePresence({
    required String title,
    required String episode,
    int? currentPositionSeconds,
    int? durationSeconds,
    bool isPlaying = true,
  }) {
    if (!_rpcEnabled) return;
    _discordService.updatePresence(
      title: title,
      episode: episode,
      currentPositionSeconds: currentPositionSeconds,
      durationSeconds: durationSeconds,
      isPlaying: isPlaying,
    );
  }

  void applyPreferences({
    required String audioLanguage,
    required String subtitleLanguage,
    required bool discordEnabled,
    bool? autoSkipEnabled,
  }) {
    _settings = _settings.copyWith(
      audioLanguage: audioLanguage,
      subLanguage: subtitleLanguage,
      discordRpcEnabled: discordEnabled,
      autoSkipEnabled: autoSkipEnabled,
    );
    _runOptionalEngineOperation(
      'configureLanguages',
      () => _engine.configureLanguages(
        audioLanguage: audioLanguage,
        subtitleLanguage: subtitleLanguage,
      ),
    );
    _rpcEnabled = discordEnabled;
    if (!discordEnabled) {
      _discordService.dispose();
    } else if (state.videoPath != null) {
      _updatePresence(
        title: state.windowTitle ?? 'Anime',
        episode: 'Watching',
        isPlaying: state.isPlaying,
      );
    }
  }

  Future<Map<String, List<String>>> _applyExternalMedia(
    String videoPath,
    int generation,
  ) async {
    ExternalMedia? media;
    try {
      media = await _externalMedia.discover(videoPath);
    } catch (error, stack) {
      AppLog.error(
        'Failed to auto-detect external media.',
        event: 'player.external.media.discovery.failed',
        source: 'player_provider',
        data: {'generation': generation},
        error: error,
        stackTrace: stack,
      );
    }
    if (!_current(generation)) return {};
    _runOptionalEngineOperation(
      'configureExternalMedia',
      () => _engine.configureExternalMedia(
        audioDirectories: media?.audioDirs ?? const [],
        subtitleDirectories: media?.subDirs ?? const [],
        fontsDirectory: media?.fontsDir,
      ),
    );
    return media?.subs ?? {};
  }

  void togglePlay() {
    if (state.isLoading || state.errorCode != null) return;
    showUi();
    _engine.playOrPause();
    unawaited(
      _progress.saveNow(
        animeId: state.animeId,
        videoPath: state.videoPath,
        position: state.position,
      ),
    );
    final isGoingToPlay = !state.isPlaying;

    String epString = "Watching";
    if (state.videoPath != null) {
      final epIndex = state.playlist.indexOf(state.videoPath!) + 1;
      if (epIndex > 0) epString = 'Episode $epIndex';
    }

    _updatePresence(
      title: state.windowTitle ?? 'Anime',
      episode: isGoingToPlay ? epString : 'Paused',
      currentPositionSeconds: state.position.inSeconds,
      durationSeconds: state.duration.inSeconds,
      isPlaying: isGoingToPlay,
    );
  }

  void seek(Duration position) {
    _overlay.clearScrubPosition();
    _engine.seek(position);
    showUi();
  }

  void setScrubPosition(Duration? position) {
    if (!mounted) return;
    _overlay.setScrubPosition(position);
  }

  /// Persists the current in-memory position when Android backgrounds the
  /// player, without pausing playback or waiting for the periodic save.
  Future<void> flushProgress() async {
    if (_disposed ||
        !_mediaOpened ||
        state.isLoading ||
        state.errorCode != null) {
      return;
    }
    try {
      await _progress.saveNow(
        animeId: state.animeId,
        videoPath: state.videoPath,
        position: state.position,
      );
    } catch (error, stack) {
      AppLog.error(
        'Failed to flush player progress.',
        event: 'player.progress.flush.failed',
        source: 'player_provider',
        data: {'animeId': state.animeId},
        error: error,
        stackTrace: stack,
      );
    }
  }

  void toggleUi() {
    _overlay.toggleVisibility();

    _runOptionalEngineOperation(
      'setSubtitlesPosition',
      () => _engine.setSubtitlesPosition(controlsVisible: state.isUiVisible),
    );
  }

  void showUi() {
    _overlay.show();
  }

  /// Keeps controls visible while a continuous control such as the timeline
  /// or an open menu is active.
  void beginUiInteraction() {
    if (!mounted) return;
    _overlay.beginInteraction();
  }

  /// Resumes the normal hide delay after a continuous interaction ends.
  void endUiInteraction() {
    if (!mounted) return;
    _overlay.endInteraction();
  }

  void setAudioTrack(PlaybackAudioTrack track) {
    _audioRestored = true;
    unawaited(
      _selectTrack(
        'audio',
        track.id,
        track.title,
        track.language,
        state.audioTracks.indexOf(track),
        () => _engine.setAudioTrack(track),
      ),
    );
  }

  void setSubtitleTrack(PlaybackSubtitleTrack track) {
    _subtitleRestored = true;
    unawaited(
      _selectTrack(
        'subtitle',
        track.id,
        track.title,
        track.language,
        state.subtitleTracks.indexOf(track),
        () => _engine.setSubtitleTrack(track),
      ),
    );
  }

  Future<void> _selectTrack(
    String kind,
    String id,
    String? title,
    String? language,
    int index,
    Future<void> Function() apply,
  ) async {
    final animeId = state.animeId;
    if (animeId == null || state.isLoading || state.errorCode != null) return;
    try {
      await apply();
      final saved = await AnimeTrackPreferences(_prefs).save(
        animeId,
        kind,
        id: id,
        title: title,
        language: language,
        index: index,
      );
      if (!saved) {
        AppLog.warning(
          'Track preference was not persisted.',
          event: 'player.track.preference.not.persisted',
          source: 'player_provider',
          data: {'animeId': animeId, 'kind': kind, 'trackIndex': index},
        );
      }
    } catch (error, stack) {
      AppLog.error(
        'Failed to select or save track preference.',
        event: 'player.track.preference.save.failed',
        source: 'player_provider',
        data: {'animeId': animeId, 'kind': kind, 'trackIndex': index},
        error: error,
        stackTrace: stack,
      );
    }
  }

  void dispose() {
    if (_disposed || !_initialized) return;
    _disposed = true;
    _cleanup();
    markDetachedDisposed();
  }

  void _disposeFromProvider() {
    if (_disposed || !_initialized) return;
    _disposed = true;
    _cleanup();
  }

  void _cleanup() {
    cancelPendingLoad();
    _saveVolume();
    _overlay.dispose();
    _lifecycle.dispose();
    _discordService.dispose();
    final finalState = latestState;
    final finalSeconds = finalState.position.inSeconds;
    final finalPath = finalState.videoPath;
    final finalId = finalState.animeId;
    final duration = finalState.duration.inSeconds;

    if (finalId != null && finalPath != null && finalSeconds > 5) {
      if (duration > 0 && (duration - finalSeconds) < 5) {
        AppLog.info(
          'Resetting saved position because playback ended near the end.',
          event: 'player.position.reset',
          source: 'player_provider',
          data: {
            'animeId': finalId,
            'positionSeconds': finalSeconds,
            'durationSeconds': duration,
          },
        );
      } else {
        AppLog.info(
          'Saving playback position on exit.',
          event: 'player.position.save',
          source: 'player_provider',
          data: {
            'animeId': finalId,
            'positionSeconds': finalSeconds,
            'durationSeconds': duration,
          },
        );
      }
    }

    if (finalState.isPiP) {
      unawaited(_desktopWindow.restoreAfterPiP());
    }

    final previousCleanup =
        _pendingCleanups[_repository] ?? Future<void>.value();
    late final Future<void> cleanup;
    cleanup = previousCleanup
        .then((_) async {
          if (finalId != null && finalPath != null && finalSeconds > 5) {
            try {
              await _progress.finalize(
                animeId: finalId,
                videoPath: finalPath,
                position: Duration(seconds: finalSeconds),
                duration: Duration(seconds: duration),
              );
            } catch (error, stack) {
              AppLog.error(
                'Failed to finalize player progress.',
                event: 'player.progress.finalize.failed',
                source: 'player_provider',
                data: {'animeId': finalId},
                error: error,
                stackTrace: stack,
              );
            }
          }
          try {
            await _loadQueue;
            await _engine.dispose();
          } catch (error, stack) {
            AppLog.error(
              'Failed to dispose playback engine.',
              event: 'player.engine.dispose.failed',
              source: 'player_provider',
              error: error,
              stackTrace: stack,
            );
          }
        })
        .catchError((Object error, StackTrace stack) {
          AppLog.error(
            'Player cleanup failed.',
            event: 'player.cleanup.failed',
            source: 'player_provider',
            error: error,
            stackTrace: stack,
          );
        })
        .whenComplete(() {
          if (identical(_pendingCleanups[_repository], cleanup)) {
            _pendingCleanups.remove(_repository);
          }
        });
    _pendingCleanups[_repository] = cleanup;
    unawaited(cleanup);
  }

  void setPlaybackSpeed(double speed) {
    _engine.setRate(speed);
    state = state.copyWith(
      playback: state.playback.copyWith(playbackSpeed: speed),
    );
    AppLog.info(
      'Playback speed changed.',
      event: 'player.speed.changed',
      source: 'player_provider',
      data: {'speed': speed},
    );
    showUi();
  }

  void seekRelative(int seconds) {
    int newSeconds = state.position.inSeconds + seconds;
    if (newSeconds < 0) newSeconds = 0;
    if (state.duration.inSeconds > 0 && newSeconds > state.duration.inSeconds) {
      newSeconds = state.duration.inSeconds;
    }

    _engine.seek(Duration(seconds: newSeconds));
    showUi();
    AppLog.debug(
      'Relative seek applied.',
      event: 'player.seek.relative',
      source: 'player_provider',
      data: {'deltaSeconds': seconds, 'positionSeconds': newSeconds},
    );
  }

  Future<void> toggleFullscreen() async {
    showUi();
    if (!_desktopWindow.isDesktop) return;
    await _desktopWindow.toggleFullscreen();
  }

  /// Exits native fullscreen if it is active; returns whether it was closed.
  Future<bool> exitFullScreenIfActive() {
    if (!_desktopWindow.isDesktop) return Future.value(false);
    return _desktopWindow.exitFullScreenIfActive();
  }

  void toggleSideBar() {
    _overlay.toggleSidebar();
  }

  Future<void> togglePiP() async {
    showUi();
    if (!_desktopWindow.isDesktop) return;
    try {
      if (state.isPiP) {
        await _desktopWindow.exitPiP();
        if (!mounted) return;
        state = state.copyWith(ui: state.ui.copyWith(isPiP: false));
        AppLog.info(
          'Exiting picture-in-picture mode.',
          event: 'player.pip.exit',
          source: 'player_provider',
        );
      } else {
        await _desktopWindow.enterPiP(
          onPiPChanged: () {
            if (!mounted) return;
            // Update the UI before resizing to avoid RenderFlex errors.
            state = state.copyWith(ui: state.ui.copyWith(isPiP: true));
          },
        );
        AppLog.info(
          'Entering picture-in-picture mode.',
          event: 'player.pip.enter',
          source: 'player_provider',
        );
      }
    } catch (error, stack) {
      AppLog.error(
        'Failed to toggle picture-in-picture mode.',
        event: 'player.pip.toggle.failed',
        source: 'player_provider',
        error: error,
        stackTrace: stack,
      );
    }
  }
}
