import 'dart:async';

import 'playback_types.dart';

/// Event handlers invoked by [PlayerLifecycle].
class PlayerLifecycleHandlers {
  const PlayerLifecycleHandlers({
    required this.onPosition,
    required this.onDuration,
    required this.onPlaying,
    required this.onVolume,
    required this.onTracks,
    required this.onTrack,
    required this.onCompleted,
    required this.onLog,
  });

  final void Function(Duration position) onPosition;
  final void Function(Duration duration) onDuration;
  final void Function(bool playing) onPlaying;
  final void Function(double volume) onVolume;
  final void Function(PlaybackTracks tracks) onTracks;
  final void Function(PlaybackTrackSelection track) onTrack;
  final void Function(bool completed) onCompleted;
  final void Function(PlaybackLogEvent event) onLog;
}

/// Owns the player's stream subscriptions, timers and load lock.
///
/// The notifier remains responsible for turning the events into state; this
/// class makes sure none of those resources outlive the player session.
class PlayerLifecycle {
  PlayerLifecycle({
    required this._positionStream,
    required this._durationStream,
    required this._playingStream,
    required this._volumeStream,
    required this._tracksStream,
    required this._trackStream,
    required this._completedStream,
    required this._logStream,
    required this.handlers,
  });

  final Stream<Duration> _positionStream;
  final Stream<Duration> _durationStream;
  final Stream<bool> _playingStream;
  final Stream<double> _volumeStream;
  final Stream<PlaybackTracks> _tracksStream;
  final Stream<PlaybackTrackSelection> _trackStream;
  final Stream<bool> _completedStream;
  final Stream<PlaybackLogEvent> _logStream;

  final PlayerLifecycleHandlers handlers;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  Timer? _uiHideTimer;
  Timer? _nextEpisodeTimer;
  bool _loading = false;
  bool _started = false;
  bool _disposed = false;

  bool get isLoading => _loading;

  void start() {
    if (_started || _disposed) return;
    _started = true;

    _subscriptions.add(_positionStream.listen(handlers.onPosition));
    _subscriptions.add(_durationStream.listen(handlers.onDuration));
    _subscriptions.add(_playingStream.listen(handlers.onPlaying));
    _subscriptions.add(_volumeStream.listen(handlers.onVolume));
    _subscriptions.add(_tracksStream.listen(handlers.onTracks));
    _subscriptions.add(_trackStream.listen(handlers.onTrack));
    _subscriptions.add(_completedStream.listen(handlers.onCompleted));
    _subscriptions.add(_logStream.listen(handlers.onLog));
  }

  /// Returns false when another load is already in progress.
  bool beginLoading() {
    if (_loading || _disposed) return false;
    _loading = true;
    return true;
  }

  void endLoading() {
    _loading = false;
  }

  void scheduleUiHide(Duration delay, void Function() onHide) {
    _uiHideTimer?.cancel();
    if (_disposed) return;
    _uiHideTimer = Timer(delay, onHide);
  }

  void cancelUiHide() {
    _uiHideTimer?.cancel();
    _uiHideTimer = null;
  }

  void scheduleNextEpisode(Duration delay, void Function() onNext) {
    _nextEpisodeTimer?.cancel();
    if (_disposed) return;
    _nextEpisodeTimer = Timer(delay, onNext);
  }

  void cancelNextEpisode() {
    _nextEpisodeTimer?.cancel();
    _nextEpisodeTimer = null;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cancelUiHide();
    cancelNextEpisode();

    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _loading = false;
  }
}
