import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/logger.dart';
import '../../core/operation.dart';
import '../../data/services/document_access.dart';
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
  PlaybackEngine({
    Player? player,
    this.videoOutputFactory,
    bool? isAndroid,
    Future<({int id, int fd})> Function(
      String uri, {
      Future<void>? cancellation,
    })?
    openDocument,
    Future<void> Function(int id)? closeDocument,
  }) : _player = player ?? Player(),
       _isAndroid = isAndroid ?? Platform.isAndroid,
       _openDocument = openDocument ?? DocumentAccess.openTrack,
       _closeDocument = closeDocument ?? DocumentAccess.closeTrack {
    _tracksSubscription = _player.stream.tracks.listen((tracks) {
      if (!_tracksController.isClosed && !_attaching) {
        _tracksController.add(_mapTracks(tracks));
      }
    });
    _trackSubscription = _player.stream.track.listen((track) {
      if (!_trackController.isClosed && !_attaching) {
        _trackController.add(_mapTrackSelection(track));
      }
    });
  }

  final Player _player;
  final PlaybackVideoOutputFactory? videoOutputFactory;
  final bool _isAndroid;
  final Future<({int id, int fd})> Function(
    String uri, {
    Future<void>? cancellation,
  })
  _openDocument;
  final Future<void> Function(int id) _closeDocument;
  final _tracksController = StreamController<PlaybackTracks>.broadcast();
  final _trackController = StreamController<PlaybackTrackSelection>.broadcast();
  StreamSubscription<Tracks>? _tracksSubscription;
  StreamSubscription<Track>? _trackSubscription;
  Timer? _initialTracksTimer;
  final _attached = <(bool, String), PlaybackExternalTrack>{};
  final _discarded = <(bool, String)>{};
  final _descriptors = <int>[];
  bool get _attaching => _attachAbort != null;
  bool _manualDiscovery = false;
  int _session = 0;
  Completer<void>? _attachAbort;
  Future<void>? _attachmentTask;
  Future<void>? _stopping;
  String? _fontsDirectory;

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
  Stream<PlaybackTrackSelection> get trackStream => _trackController.stream;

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
  void configureExternalMedia({String? fontsDirectory}) {
    _fontsDirectory = fontsDirectory;
  }

  Future<void> _configureDiscovery() async {
    _manualDiscovery = false;
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty('sub-auto', 'no');
      await platform.setProperty('audio-file-auto', 'no');
      _manualDiscovery = true;
      await platform.setProperty('sub-fonts-dir', _fontsDirectory ?? '');
    } catch (error, stack) {
      _logPlaybackPropertyFailure(
        'configureExternalMedia',
        'property',
        error,
        stack,
      );
    }
  }

  Future<void> _closeDescriptors([List<int>? subset]) async {
    final ids = subset ?? _descriptors.toList();
    if (subset == null) _descriptors.clear();
    if (ids.isEmpty) return;
    await Future.wait(ids.map(_closeDocument));
  }

  Future<void> _stopAfterAttachment() async {
    await _attachmentTask;
    try {
      await _player.stop();
    } catch (error, stack) {
      // On a failed stop, retain borrowed descriptors until open or dispose.
      _logPlaybackPropertyFailure(
        'configureExternalMedia',
        'teardown',
        error,
        stack,
      );
      return;
    }
    await _closeDescriptors();
  }

  Future<void> _drainAttachments() async {
    final abort = _attachAbort;
    if (abort != null && !abort.isCompleted) abort.complete();
    await _attachmentTask;
    await _stopping;
    _stopping = null;
    _discarded.clear();
    _attached.clear();
  }

  @override
  Future<void> attachExternalTracks(
    List<PlaybackExternalTrack> tracks, {
    required Future<void> cancelled,
  }) async {
    final platform = _player.platform;
    if (!_manualDiscovery || platform is! NativePlayer || _attaching) return;
    final session = _session;
    final abort = _attachAbort = Completer<void>();
    var confirmed = _player.state.tracks;
    var confirmedSelection = _player.state.track;
    final budget = Timer(const Duration(seconds: 4), () {
      if (abort.isCompleted) return;
      abort.complete();
      if (session == _session) {
        _trackController.add(_mapTrackSelection(confirmedSelection));
        _tracksController.add(_mapTracks(confirmed));
      }
    });
    _initialTracksTimer?.cancel();

    Future<void> run() async {
      final seen = <String>{};
      try {
        for (final track in tracks) {
          if (session != _session || abort.isCompleted) {
            break;
          }
          if (!seen.add(track.location)) continue;
          try {
            await _attach(platform, session, abort, track);
            confirmed = _player.state.tracks;
            confirmedSelection = _player.state.track;
          } catch (_) {
            // A missing/unreadable optional file must not discard other tracks.
          }
        }
      } finally {
        budget.cancel();
        _attachAbort = null;
        if (session == _session) {
          _trackController.add(_mapTrackSelection(_player.state.track));
          _tracksController.add(_mapTracks(_player.state.tracks));
        }
      }
    }

    unawaited(
      cancelled.then((_) {
        if (_session == session) {
          ++_session;
          if (!abort.isCompleted) abort.complete();
          _stopping = _stopAfterAttachment();
        }
      }),
    );
    // Only the caller races the deadline. The session owns the entire native
    // operation, including rollback, until it is safe to reuse the player.
    final task = _attachmentTask = run().whenComplete(() {
      _attachmentTask = null;
    });
    await Future.any([task, abort.future]);
    if (session == _session && abort.isCompleted) {
      throw TimeoutException('External track attachment timed out');
    }
  }

  Future<void> _attach(
    NativePlayer platform,
    int session,
    Completer<void> abort,
    PlaybackExternalTrack track,
  ) async {
    Future<int> count() async =>
        int.parse(await platform.getProperty('track-list/count'));
    final before = await count();
    if (session != _session || abort.isCompleted) return;
    int? leaseId;
    var location = track.location;
    if (_isAndroid && DocumentAccess.isDocumentUri(location)) {
      final lease = await _openDocument(location, cancellation: abort.future);
      leaseId = lease.id;
      if (session != _session || abort.isCompleted) {
        await _closeDocument(leaseId);
        return;
      }
      location = 'fd://${lease.fd}';
    }
    var keepLease = false;
    final type = track.audio ? 'audio' : 'sub';
    try {
      await platform.command([
        '$type-add',
        location,
        'auto',
        track.title,
        ?track.language,
      ]);
      // If inspection itself fails, mpv may still own a live track. Only a
      // confirmed absence or successful rollback permits an early close.
      keepLease = true;
      // Command completion alone does not guarantee a track was added. mpv
      // assigns independent numeric IDs to audio and subtitles. Verify the
      // external filename too, including for files with identical basenames.
      final after = await count();
      if (after == before) keepLease = false;
      final added = <String>[];
      for (var i = before; i < after; i++) {
        final prefix = 'track-list/$i';
        if (await platform.getProperty('$prefix/type') != type ||
            await platform.getProperty('$prefix/external-filename') !=
                location) {
          continue;
        }
        final id = await platform.getProperty('$prefix/id');
        if (int.tryParse(id) != null) {
          added.add(id);
        }
      }
      final stale = session != _session || abort.isCompleted;
      if (!stale && added.isNotEmpty) {
        for (final id in added) {
          _attached[(track.audio, id)] = track;
        }
      } else if (added.isNotEmpty) {
        var rollbackFailed = false;
        for (final id in added) {
          _discarded.add((track.audio, id));
          try {
            await platform.command(['$type-remove', id]);
          } catch (_) {
            rollbackFailed = true;
            // Best-effort rollback; teardown/open also stops the player.
          }
        }
        keepLease = rollbackFailed;
      }
    } finally {
      if (leaseId != null) {
        if (keepLease) {
          _descriptors.add(leaseId);
        } else {
          await _closeDocument(leaseId);
        }
      }
    }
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
    final session = ++_session;
    _initialTracksTimer?.cancel();
    await _drainAttachments();
    if (session != _session) return;
    final previousDescriptors = _descriptors.toList();
    _descriptors.clear();

    ({int id, int fd})? videoLease;
    try {
      var mediaPath = path;
      if (_isAndroid && DocumentAccess.isDocumentUri(path)) {
        try {
          final lease = await _openDocument(path);
          if (session != _session) {
            await _closeDocument(lease.id);
            return;
          }
          videoLease = lease;
          mediaPath = 'fd://${lease.fd}';
        } on PlatformException catch (error) {
          if (error.code != 'unsupported') rethrow;
        }
      }
      await _configureDiscovery();
      await _player.open(Media(mediaPath), play: false);
      if (videoLease != null) {
        if (session == _session) {
          _descriptors.add(videoLease.id);
        } else {
          await _closeDocument(videoLease.id);
        }
      }
      if (session != _session) return;
      _initialTracksTimer = Timer(Duration.zero, () {
        _initialTracksTimer = null;
        if (!_trackController.isClosed && !_attaching) {
          _trackController.add(_mapTrackSelection(_player.state.track));
        }
        if (!_tracksController.isClosed && !_attaching) {
          _tracksController.add(_mapTracks(_player.state.tracks));
        }
      });
    } catch (error, stack) {
      if (previousDescriptors.isNotEmpty || videoLease != null) {
        try {
          await _player.stop();
        } catch (_) {
          _descriptors.addAll(previousDescriptors);
          previousDescriptors.clear();
          if (videoLease != null) _descriptors.add(videoLease.id);
          videoLease = null;
        }
      }
      if (videoLease != null) {
        await _closeDocument(videoLease.id);
      }
      Error.throwWithStackTrace(
        PlaybackException(
          PlaybackFailure.open,
          'Unable to open playback source',
          cause: error,
        ),
        stack,
      );
    } finally {
      if (previousDescriptors.isNotEmpty) {
        await _closeDescriptors(previousDescriptors);
      }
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
    ++_session;
    _initialTracksTimer?.cancel();
    _initialTracksTimer = null;
    await _drainAttachments();
    await _tracksSubscription?.cancel();
    _tracksSubscription = null;
    await _trackSubscription?.cancel();
    _trackSubscription = null;
    if (!_tracksController.isClosed) await _tracksController.close();
    if (!_trackController.isClosed) await _trackController.close();
    try {
      await _player.dispose();
    } finally {
      await _closeDescriptors();
    }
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
    audio: [
      for (final track in tracks.audio)
        if (!_discarded.contains((true, track.id))) _mapAudioTrack(track),
    ],
    subtitle: [
      for (final track in tracks.subtitle)
        if (!_discarded.contains((false, track.id))) _mapSubtitleTrack(track),
    ],
  );

  PlaybackTrackSelection _mapTrackSelection(Track track) =>
      PlaybackTrackSelection(
        audio: _discarded.contains((true, track.audio.id))
            ? const PlaybackAudioTrack.auto()
            : _mapAudioTrack(track.audio),
        subtitle: _discarded.contains((false, track.subtitle.id))
            ? const PlaybackSubtitleTrack.auto()
            : _mapSubtitleTrack(track.subtitle),
      );

  PlaybackAudioTrack _mapAudioTrack(AudioTrack track) => PlaybackAudioTrack(
    track.id,
    track.title,
    track.language,
    source: _mapAudioSource(track),
    label: _attached[(true, track.id)]?.label,
    isDefault: track.isDefault == true,
    codec: track.codec,
  );

  PlaybackSubtitleTrack _mapSubtitleTrack(SubtitleTrack track) =>
      PlaybackSubtitleTrack(
        track.id,
        track.title,
        track.language,
        source: _mapSubtitleSource(track),
        label: _attached[(false, track.id)]?.label,
        isDefault: track.isDefault == true,
        codec: track.codec,
      );

  PlaybackTrackSource _mapAudioSource(AudioTrack track) => track.uri
      ? PlaybackTrackSource.uri
      : _attached.containsKey((true, track.id))
      ? PlaybackTrackSource.attached
      : PlaybackTrackSource.embedded;

  PlaybackTrackSource _mapSubtitleSource(SubtitleTrack track) => track.data
      ? PlaybackTrackSource.data
      : track.uri
      ? PlaybackTrackSource.uri
      : _attached.containsKey((false, track.id))
      ? PlaybackTrackSource.attached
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
