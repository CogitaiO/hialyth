import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/logger.dart';
import '../../core/operation.dart';
import 'playback_backend.dart';
import 'playback_types.dart';
import 'playback_video.dart';

void _logPlaybackPropertyFailure(
  String operation,
  String stage,
  Object error,
  StackTrace stack,
) {
  final reason = error is PlaybackException
      ? error.failure.name
      : failureReason(error).name;
  AppLog.warning(
    'Playback property update failed.',
    event: 'player.operation.failed',
    source: 'playback_engine',
    data: {
      ...OperationAttempt(operation).fields,
      'stage': stage,
      'reason': reason,
    },
    error: error,
    stackTrace: stack,
  );
}

void _runPlatformFuture(
  String operation,
  Future<void> future, {
  String stage = 'command',
}) {
  unawaited(
    future.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {
        _logPlaybackPropertyFailure(operation, stage, error, stack);
      },
    ),
  );
}

/// media_kit implementation of [PlaybackBackend].
///
/// This is the only production file besides `main.dart` that imports the
/// playback engine or video packages. Everything else talks to Hialyth-owned
/// types and named playback operations.
class PlaybackEngine implements PlaybackBackend {
  PlaybackEngine({Player? player, this.videoOutputFactory})
    : _player = player ?? Player() {
    _tracksSubscription = _player.stream.tracks.listen((tracks) {
      if (!_tracksController.isClosed) {
        _tracksController.add(_mapTracks(tracks));
      }
    });
  }

  final Player _player;
  final PlaybackVideoOutputFactory? videoOutputFactory;
  final _tracksController = StreamController<PlaybackTracks>.broadcast();
  StreamSubscription<Tracks>? _tracksSubscription;
  Timer? _initialTracksTimer;

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration> get durationStream => _player.stream.duration
      .where((duration) => duration > Duration.zero)
      .asyncMap((_) => currentDuration)
      .where((duration) => duration > Duration.zero);

  @override
  Future<Duration> get currentDuration async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return _player.state.duration;

    // Native open stops the previous file before selecting the next one.
    // Read the current file from mpv; queued Dart duration events only wake us.
    final seconds = double.tryParse(await platform.getProperty('duration'));
    if (seconds == null || !seconds.isFinite || seconds <= 0) {
      return Duration.zero;
    }
    return Duration(
      microseconds: (seconds * Duration.microsecondsPerSecond).round(),
    );
  }

  @override
  Stream<bool> get playingStream => _player.stream.playing;

  @override
  Stream<double> get volumeStream => _player.stream.volume;

  @override
  Stream<PlaybackTracks> get tracksStream => _tracksController.stream;

  @override
  Stream<PlaybackTrackSelection> get trackStream =>
      _player.stream.track.map(_mapTrackSelection);

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  Stream<PlaybackLogEvent> get logStream => _player.stream.log.map(
    (event) => PlaybackLogEvent(
      prefix: event.prefix,
      level: _mapLogLevel(event.level),
      text: event.text,
    ),
  );

  @override
  Stream<List<String>> get subtitleStream => _player.stream.subtitle;

  @override
  List<String> get currentSubtitleLines => _player.state.subtitle;

  @override
  void initialize({
    required double volume,
    required String audioLanguages,
    required String subtitleLanguages,
  }) {
    _runPlatformFuture('initialize', _player.setVolume(volume));
    _setMpvProperty('sub-ass', 'yes', 'initialize');
    _setMpvProperty('sub-ass-override', 'scale', 'initialize');
    _setMpvProperty('sub-pos', '90', 'initialize');
    _setMpvProperty('alang', audioLanguages, 'initialize');
    _setMpvProperty('slang', subtitleLanguages, 'initialize');
    _setMpvProperty('cache', 'yes', 'initialize');
    _setMpvProperty('cache-on-disk', 'no', 'initialize');
    _setMpvProperty('demuxer-max-bytes', '150M', 'initialize');
  }

  @override
  void configureLanguages({
    required String audioLanguage,
    required String subtitleLanguage,
  }) {
    _setMpvProperty('alang', audioLanguage, 'configureLanguages');
    _setMpvProperty('slang', subtitleLanguage, 'configureLanguages');
  }

  @override
  void resetTrackSelection() {
    // Do not let mpv carry another title's explicit track IDs into this file.
    _setMpvProperty('aid', 'auto', 'resetTrackSelection');
    _setMpvProperty('sid', 'auto', 'resetTrackSelection');
  }

  @override
  void configureExternalMedia({
    required List<String> audioDirectories,
    required List<String> subtitleDirectories,
    String? fontsDirectory,
  }) {
    final separator = Platform.isWindows ? ';' : ':';
    _setMpvProperty('sub-auto', 'fuzzy', 'configureExternalMedia');
    _setMpvProperty('audio-file-auto', 'fuzzy', 'configureExternalMedia');
    _setMpvProperty(
      'audio-file-paths',
      audioDirectories.join(separator),
      'configureExternalMedia',
    );
    _setMpvProperty(
      'sub-file-paths',
      subtitleDirectories.join(separator),
      'configureExternalMedia',
    );
    _setMpvProperty(
      'sub-fonts-dir',
      fontsDirectory ?? '',
      'configureExternalMedia',
    );
  }

  @override
  void setSubtitlesPosition({required bool controlsVisible}) {
    _setMpvProperty(
      'sub-pos',
      controlsVisible ? '88' : '100',
      'setSubtitlesPosition',
    );
  }

  @override
  PlaybackVideoOutput createVideoOutput(PlaybackVideoConfig config) {
    final factory = videoOutputFactory;
    if (factory != null) return factory(config);
    return MediaKitVideoOutput(_player, config);
  }

  @override
  Future<void> open(String path) async {
    try {
      await _player.open(Media(path), play: false);
      final tracks = _mapTracks(_player.state.tracks);
      _initialTracksTimer?.cancel();
      _initialTracksTimer = Timer(Duration.zero, () {
        _initialTracksTimer = null;
        if (!_tracksController.isClosed) {
          _tracksController.add(tracks);
        }
      });
    } catch (error, stack) {
      Error.throwWithStackTrace(
        PlaybackException(
          PlaybackFailure.open,
          'Unable to open playback source',
          cause: error,
        ),
        stack,
      );
    }
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> playOrPause() => _player.playOrPause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> setRate(double rate) => _player.setRate(rate);

  @override
  Future<void> setAudioTrack(PlaybackAudioTrack track) =>
      _player.setAudioTrack(_resolveAudioTrack(track));

  @override
  Future<void> setSubtitleTrack(PlaybackSubtitleTrack track) =>
      _player.setSubtitleTrack(_resolveSubtitleTrack(track));

  @override
  Future<Duration?> waitForDuration({Future<void>? cancelled}) async {
    final ready = Completer<Duration>();
    void fail(Object error, StackTrace stack) {
      if (!ready.isCompleted) ready.completeError(error, stack);
    }

    // Subscribe before taking the snapshot so a concurrent update is seen.
    final subscription = durationStream.listen(
      (duration) {
        if (!ready.isCompleted) ready.complete(duration);
      },
      onError: fail,
      onDone: () =>
          fail(StateError('Duration stream closed'), StackTrace.current),
    );
    try {
      return await Future.any<Duration?>([
        currentDuration.then<Duration>(
          (duration) => duration > Duration.zero ? duration : ready.future,
        ),
        ready.future,
        if (cancelled != null) cancelled.then((_) => null),
      ]).timeout(const Duration(seconds: 5));
    } on TimeoutException catch (error, stack) {
      Error.throwWithStackTrace(
        PlaybackException(
          PlaybackFailure.timeout,
          'Timed out waiting for media duration',
          cause: error,
        ),
        stack,
      );
    } finally {
      unawaited(subscription.cancel());
    }
  }

  @override
  Future<void> dispose() async {
    _initialTracksTimer?.cancel();
    _initialTracksTimer = null;
    await _tracksSubscription?.cancel();
    _tracksSubscription = null;
    if (!_tracksController.isClosed) await _tracksController.close();
    await _player.dispose();
  }

  void _setMpvProperty(String key, String value, String operation) {
    final platform = _player.platform;
    if (platform == null) return;
    try {
      final result = (platform as dynamic).setProperty(key, value);
      if (result is Future) {
        _runPlatformFuture(
          operation,
          result.then<void>((_) {}),
          stage: 'property',
        );
      }
    } catch (error, stack) {
      _logPlaybackPropertyFailure(operation, 'property', error, stack);
    }
  }

  AudioTrack _resolveAudioTrack(PlaybackAudioTrack track) {
    if (track.isAuto) return AudioTrack.auto();
    if (track.isOff) return AudioTrack.no();
    for (final current in _player.state.tracks.audio) {
      if (current.id == track.id && _mapAudioSource(current) == track.source) {
        return current;
      }
    }
    return AudioTrack(
      track.id,
      track.title,
      track.language,
      uri: track.source == PlaybackTrackSource.uri,
    );
  }

  SubtitleTrack _resolveSubtitleTrack(PlaybackSubtitleTrack track) {
    if (track.isAuto) return SubtitleTrack.auto();
    if (track.isOff) return SubtitleTrack.no();
    for (final current in _player.state.tracks.subtitle) {
      if (current.id == track.id &&
          _mapSubtitleSource(current) == track.source) {
        return current;
      }
    }
    return SubtitleTrack(
      track.id,
      track.title,
      track.language,
      uri: track.source == PlaybackTrackSource.uri,
      data: track.source == PlaybackTrackSource.data,
    );
  }

  PlaybackTracks _mapTracks(Tracks tracks) => PlaybackTracks(
    audio: [for (final track in tracks.audio) _mapAudioTrack(track)],
    subtitle: [for (final track in tracks.subtitle) _mapSubtitleTrack(track)],
  );

  PlaybackTrackSelection _mapTrackSelection(Track track) =>
      PlaybackTrackSelection(
        audio: _mapAudioTrack(track.audio),
        subtitle: _mapSubtitleTrack(track.subtitle),
      );

  PlaybackAudioTrack _mapAudioTrack(AudioTrack track) => PlaybackAudioTrack(
    track.id,
    track.title,
    track.language,
    source: _mapAudioSource(track),
  );

  PlaybackSubtitleTrack _mapSubtitleTrack(SubtitleTrack track) =>
      PlaybackSubtitleTrack(
        track.id,
        track.title,
        track.language,
        source: _mapSubtitleSource(track),
      );

  PlaybackTrackSource _mapAudioSource(AudioTrack track) =>
      track.uri ? PlaybackTrackSource.uri : PlaybackTrackSource.embedded;

  PlaybackTrackSource _mapSubtitleSource(SubtitleTrack track) => track.data
      ? PlaybackTrackSource.data
      : track.uri
      ? PlaybackTrackSource.uri
      : PlaybackTrackSource.embedded;

  PlaybackLogLevel _mapLogLevel(String level) => switch (level) {
    'fatal' => PlaybackLogLevel.fatal,
    'error' => PlaybackLogLevel.error,
    'warn' || 'warning' => PlaybackLogLevel.warning,
    'info' => PlaybackLogLevel.info,
    _ => PlaybackLogLevel.verbose,
  };
}

typedef PlaybackVideoOutputFactory = PlaybackVideoOutput Function(
  PlaybackVideoConfig config,
);

/// media_kit_video implementation of the Hialyth video output contract.
///
/// The video controller is created and owned here, not by the screen or
/// session. Native controller release follows the player disposal owned by
/// [PlaybackBackend.dispose]; this wrapper only guards against use after
/// disposal.
class MediaKitVideoOutput implements PlaybackVideoOutput {
  MediaKitVideoOutput(Player player, PlaybackVideoConfig config)
    : _player = player {
    _controller = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        hwdec: config.hardwareDecoderProfile,
        enableHardwareAcceleration: config.hardwareAccelerationEnabled,
      ),
    );
    final platform = _player.platform;
    if (platform != null) {
      try {
        final result = (platform as dynamic).setProperty(
          'hwdec',
          config.hardwareDecoderProfile,
        );
        if (result is Future) {
          _runPlatformFuture(
            'createVideoOutput',
            result.then<void>((_) {}),
            stage: 'property',
          );
        }
      } catch (error, stack) {
        _logPlaybackPropertyFailure(
          'createVideoOutput',
          'property',
          error,
          stack,
        );
      }
    }
  }

  final Player _player;
  late final VideoController _controller;
  bool _disposed = false;

  @override
  Widget buildView({Key? key}) {
    if (_disposed) return SizedBox.expand(key: key);
    return Video(
      key: key,
      controller: _controller,
      controls: NoVideoControls,
      fit: BoxFit.contain,
      subtitleViewConfiguration: const SubtitleViewConfiguration(
        visible: false,
      ),
    );
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
  }
}
