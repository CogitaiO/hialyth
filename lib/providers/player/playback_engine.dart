import 'dart:async';

import 'package:media_kit/media_kit.dart';

abstract interface class PlaybackBackend {
  Player get player;
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Future<Duration> get currentDuration;
  Stream<bool> get playingStream;
  Stream<double> get volumeStream;
  Stream<Tracks> get tracksStream;
  Stream<Track> get trackStream;
  Stream<bool> get completedStream;
  Stream<PlayerLog> get logStream;
  void initialize({
    required double volume,
    required String audioLanguages,
    required String subtitleLanguages,
  });
  void setProperty(String key, String value);
  Future<void> open(String path);
  Future<void> pause();
  Future<void> play();
  Future<void> playOrPause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setRate(double rate);
  Future<void> setAudioTrack(AudioTrack track);
  Future<void> setSubtitleTrack(SubtitleTrack track);

  /// Waits for the opened file's duration; returns null only on cancellation.
  Future<Duration?> waitForDuration({Future<void>? cancelled});
  Future<void> dispose();
}

/// Thin adapter around media_kit's [Player].
///
/// Keeping this in one place means the notifier no longer talks to media_kit
/// directly for playback controls. The [player] getter is still exposed because
/// `VideoController` needs the raw player instance.
class PlaybackEngine implements PlaybackBackend {
  PlaybackEngine({Player? player}) : _player = player ?? Player();

  final Player _player;

  @override
  Player get player => _player;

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
  Stream<Tracks> get tracksStream => _player.stream.tracks;
  @override
  Stream<Track> get trackStream => _player.stream.track;
  @override
  Stream<bool> get completedStream => _player.stream.completed;
  @override
  Stream<PlayerLog> get logStream => _player.stream.log;

  @override
  void initialize({
    required double volume,
    required String audioLanguages,
    required String subtitleLanguages,
  }) {
    unawaited(_player.setVolume(volume));
    setProperty('sub-ass', 'yes');
    setProperty('sub-ass-override', 'scale');
    setProperty('sub-pos', '90');
    setProperty('alang', audioLanguages);
    setProperty('slang', subtitleLanguages);
    setProperty('cache', 'yes');
    setProperty('cache-on-disk', 'no');
    setProperty('demuxer-max-bytes', '150M');
  }

  @override
  void setProperty(String key, String value) {
    final dynamic platform = _player.platform;
    platform.setProperty(key, value);
  }

  @override
  Future<void> open(String path) => _player.open(Media(path), play: false);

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
  Future<void> setAudioTrack(AudioTrack track) => _player.setAudioTrack(track);

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) =>
      _player.setSubtitleTrack(track);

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
    } finally {
      unawaited(subscription.cancel());
    }
  }

  @override
  Future<void> dispose() => _player.dispose();
}
