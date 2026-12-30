import 'dart:async';

import '../../data/services/android_documents.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/anime.dart';
import '../../data/repositories/anime_repository.dart';
import '../../data/services/aniskip_service.dart';
import '../../data/services/anime_filename_parser.dart';
import '../../data/services/track_label_parser.dart';
import '../../data/services/playback_progress_service.dart';
import '../../data/services/preferences_store.dart';
import '../../providers/repositories_provider.dart';
import 'desktop_window_controller.dart';
import 'playback_backend.dart';
import 'playback_engine.dart';
import 'playback_types.dart';
import 'playback_video.dart';
import 'external_media_discovery.dart';
import 'expected_track_check.dart';
import 'missing_track_check.dart';
import 'playback_progress_tracker.dart';
import 'player_lifecycle.dart';
import 'player_overlay_controller.dart';
import 'player_state.dart';
import 'anime_track_preferences.dart';
import 'track_selection_policy.dart';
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

/// One independent sequence per kind and episode. An old completion must
/// never unlock a newer choice or persist an obsolete selection.
class _TrackChoice<T extends PlaybackTrack> {
  int revision = 0;
  bool manual = false;
  T? requested;
  T? applied;
  // Keep the most recent success and any newer commands still in flight.
  // An unsuccessful tap must not discard an earlier successful choice.
  final manualRequests = <int, ({T track, int index, bool done, T? before})>{};

  // Engine events may lag a successful command. Never retain inline media
  // or URI-backed tracks as feedback evidence.
  T? known;
  void observe(T track) {
    known =
        track.source == PlaybackTrackSource.embedded ||
            track.source == PlaybackTrackSource.attached
        ? track
        : null;
  }
}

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
  PlaybackBackend Function()? _engineFactory;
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
  Completer<void>? _loadAbort;
  Completer<void>? _durationWaitCancelled;
  Completer<void>? _documentProbeCancelled;
  OperationAttempt? _probeRetryOf;
  Timer? _volumeSaveTimer;
  Timer? _confirmationTimer;
  double? _pendingVolume;
  var _audioChoice = _TrackChoice<PlaybackAudioTrack>();
  var _subtitleChoice = _TrackChoice<PlaybackSubtitleTrack>();
  ({PlaybackTrack before, PlaybackTrack after})? _lastManualTrackChange;
  bool _acceptTrackEvents = false;
  bool _mediaOpened = false;
  bool _mediaOpening = false;
  bool _openPending = false;
  bool _engineUncertain = false;
  bool _playbackRequested = false;
  int _volumeRequest = 0;
  int _speedRequest = 0;
  int _seekRequest = 0;
  Future<void> _pendingProgressWork = Future.value();
  Duration _confirmationTimeout = const Duration(seconds: 10);
  Duration _openTimeout = const Duration(seconds: 10);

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

  /// Latest successful manual track change in this playback session.
  ({PlaybackTrack before, PlaybackTrack after})? get lastManualTrackChange =>
      _lastManualTrackChange;

  PlaybackVideoOutput createVideoOutput(PlaybackVideoConfig config) {
    try {
      return _engine.createVideoOutput(config);
    } catch (error, stack) {
      final unsupported =
          error is PlaybackException &&
          error.failure == PlaybackFailure.unsupported;
      final failure = unsupported
          ? PlaybackFailure.unsupported
          : error is PlaybackException
          ? error.failure
          : PlaybackFailure.unknown;
      final reason = error is PlaybackException
          ? error.failure.name
          : failureReason(error).name;
      if (!unsupported) {
        AppLog.error(
          'Failed to create video output.',
          event: 'player.video.output.create.failed',
          source: 'player_provider',
          data: {'failure': failure.name, 'stage': 'output', 'reason': reason},
          error: error,
          stackTrace: stack,
        );
        Error.throwWithStackTrace(error, stack);
      }
      AppLog.warning(
        'Video output is unsupported by the playback backend.',
        event: 'player.video.output.unsupported',
        source: 'player_provider',
        data: {'failure': failure.name, 'stage': 'output', 'reason': reason},
        error: error,
        stackTrace: stack,
      );
      return const UnsupportedPlaybackVideoOutput();
    }
  }

  void _runOptionalEngineOperation(String name, void Function() operation) {
    final attempt = OperationAttempt(name);
    try {
      operation();
    } catch (error, stack) {
      final unsupported =
          error is PlaybackException &&
          error.failure == PlaybackFailure.unsupported;
      final reason = error is PlaybackException
          ? error.failure.name
          : failureReason(error).name;
      if (unsupported) {
        AppLog.warning(
          'Playback operation is unsupported by the playback backend.',
          event: 'player.operation.unsupported',
          source: 'player_provider',
          data: {...attempt.fields, 'stage': 'operation', 'reason': reason},
          error: error,
          stackTrace: stack,
        );
        return;
      }
      AppLog.warning(
        'Optional playback operation failed.',
        event: 'player.operation.failed',
        source: 'player_provider',
        data: {...attempt.fields, 'stage': 'operation', 'reason': reason},
        error: error,
        stackTrace: stack,
      );
    }
  }

  void _handleProgressUnsaved(bool unsaved) {
    if (!mounted) return;
    if (state.playback.progressSaveFailed == unsaved) return;
    state = state.copyWith(
      playback: state.playback.copyWith(progressSaveFailed: unsaved),
    );
  }

  void _cancelConfirmationTimer() {
    _confirmationTimer?.cancel();
    _confirmationTimer = null;
  }

  String _failureName(Object error) => error is PlaybackException
      ? error.failure.name
      : failureReason(error).name;

  void _logCommandFailure(
    String operation,
    Object error,
    StackTrace stack, {
    String stage = 'command',
    int? animeId,
  }) {
    final data = <String, Object>{
      ...OperationAttempt(operation).fields,
      'stage': stage,
      'reason': _failureName(error),
    };
    final id = animeId ?? state.animeId;
    if (id != null) data['animeId'] = id;
    AppLog.warning(
      'Playback command failed.',
      event: 'player.command.failed',
      source: 'player_provider',
      data: data,
      error: error,
      stackTrace: stack,
    );
  }

  void _logPlaybackFailure({
    required String stage,
    required String reason,
    Object? error,
    StackTrace? stack,
  }) {
    final data = <String, Object>{
      ...OperationAttempt('playback').fields,
      'stage': stage,
      'reason': reason,
    };
    final animeId = state.animeId;
    if (animeId != null) data['animeId'] = animeId;
    AppLog.error(
      'Playback failed.',
      event: 'player.playback.failed',
      source: 'player_provider',
      data: data,
      error: error,
      stackTrace: stack,
    );
  }

  void _handleStreamError(String stream, Object error, StackTrace stack) {
    if (_disposed) return;
    AppLog.warning(
      'Playback stream failed.',
      event: 'player.stream.failed',
      source: 'player_provider',
      data: {
        'operation': 'stream',
        'stage': stream,
        'reason': _failureName(error),
      },
      error: error,
      stackTrace: stack,
    );
  }

  Future<T> _awaitLoad<T>(Future<T> operation, int generation) {
    final abort = _loadAbort;
    if (abort == null) return operation;
    final completer = Completer<T>();
    var settled = false;
    void fail(Object error, StackTrace stack) {
      if (settled) return;
      settled = true;
      if (!completer.isCompleted) completer.completeError(error, stack);
    }

    operation.then<void>(
      (value) {
        if (settled) return;
        if (!_current(generation)) return;
        settled = true;
        if (!completer.isCompleted) completer.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        if (settled) return;
        if (!_current(generation)) return;
        settled = true;
        if (!completer.isCompleted) completer.completeError(error, stack);
      },
    );
    abort.future.then((_) {
      fail(const _LoadCancelled(), StackTrace.current);
    });
    return completer.future;
  }

  @override
  bool get mounted => !_disposed && super.mounted;

  PlayerNotifier(
    AnimeRepository repository,
    SharedPreferences prefs, {
    PlaybackProgressTracker? progress,
    PlaybackBackend? engine,
    PlaybackBackend Function()? engineFactory,
    DiscordService? discordService,
    ExternalMediaDiscovery? externalMedia,
    DesktopWindowController? desktopWindow,
    AniSkipService? aniSkipService,
    AppSettings? settings,
    Duration confirmationTimeout = const Duration(seconds: 10),
    Duration openTimeout = const Duration(seconds: 10),
  }) : _providerCreated = false {
    _confirmationTimeout = confirmationTimeout;
    _openTimeout = openTimeout;
    _configure(
      repository,
      prefs,
      progress: progress,
      engine: engine,
      engineFactory: engineFactory,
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
    PlaybackBackend Function()? engineFactory,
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
        PlaybackProgressTracker(
          PlaybackProgressService(repository),
          onUnsavedChanged: _handleProgressUnsaved,
        );
    _engineFactory = engineFactory;
    _engine = engine ?? engineFactory?.call() ?? PlaybackEngine();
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
        onStreamError: _handleStreamError,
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
          engineFactory: ref.read(playbackBackendFactoryProvider),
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
    _cancelConfirmationTimer();
    if (_loadAbort?.isCompleted == false) _loadAbort!.complete();
    _loadAbort = null;
    _loadQueue = Future.value();
    _durationWaitCancelled = null;
    _documentProbeCancelled = null;
    _probeRetryOf = null;
    _volumeSaveTimer?.cancel();
    _volumeSaveTimer = null;
    _pendingVolume = null;
    _audioChoice = _TrackChoice();
    _subtitleChoice = _TrackChoice();
    _lastManualTrackChange = null;
    _acceptTrackEvents = false;
    _mediaOpened = false;
    _mediaOpening = false;
    _openPending = false;
    _engineUncertain = false;
    _playbackRequested = false;
    _volumeRequest = 0;
    _speedRequest = 0;
    _seekRequest = 0;
    _pendingProgressWork = Future.value();
    _sessionConfirmed = true;
    _lastStateSeconds = -1;
    _isAutoSkipping = false;
    _lastVolume = 100.0;
  }

  void _initPlayer() {
    _rpcEnabled = _settings.discordRpcEnabled;
    try {
      _engine.initialize(
        volume: _settings.playerVolume,
        audioLanguages: _settings.audioLanguage,
        subtitleLanguages: _settings.subLanguage,
      );
    } catch (error, stack) {
      _logCommandFailure('initialize', error, stack, stage: 'initialize');
    }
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

          unawaited(
            _performSeek(
              Duration(milliseconds: (skip.endTime * 1000).toInt() + 500),
              optimistic: false,
            ),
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
    // Once a local file's duration is known, late duration events from a
    // previous media session must not replace it.
    if (!state.isLoading && state.duration > Duration.zero) return;
    state = state.copyWith(playback: state.playback.copyWith(duration: dur));
  }

  void _handlePlaying(bool playing) {
    if (_disposed) return;
    if (!_current(state.playback.sessionId)) return;
    final detached = state.playback.videoPath == null;
    if (!_mediaOpened && !detached) return;
    if (playing) {
      if (!_playbackRequested) return;
      if (_sessionConfirmed && state.isPlaying && !state.isLoading) return;
      _sessionConfirmed = true;
      _playbackRequested = true;
      _cancelConfirmationTimer();
      if (state.isLoading) {
        // The engine can confirm playback while loadVideo is finishing its
        // state transition. The load continuation applies the final state.
        return;
      }
      final wasPlaying = state.isPlaying;
      state = state.copyWith(
        playback: state.playback.copyWith(
          isPlaying: true,
          isPlaybackConfirmed: true,
        ),
      );
      if (!wasPlaying) {
        _overlay.notifyPlayingChanged(true);
        _updatePresence(
          title: state.windowTitle ?? 'Anime',
          episode: 'Watching',
          currentPositionSeconds: state.position.inSeconds,
          durationSeconds: state.duration.inSeconds,
        );
      }
      return;
    }
    if (!_sessionConfirmed || state.isLoading) return;
    if (!state.isPlaying) return;
    state = state.copyWith(playback: state.playback.copyWith(isPlaying: false));
    _overlay.notifyPlayingChanged(false);
    if (state.animeId != null && state.videoPath != null) {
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

  void _applyTracks(PlaybackTracks tracks) {
    state = state.copyWith(
      tracks: state.tracks.copyWith(
        audioTracks: tracks.audio,
        subtitleTracks: tracks.subtitle,
      ),
    );
  }

  void _handleTracks(PlaybackTracks tracks) {
    if (!_acceptTrackEvents || !_mediaOpened || _mediaOpening) return;
    if (!_current(state.playback.sessionId)) return;
    _applyTracks(tracks);
    _restoreTrackPreferences();
  }

  void _restoreTrackPreferences() {
    final animeId = state.animeId;
    if (animeId == null) return;
    _restoreTrack(
      animeId,
      TrackKind.audio,
      _audioChoice,
      state.audioTracks,
      state.currentAudio,
      _engine.setAudioTrack,
    );
    _restoreSubtitles(animeId);
  }

  void _restoreSubtitles(int animeId) {
    _restoreTrack(
      animeId,
      TrackKind.subtitle,
      _subtitleChoice,
      state.subtitleTracks,
      state.currentSubtitle,
      _engine.setSubtitleTrack,
    );
  }

  PlaybackAudioTrack? get _audioForSubtitles {
    final selected = _audioChoice.applied;
    // Auto is a mode. The engine can still report a concrete playing track.
    final audio = selected == null || selected.isAuto
        ? state.currentAudio
        : selected;
    if (audio == null || audio.isOff || audio.isAuto) return null;
    final index = state.audioTracks.indexOf(audio);
    return index < 0 ? null : state.audioTracks[index];
  }

  /// The backend may complete two commands out of order. Repair the actual
  /// selection as well as preventing an obsolete preference write. A pending
  /// newer command will apply itself; never replay into another episode.
  Future<bool> _applyChoice<T extends PlaybackTrack>(
    _TrackChoice<T> choice,
    T target,
    Future<void> Function(T) apply,
    int generation,
    int request,
  ) async {
    var sent = target;
    while (_current(generation)) {
      await apply(sent);
      if (!_current(generation)) return false;
      final manual = choice.manualRequests[request];
      if (manual != null) {
        // Retire older commands in this continuation: two completions may
        // already be queued before the caller of _applyChoice resumes.
        choice.manualRequests.removeWhere((revision, _) => revision < request);
        choice.manualRequests[request] = (
          track: target,
          index: manual.index,
          done: true,
          before: manual.before,
        );
      }
      if (request == choice.revision || manual != null) {
        choice.applied = target;
        choice.observe(target);
        return true;
      }
      final latest = choice.applied;
      if (latest == null || latest == sent || choice.requested == null) {
        return false;
      }
      sent = latest;
    }
    return false;
  }

  void _restoreTrack<T extends PlaybackTrack>(
    int animeId,
    TrackKind kind,
    _TrackChoice<T> choice,
    List<T> tracks,
    T? current,
    Future<void> Function(T) apply,
  ) {
    if (choice.manual) return;
    // A vanished track may return under the same ID. It is no longer an
    // active selection, and a pending command for it is obsolete.
    if (choice.requested != null && !tracks.contains(choice.requested)) {
      choice.revision++;
      choice.requested = null;
    }
    if (!tracks.contains(choice.applied)) choice.applied = null;
    if (tracks.isEmpty) return;
    final saved = AnimeTrackPreferences(_prefs)
        .matchTracks(animeId, kind.name, tracks);
    final audio = kind == TrackKind.audio;
    final languages = audio ? _settings.audioLanguage : _settings.subLanguage;
    final key = audio
        ? PreferencesStore.audioLanguageKey
        : PreferencesStore.subtitleLanguageKey;
    final defaults = audio
        ? PreferencesStore.defaultAudioLanguage
        : PreferencesStore.defaultSubtitleLanguage;
    final explicit =
        languages != defaults ||
        PreferencesStore.normalizeLanguageList(
          _store.readString(key),
          '',
        ).isNotEmpty;
    final target = saved != null
        ? tracks[saved]
        : TrackSelectionPolicy.choose(
            tracks: tracks,
            // A pending command can still change the selection. Compare
            // against its target if a newer preference arrives meanwhile.
            current: choice.requested != choice.applied
                ? choice.requested ?? current
                : current,
            languages: languages,
            explicit: explicit,
            audio: audio ? null : _audioForSubtitles,
            preferredAudioLanguages: _settings.audioLanguage,
          );
    if (target == null || target == choice.requested) return;
    choice.requested = target;
    final request = ++choice.revision;
    final generation = _loadGeneration;
    bool active() => _current(generation) && request == choice.revision;
    Future<void> restore() async {
      try {
        if (!await _applyChoice(choice, target, apply, generation, request) ||
            !active()) {
          return;
        }
        if (audio) _restoreSubtitles(animeId);
      } catch (error, stack) {
        if (!active()) return;
        choice.requested = null;
        AppLog.warning(
          'Failed to restore track preference.',
          event: 'player.track.restore.failed',
          source: 'player_provider',
          data: {
            'operation': 'restoreTrack',
            'stage': 'tracks',
            'reason': _failureName(error),
          },
          error: error,
          stackTrace: stack,
        );
      }
    }

    unawaited(restore());
  }

  void _applyTrackSelection(PlaybackTrackSelection track) {
    state = state.copyWith(
      tracks: state.tracks.copyWith(
        currentAudio: track.audio,
        currentSubtitle: track.subtitle,
      ),
    );
  }

  void _handleTrack(PlaybackTrackSelection track) {
    if (!_acceptTrackEvents || !_mediaOpened || _mediaOpening) return;
    if (!_current(state.playback.sessionId)) return;
    final audioChanged = state.currentAudio != track.audio;
    _audioChoice.observe(track.audio);
    _subtitleChoice.observe(track.subtitle);
    _applyTrackSelection(track);
    if (audioChanged && state.animeId != null) {
      _restoreSubtitles(state.animeId!);
    }
  }

  void _handleCompleted(bool completed) {
    if (!_sessionConfirmed ||
        state.isLoading ||
        !_current(state.playback.sessionId)) {
      return;
    }
    if (!completed) {
      _lifecycle.cancelNextEpisode();
      if (state.isVideoCompleted) {
        state = state.copyWith(
          playback: state.playback.copyWith(isVideoCompleted: false),
        );
      }
      return;
    }
    if (!hasNextEpisode) return;
    final durationSeconds = state.duration.inSeconds;
    if (durationSeconds > 0 &&
        state.position.inSeconds * 10 < durationSeconds * 9) {
      // A completion signal for a freshly opened episode is stale when the
      // current session has not reached the end yet.
      return;
    }

    final generation = _loadGeneration;
    state = state.copyWith(
      playback: state.playback.copyWith(isVideoCompleted: true),
    );

    _lifecycle.scheduleNextEpisode(const Duration(seconds: 5), () {
      if (mounted && state.isVideoCompleted && _current(generation)) {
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
    if (event.level == PlaybackLogLevel.fatal &&
        _mediaOpened &&
        _current(state.playback.sessionId) &&
        state.errorCode == null) {
      _failPlayback(
        state.playback.sessionId,
        errorCode: 'playback',
        stage: 'backend',
        reason: 'decode',
      );
    }
  }

  Future<void> setVolume(double value) async {
    final generation = _loadGeneration;
    final animeId = state.animeId;
    final previous = state.volume;
    final request = ++_volumeRequest;
    state = state.copyWith(tracks: state.tracks.copyWith(volume: value));
    _pendingVolume = value;
    _volumeSaveTimer?.cancel();
    _volumeSaveTimer = Timer(const Duration(milliseconds: 500), _saveVolume);
    showUi();
    try {
      await _engine.setVolume(value);
    } catch (error, stack) {
      if (!mounted) return;
      if (request == _volumeRequest && _current(generation)) {
        state = state.copyWith(tracks: state.tracks.copyWith(volume: previous));
        if (_pendingVolume == value) {
          _pendingVolume = null;
          _volumeSaveTimer?.cancel();
          _volumeSaveTimer = null;
        }
      }
      _logCommandFailure('setVolume', error, stack, animeId: animeId);
    }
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

  void _cancelCompletionCountdown() {
    _lifecycle.cancelNextEpisode();
    if (state.isVideoCompleted) {
      state = state.copyWith(
        playback: state.playback.copyWith(isVideoCompleted: false),
      );
    }
  }

  void cancelAutoPlay() {
    _cancelCompletionCountdown();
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
    _cancelConfirmationTimer();
    if (_loadAbort?.isCompleted == false) _loadAbort!.complete();
    _loadAbort = null;
    _durationWaitCancelled?.complete();
    _durationWaitCancelled = null;
    if (_documentProbeCancelled?.isCompleted == false) {
      _documentProbeCancelled!.complete();
    }
    _documentProbeCancelled = null;
    if (_openPending) _engineUncertain = true;
    _openPending = false;
    _acceptTrackEvents = false;
    _mediaOpened = false;
    _mediaOpening = false;
    _playbackRequested = false;
    _sessionConfirmed = false;
    _audioChoice = _TrackChoice();
    _subtitleChoice = _TrackChoice();
    _lastManualTrackChange = null;
    _lifecycle.cancelNextEpisode();
  }

  Future<void> loadVideo(int animeId, String path) {
    showUi();
    cancelPendingLoad();
    if (animeId != state.animeId || path != state.videoPath) {
      _probeRetryOf = null;
    }
    final previous = state;
    final generation = _loadGeneration;
    _loadAbort = Completer<void>();
    state = state.copyWith(
      playback: state.playback.copyWith(
        isLoading: true,
        isPlaying: false,
        duration: Duration.zero,
        clearError: true,
        isVideoCompleted: false,
        isPlaybackConfirmed: false,
      ),
      ui: state.ui.copyWith(clearScrubPosition: true),
    );
    final operation = _loadQueue.then(
      (_) => _loadVideo(generation, animeId, path, previous),
    );
    _loadQueue = operation;
    return operation;
  }

  Future<void> _persistPreviousProgress(AppPlayerState previous) {
    if (previous.isLoading || previous.errorCode != null) {
      return _chainPendingProgress(_progress.retryPending());
    }
    final animeId = previous.animeId;
    final videoPath = previous.videoPath;
    if (animeId == null || videoPath == null) {
      return _pendingProgressWork;
    }
    return _chainPendingProgress(
      _progress.finalize(
        animeId: animeId,
        videoPath: videoPath,
        position: previous.position,
        duration: previous.duration,
      ),
    );
  }

  Future<void> _chainPendingProgress(Future<void> work) {
    final previous = _pendingProgressWork;
    final chained = previous.then((_) => work).catchError((
      Object error,
      StackTrace stack,
    ) {
      AppLog.warning(
        'Background progress persistence failed.',
        event: 'player.progress.save.failed',
        source: 'player_provider',
        data: {
          'operation': 'persistProgress',
          'stage': 'position',
          'reason': _failureName(error),
        },
        error: error,
        stackTrace: stack,
      );
    });
    _pendingProgressWork = chained;
    return chained;
  }

  Future<Duration?> _waitForDuration(int generation) async {
    final cancelled = _durationWaitCancelled = Completer<void>();
    try {
      return await _awaitLoad(
        _engine.waitForDuration(cancelled: cancelled.future),
        generation,
      );
    } finally {
      _durationWaitCancelled = null;
    }
  }

  Future<void> _awaitPendingCleanup() async {
    final pending = _pendingCleanups[_repository];
    if (pending != null) await pending;
  }

  void _startConfirmationTimer(int generation) {
    _cancelConfirmationTimer();
    _confirmationTimer = Timer(_confirmationTimeout, () {
      _confirmationTimer = null;
      if (!_current(generation) || _sessionConfirmed || !_playbackRequested) {
        return;
      }
      _failPlayback(
        generation,
        errorCode: 'timeout',
        stage: 'confirmation',
        reason: 'timeout',
      );
    });
  }

  void _failPlayback(
    int generation, {
    required String errorCode,
    required String stage,
    required String reason,
    Object? error,
    StackTrace? stack,
  }) {
    if (!_current(generation)) return;
    _logPlaybackFailure(
      stage: stage,
      reason: reason,
      error: error,
      stack: stack,
    );
    cancelPendingLoad();
    state = state.copyWith(
      playback: state.playback.copyWith(
        isLoading: false,
        isPlaying: false,
        errorCode: errorCode,
        isPlaybackConfirmed: false,
      ),
    );
    _overlay.notifyPlayingChanged(false);
    unawaited(_pauseAfterFailure());
  }

  Future<void> _pauseAfterFailure() async {
    try {
      await _engine.pause();
    } catch (error, stack) {
      if (!mounted) return;
      _logCommandFailure('pause', error, stack, stage: 'playback');
    }
  }

  Future<void> _replaceEngineIfUncertain() async {
    if (!_engineUncertain) return;
    final factory = _engineFactory;
    if (factory == null) {
      _engineUncertain = false;
      return;
    }
    final oldEngine = _engine;
    _lifecycle.dispose();
    try {
      // The retired engine retains its own leases until native work settles.
      // A stalled native command must not prevent a replacement from loading.
      await oldEngine.dispose().timeout(const Duration(seconds: 2));
    } catch (error, stack) {
      AppLog.warning(
        'Failed to dispose uncertain playback engine.',
        event: 'player.engine.dispose.failed',
        source: 'player_provider',
        data: {
          'operation': 'dispose',
          'stage': 'teardown',
          'reason': _failureName(error),
        },
        error: error,
        stackTrace: stack,
      );
    }
    if (!mounted) return;
    final replacement = factory();
    _engine = replacement;
    _engineUncertain = false;
    _startPlayer();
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
    unawaited(_persistPreviousProgress(previous));
    final attempt = OperationAttempt('openVideo');
    var stage = 'engine';
    try {
      await _replaceEngineIfUncertain();
      if (!_current(generation)) return;
      stage = 'pause';
      try {
        await _awaitLoad(_engine.pause(), generation);
      } on _LoadCancelled {
        return;
      } catch (error, stack) {
        if (!_current(generation)) return;
        _logCommandFailure('pause', error, stack, stage: 'pause');
      }
      if (!_current(generation)) return;
      stage = 'probe';
      final probeCancelled = _documentProbeCancelled = Completer<void>();
      final probe = await _awaitLoad(
        AndroidDocuments.probe(
          path,
          cancellation: probeCancelled.future,
          retryOf: _probeRetryOf,
        ),
        generation,
      );
      if (!_current(generation)) return;
      if (probe is Cancelled<void>) return;
      if (probe is OperationFailure) {
        _probeRetryOf = probe.attempt;
        Error.throwWithStackTrace(probe, probe.stack);
      }
      _probeRetryOf = null;
      stage = 'library';
      final anime = await _awaitLoad(
        _repository.getAnimeById(animeId),
        generation,
      );
      if (!_current(generation)) return;
      final savedSeconds = _progress.restore(anime, path);
      stage = 'tracks';
      final external = await _applyExternalMedia(path, generation);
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
          progressSaveFailed: state.playback.progressSaveFailed,
          playlist: anime?.sortedEpisodes ?? [],
          skipIntervals: skips,
        ),
        tracks: PlayerTracksState(volume: state.volume),
      );
      _runOptionalEngineOperation(
        'resetTrackSelection',
        _engine.resetTrackSelection,
      );
      _mediaOpening = true;
      _acceptTrackEvents = true;
      stage = 'open';
      try {
        _openPending = true;
        final rawOpen = _engine.open(path);
        unawaited(
          rawOpen.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
        );
        await _awaitLoad(rawOpen, generation).timeout(_openTimeout);
        _openPending = false;
      } on TimeoutException {
        _openPending = false;
        _engineUncertain = true;
        rethrow;
      } on _LoadCancelled {
        _openPending = false;
        _engineUncertain = true;
        return;
      } catch (error) {
        _openPending = false;
        rethrow;
      }
      if (!_current(generation)) return;
      _mediaOpening = false;
      _mediaOpened = true;
      _acceptTrackEvents = external.isEmpty;
      if (_acceptTrackEvents) _restoreTrackPreferences();
      stage = 'duration';
      final duration = await _waitForDuration(generation);
      if (!_current(generation) || duration == null) return;
      if (external.isNotEmpty) {
        stage = 'tracks';
        _acceptTrackEvents = true;
        try {
          _openPending = true;
          await _awaitLoad(
            _engine.attachExternalTracks(
              external,
              cancelled: _loadAbort!.future,
            ),
            generation,
          ).timeout(const Duration(seconds: 5));
        } on _LoadCancelled {
          return;
        } catch (error, stack) {
          if (!_current(generation)) return;
          if (error is TimeoutException) _engineUncertain = true;
          _logCommandFailure(
            'configureExternalMedia',
            error,
            stack,
            stage: 'tracks',
          );
        } finally {
          _openPending = false;
        }
        if (!_current(generation)) return;
        _restoreTrackPreferences();
      }
      if (savedSeconds > 0) {
        stage = 'seek';
        await _awaitLoad(
          _engine.seek(Duration(seconds: savedSeconds)),
          generation,
        );
      }
      if (!_current(generation)) return;
      stage = 'play';
      _playbackRequested = true;
      _startConfirmationTimer(generation);
      await _awaitLoad(_engine.play(), generation);
      if (!_current(generation)) return;
      final confirmed = _sessionConfirmed;
      state = state.copyWith(
        playback: state.playback.copyWith(
          isLoading: false,
          isPlaying: confirmed,
          isPlaybackConfirmed: confirmed,
          position: Duration(seconds: savedSeconds),
          duration: state.duration == Duration.zero ? duration : state.duration,
        ),
      );
      if (confirmed) {
        _cancelConfirmationTimer();
        _overlay.notifyPlayingChanged(true);
        _updatePresence(
          title: anime?.title ?? 'Anime',
          episode: 'Watching',
          currentPositionSeconds: savedSeconds,
          durationSeconds: state.duration.inSeconds,
        );
      }
      if (cached == null && anime?.shikimoriId != null) {
        unawaited(_fetchSkipTimes(generation, anime!, path));
      }
    } catch (error, stack) {
      if (error is _LoadCancelled || !_current(generation)) return;
      _cancelConfirmationTimer();
      cancelPendingLoad();
      AppLog.error(
        'Video load failed.',
        event: 'player.video.load.failed',
        source: 'player_provider',
        data: {
          ...attempt.fields,
          'stage': stage,
          'reason': _failureName(error),
          'animeId': animeId,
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
          isPlaybackConfirmed: false,
          position: Duration.zero,
          duration: Duration.zero,
        ),
      );
      _overlay.notifyPlayingChanged(false);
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
    final languagesChanged =
        audioLanguage != _settings.audioLanguage ||
        subtitleLanguage != _settings.subLanguage;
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
    if (languagesChanged && _acceptTrackEvents && _mediaOpened) {
      _restoreTrackPreferences();
    }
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

  bool _canCheckTracks(int session, String path) =>
      _current(session) &&
      _mediaOpened &&
      !state.isLoading &&
      state.errorCode == null &&
      state.playback.sessionId == session &&
      state.videoPath == path;

  Future<ExpectedTrackCheck> checkExpectedFile(
    PlayerTrackKind kind,
    String basename,
  ) async {
    const unavailable = ExpectedTrackCheck.unavailable();
    if (!mounted) return unavailable;
    final session = state.playback.sessionId;
    final path = state.videoPath;
    if (path == null || !_canCheckTracks(session, path)) return unavailable;
    // Sample the engine after discovery, including any late attachments.
    Iterable<PlaybackTrack> currentTracks() sync* {
      if (_canCheckTracks(session, path)) {
        yield* kind == PlayerTrackKind.audio
            ? state.audioTracks
            : state.subtitleTracks;
      }
    }

    final result = await checkExpectedTrack(
      discovery: _externalMedia,
      videoPath: path,
      kind: kind,
      basename: basename,
      engineTracks: currentTracks(),
      cancellation: _loadAbort?.future,
    );
    return _canCheckTracks(session, path) ? result : unavailable;
  }

  /// Read-only check for external audio or subtitle files of the active episode.
  Future<MissingTrackCheck> checkMissingTracks(PlayerTrackKind kind) async {
    if (!mounted) return const MissingTrackCheck.unavailable();
    final session = state.playback.sessionId;
    final videoPath = state.videoPath;
    if (videoPath == null || !_canCheckTracks(session, videoPath)) {
      return const MissingTrackCheck.unavailable();
    }
    final media = await discoverMediaForMissingTrackCheck(
      _externalMedia,
      videoPath,
      cancellation: _loadAbort?.future,
    );
    if (!_canCheckTracks(session, videoPath)) {
      return const MissingTrackCheck.unavailable();
    }
    return evaluateMissingTrackCheck(
      media: media,
      videoPath: videoPath,
      kind: kind,
      engineTracks: kind == PlayerTrackKind.audio
          ? state.audioTracks
          : state.subtitleTracks,
    );
  }

  Future<List<PlaybackExternalTrack>> _applyExternalMedia(
    String videoPath,
    int generation,
  ) async {
    ExternalMedia? media;
    var tracks = const <PlaybackExternalTrack>[];
    final abort = _loadAbort;
    try {
      media = await _awaitLoad<ExternalMedia>(
        _externalMedia.discover(videoPath, cancellation: abort?.future),
        generation,
      );
      if (!_current(generation)) return const [];
      tracks = media.tracksFor(videoPath);
    } catch (error, stack) {
      if (error is _LoadCancelled ||
          error is ReleaseMediaDiscoveryCancelled ||
          !_current(generation)) {
        return const [];
      }
      AppLog.warning(
        'Failed to auto-detect external media.',
        event: 'player.external.media.discovery.failed',
        source: 'player_provider',
        data: {
          'operation': 'discoverMedia',
          'stage': 'tracks',
          'reason': _failureName(error),
          'generation': generation,
        },
        error: error,
        stackTrace: stack,
      );
    }
    if (!_current(generation)) return const [];
    _runOptionalEngineOperation(
      'configureExternalMedia',
      () => _engine.configureExternalMedia(fontsDirectory: media?.fontsDir),
    );
    return tracks;
  }

  Future<void> togglePlay() async {
    if (state.isLoading || state.errorCode != null) return;
    final generation = _loadGeneration;
    final animeId = state.animeId;
    showUi();
    _cancelCompletionCountdown();
    final wasRequested = _playbackRequested;
    _playbackRequested = true;
    final isGoingToPlay = !state.isPlaying;
    try {
      await _engine.playOrPause();
    } catch (error, stack) {
      if (!mounted) return;
      if (_current(generation)) _playbackRequested = wasRequested;
      _logCommandFailure('playOrPause', error, stack, animeId: animeId);
      return;
    }
    if (!_current(generation)) return;
    unawaited(
      _progress.saveNow(
        animeId: state.animeId,
        videoPath: state.videoPath,
        position: state.position,
      ),
    );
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

  Future<void> seek(Duration position) {
    _overlay.clearScrubPosition();
    showUi();
    _cancelCompletionCountdown();
    return _performSeek(position, optimistic: true);
  }

  Future<void> _performSeek(
    Duration target, {
    required bool optimistic,
    int? relativeDelta,
  }) async {
    final generation = _loadGeneration;
    final animeId = state.animeId;
    final previous = state.position;
    final request = ++_seekRequest;
    if (optimistic) {
      state = state.copyWith(
        playback: state.playback.copyWith(position: target),
      );
    }
    try {
      await _engine.seek(target);
      if (!mounted) return;
      if (relativeDelta != null && _current(generation)) {
        AppLog.debug(
          'Relative seek applied.',
          event: 'player.seek.relative',
          source: 'player_provider',
          data: {
            'deltaSeconds': relativeDelta,
            'positionSeconds': target.inSeconds,
          },
        );
      }
    } catch (error, stack) {
      if (!mounted) return;
      if (optimistic && request == _seekRequest && _current(generation)) {
        state = state.copyWith(
          playback: state.playback.copyWith(position: previous),
        );
      }
      _logCommandFailure('seek', error, stack, animeId: animeId);
    }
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
      AppLog.warning(
        'Failed to flush player progress.',
        event: 'player.progress.flush.failed',
        source: 'player_provider',
        data: {
          'operation': 'persistProgress',
          'stage': 'position',
          'reason': _failureName(error),
          'animeId': state.animeId,
        },
        error: error,
        stackTrace: stack,
      );
    }
  }

  Future<void> retryPendingProgress() async {
    await _progress.retryPending();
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
    unawaited(
      _selectTrack(
        _audioChoice,
        track,
        state.audioTracks.indexOf(track),
        _engine.setAudioTrack,
      ),
    );
  }

  void setSubtitleTrack(PlaybackSubtitleTrack track) {
    unawaited(
      _selectTrack(
        _subtitleChoice,
        track,
        state.subtitleTracks.indexOf(track),
        _engine.setSubtitleTrack,
      ),
    );
  }

  Future<void> _selectTrack<T extends PlaybackTrack>(
    _TrackChoice<T> choice,
    T track,
    int index,
    Future<void> Function(T) apply,
  ) async {
    if (!mounted) return;
    final animeId = state.animeId;
    if (animeId == null || state.isLoading || state.errorCode != null) return;
    final kind = track.kind.name;
    final generation = _loadGeneration;
    final request = ++choice.revision;
    choice.manual = true;
    choice.requested = track;
    final requests = choice.manualRequests;
    requests[request] = (
      track: track,
      index: index,
      done: false,
      before: choice.known,
    );
    try {
      if (!await _applyChoice(choice, track, apply, generation, request)) {
        return;
      }
      if (!_current(generation) || !requests.containsKey(request)) return;
    } catch (error, stack) {
      if (!_current(generation) || requests.remove(request) == null) return;
      _logCommandFailure(
        kind == 'audio' ? 'setAudioTrack' : 'setSubtitleTrack',
        error,
        stack,
      );
      AppLog.warning(
        'Failed to select track.',
        event: 'player.track.preference.save.failed',
        source: 'player_provider',
        data: {
          'animeId': animeId,
          'kind': kind,
          'trackIndex': index,
          'reason': _failureName(error),
        },
        error: error,
        stackTrace: stack,
      );
    }
    if (requests.isEmpty) {
      choice.manual = false;
      choice.requested = null;
      return;
    }
    final latest = requests.values.last;
    choice.requested = latest.track;
    if (!latest.done) return;
    requests.clear();
    final before = latest.before;
    if (before != latest.track) {
      _lastManualTrackChange =
          before == null ||
              latest.track.source == PlaybackTrackSource.uri ||
              latest.track.source == PlaybackTrackSource.data
          ? null
          : (before: before, after: latest.track);
    }
    await _saveManualTrack(animeId, latest.track, latest.index);
  }

  Future<void> _saveManualTrack(
    int animeId,
    PlaybackTrack track,
    int index,
  ) async {
    final kind = track.kind.name;
    if (track is PlaybackAudioTrack) _restoreSubtitles(animeId);
    try {
      final saved = await AnimeTrackPreferences(_prefs)
          .saveTrack(animeId, track, index);
      if (!saved) {
        AppLog.warning(
          'Track preference was not persisted.',
          event: 'player.track.preference.not.persisted',
          source: 'player_provider',
          data: {'animeId': animeId, 'kind': kind, 'trackIndex': index},
        );
      }
    } catch (error, stack) {
      AppLog.warning(
        'Failed to save track preference.',
        event: 'player.track.preference.save.failed',
        source: 'player_provider',
        data: {
          'animeId': animeId,
          'kind': kind,
          'trackIndex': index,
          'reason': _failureName(error),
        },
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
      unawaited(_restoreAfterPiP());
    }

    final repository = _repository;
    final engine = _engine;
    final queue = _loadQueue;
    final uncertain = _engineUncertain;
    final progressWork = _pendingProgressWork;
    final previousCleanup =
        _pendingCleanups[repository] ?? Future<void>.value();
    late final Future<void> cleanup;
    cleanup = previousCleanup
        .then((_) async {
          if (finalId != null && finalPath != null) {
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
                data: {
                  'operation': 'persistProgress',
                  'stage': 'position',
                  'reason': _failureName(error),
                  'animeId': finalId,
                },
                error: error,
                stackTrace: stack,
              );
            }
          }
          await progressWork;
          try {
            await queue;
            final disposal = engine.dispose();
            await (uncertain
                ? disposal.timeout(const Duration(seconds: 2))
                : disposal);
          } catch (error, stack) {
            AppLog.error(
              'Failed to dispose playback engine.',
              event: 'player.engine.dispose.failed',
              source: 'player_provider',
              data: {
                'operation': 'dispose',
                'stage': 'teardown',
                'reason': _failureName(error),
              },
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
            data: {'operation': 'cleanup', 'reason': _failureName(error)},
            error: error,
            stackTrace: stack,
          );
        })
        .whenComplete(() {
          if (identical(_pendingCleanups[repository], cleanup)) {
            _pendingCleanups.remove(repository);
          }
        });
    _pendingCleanups[repository] = cleanup;
    unawaited(cleanup);
  }

  Future<void> _restoreAfterPiP() async {
    try {
      await _desktopWindow.restoreAfterPiP();
    } catch (error, stack) {
      if (!mounted) return;
      _logCommandFailure('restorePiP', error, stack, stage: 'teardown');
    }
  }

  Future<void> setPlaybackSpeed(double speed) async {
    final generation = _loadGeneration;
    final animeId = state.animeId;
    final previous = state.playbackSpeed;
    final request = ++_speedRequest;
    state = state.copyWith(
      playback: state.playback.copyWith(playbackSpeed: speed),
    );
    showUi();
    try {
      await _engine.setRate(speed);
      if (!mounted) return;
      if (request == _speedRequest && _current(generation)) {
        AppLog.info(
          'Playback speed changed.',
          event: 'player.speed.changed',
          source: 'player_provider',
          data: {'speed': speed},
        );
      }
    } catch (error, stack) {
      if (!mounted) return;
      if (request == _speedRequest && _current(generation)) {
        state = state.copyWith(
          playback: state.playback.copyWith(playbackSpeed: previous),
        );
      }
      _logCommandFailure('setRate', error, stack, animeId: animeId);
    }
  }

  Future<void> seekRelative(int seconds) {
    int newSeconds = state.position.inSeconds + seconds;
    if (newSeconds < 0) newSeconds = 0;
    if (state.duration.inSeconds > 0 && newSeconds > state.duration.inSeconds) {
      newSeconds = state.duration.inSeconds;
    }
    showUi();
    _cancelCompletionCountdown();
    return _performSeek(
      Duration(seconds: newSeconds),
      optimistic: true,
      relativeDelta: seconds,
    );
  }

  Future<void> toggleFullscreen() async {
    showUi();
    if (!_desktopWindow.isDesktop) return;
    try {
      await _desktopWindow.toggleFullscreen();
    } catch (error, stack) {
      if (!mounted) return;
      _logCommandFailure('toggleFullscreen', error, stack);
    }
  }

  /// Exits native fullscreen if it is active; returns whether it was closed.
  Future<bool> exitFullScreenIfActive() async {
    if (!_desktopWindow.isDesktop) return false;
    try {
      return await _desktopWindow.exitFullScreenIfActive();
    } catch (error, stack) {
      if (!mounted) return false;
      _logCommandFailure('exitFullscreen', error, stack);
      return false;
    }
  }

  void toggleSideBar() {
    _overlay.toggleSidebar();
  }

  Future<void> togglePiP() async {
    showUi();
    if (!_desktopWindow.isDesktop) return;
    final previous = state.isPiP;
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
      if (mounted) {
        state = state.copyWith(ui: state.ui.copyWith(isPiP: previous));
      }
      AppLog.error(
        'Failed to toggle picture-in-picture mode.',
        event: 'player.pip.toggle.failed',
        source: 'player_provider',
        data: {
          'operation': 'togglePiP',
          'stage': 'window',
          'reason': _failureName(error),
        },
        error: error,
        stackTrace: stack,
      );
    }
  }
}

class _LoadCancelled implements Exception {
  const _LoadCancelled();
}
