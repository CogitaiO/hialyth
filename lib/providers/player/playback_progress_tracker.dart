import 'dart:async';

import '../../core/logger.dart';
import '../../core/operation.dart';
import '../../data/services/playback_progress_service.dart';
import '../../domain/anime.dart';

typedef ProgressUnsavedChanged = void Function(bool hasUnsavedProgress);

class _PendingPosition {
  _PendingPosition(this.animeId, this.videoPath, this.position);

  final int animeId;
  final String videoPath;
  Duration position;
  int version = 1;
  int attempts = 0;
  bool inFlight = false;
  bool failureLogged = false;
  OperationAttempt? lastAttempt;
}

class _PendingWatched {
  _PendingWatched(
    this.animeId,
    this.videoPath,
    this.positionSeconds,
    this.durationSeconds,
  );

  final int animeId;
  final String videoPath;
  int positionSeconds;
  int durationSeconds;
  int attempts = 0;
  bool inFlight = false;
  bool failureLogged = false;
  OperationAttempt? lastAttempt;
}

/// Stateful progress policy for one player session.
///
/// Tracks when the position should be persisted and when the current episode
/// should be marked as watched. The actual storage work is delegated to
/// [PlaybackProgressService]. Position and watched writes are independent,
/// coalesce newer positions, keep failures pending for a bounded retry and
/// only report completion after acknowledgement.
class PlaybackProgressTracker {
  PlaybackProgressTracker(
    this._service, {
    this.maxAttempts = 3,
    this.onUnsavedChanged,
  }) : assert(maxAttempts > 0);

  final PlaybackProgressService _service;
  final int maxAttempts;
  final ProgressUnsavedChanged? onUnsavedChanged;

  final Map<String, _PendingPosition> _pendingPositions = {};
  final Map<String, _PendingWatched> _pendingWatched = {};
  final Map<String, Future<void>> _positionWorkers = {};
  final Map<String, Future<void>> _watchedWorkers = {};
  final Map<String, bool> _watchedCommitted = {};
  final Map<String, bool> _restoredWatched = {};

  String? _activeVideoPath;
  int _lastCommittedSeconds = 0;
  int _lastRequestedSeconds = 0;
  bool _lastUnsaved = false;

  bool get hasPendingWrites =>
      _pendingPositions.isNotEmpty || _pendingWatched.isNotEmpty;

  int get savedSeconds => _lastCommittedSeconds;

  String _key(int animeId, String videoPath) => '$animeId\u0000$videoPath';

  bool _isWatchedCommitted(String key, String videoPath) =>
      _watchedCommitted[key] == true || _restoredWatched[videoPath] == true;

  void _notifyUnsaved() {
    final unsaved =
        _pendingPositions.values.any((pending) => pending.failureLogged) ||
        _pendingWatched.values.any((pending) => pending.failureLogged);
    if (unsaved == _lastUnsaved) return;
    _lastUnsaved = unsaved;
    onUnsavedChanged?.call(unsaved);
  }

  void _logPositionFailure(
    _PendingPosition pending,
    OperationAttempt attempt,
    Object error,
    StackTrace stack,
  ) {
    AppLog.warning(
      'Playback position was not saved.',
      event: 'player.progress.save.failed',
      source: 'playback_progress_tracker',
      data: {
        ...attempt.fields,
        'stage': 'position',
        'reason': failureReason(error).name,
        'animeId': pending.animeId,
      },
      error: error,
      stackTrace: stack,
    );
  }

  void _logWatchedFailure(
    _PendingWatched pending,
    OperationAttempt attempt,
    Object error,
    StackTrace stack,
  ) {
    AppLog.warning(
      'Playback watched state was not saved.',
      event: 'player.progress.save.failed',
      source: 'playback_progress_tracker',
      data: {
        ...attempt.fields,
        'stage': 'watched',
        'reason': failureReason(error).name,
        'animeId': pending.animeId,
      },
      error: error,
      stackTrace: stack,
    );
  }

  void _logRecovered(String stage, int animeId, OperationAttempt attempt) {
    AppLog.info(
      'Playback progress saved after a failure.',
      event: 'player.progress.save.recovered',
      source: 'playback_progress_tracker',
      data: {...attempt.fields, 'stage': stage, 'animeId': animeId},
    );
  }

  /// Restores the saved position for a newly loaded episode and resets the
  /// per-episode throttling state. Pending writes for another episode are kept
  /// so a failed previous write can still be retried.
  int restore(Anime? anime, String videoPath) {
    final savedSeconds = _service.savedSecondsFor(anime, videoPath);
    _lastCommittedSeconds = savedSeconds;
    _lastRequestedSeconds = savedSeconds;
    _activeVideoPath = videoPath;
    _restoredWatched[videoPath] =
        anime?.watchedEpisodes.contains(videoPath) ?? false;
    return savedSeconds;
  }

  /// Called for every position update from the player.
  ///
  /// Persists every 15 seconds of playback and marks the episode as watched
  /// once playback reaches 90% of its duration. A failed field stays pending
  /// and is retried by later events within [maxAttempts].
  Future<void> onPosition({
    required int? animeId,
    required String? videoPath,
    required Duration position,
    required Duration duration,
  }) async {
    if (animeId == null || videoPath == null) return;

    if (videoPath != _activeVideoPath) {
      _activeVideoPath = videoPath;
      _lastCommittedSeconds = 0;
      _lastRequestedSeconds = 0;
    }

    final key = _key(animeId, videoPath);
    final currentSeconds = position.inSeconds;
    final writes = <Future<void>>[];

    final pendingPosition = _pendingPositions[key];
    if (currentSeconds > 0) {
      if (pendingPosition == null) {
        if ((currentSeconds - _lastRequestedSeconds).abs() >= 15) {
          _lastRequestedSeconds = currentSeconds;
          _pendingPositions[key] = _PendingPosition(
            animeId,
            videoPath,
            position,
          );
          writes.add(_ensurePositionWorker(key));
        }
      } else if (pendingPosition.attempts >= maxAttempts) {
        // Keep the latest desired position for an explicit retry, but do not
        // perform unbounded automatic writes.
        if (pendingPosition.position.inSeconds != currentSeconds) {
          pendingPosition.position = position;
          pendingPosition.version++;
        }
      } else if (!pendingPosition.inFlight && pendingPosition.attempts > 0) {
        // Retry a failed write with the newest known position.
        pendingPosition.position = position;
        pendingPosition.version++;
        _lastRequestedSeconds = currentSeconds;
        writes.add(_ensurePositionWorker(key));
      } else if ((currentSeconds - _lastRequestedSeconds).abs() >= 15) {
        // Coalesce newer positions while a write is in flight.
        pendingPosition.position = position;
        pendingPosition.version++;
        _lastRequestedSeconds = currentSeconds;
        writes.add(_ensurePositionWorker(key));
      } else if (_positionWorkers.containsKey(key)) {
        // An in-flight write completes later; the throttling window still
        // applies to positions within the current 15 second interval.
      }
    }

    final shouldWatch =
        duration.inSeconds > 0 &&
        currentSeconds / duration.inSeconds >= 0.9 &&
        !_isWatchedCommitted(key, videoPath);
    final pendingWatched = _pendingWatched[key];
    if (shouldWatch && pendingWatched == null) {
      _pendingWatched[key] = _PendingWatched(
        animeId,
        videoPath,
        currentSeconds,
        duration.inSeconds,
      );
      writes.add(_ensureWatchedWorker(key));
    } else if (pendingWatched != null &&
        pendingWatched.attempts < maxAttempts) {
      // Retry the watched field independently. The flag advances only after
      // storage acknowledges the write.
      pendingWatched.positionSeconds = currentSeconds;
      pendingWatched.durationSeconds = duration.inSeconds;
      writes.add(_ensureWatchedWorker(key));
    }

    if (writes.isNotEmpty) {
      await Future.wait(writes);
    }
  }

  /// Persists the current position immediately.
  ///
  /// Used when playback is paused, toggled or flushed in the background.
  Future<void> saveNow({
    required int? animeId,
    required String? videoPath,
    required Duration position,
  }) async {
    if (animeId == null || videoPath == null) return;
    final key = _key(animeId, videoPath);
    final pending = _pendingPositions[key];
    if (pending == null) {
      _pendingPositions[key] = _PendingPosition(animeId, videoPath, position);
    } else {
      pending.position = position;
      pending.version++;
      pending.attempts = 0;
    }
    if (videoPath == _activeVideoPath) {
      _lastRequestedSeconds = position.inSeconds;
    }

    final writes = <Future<void>>[_ensurePositionWorker(key)];
    final pendingWatched = _pendingWatched[key];
    if (pendingWatched != null) {
      pendingWatched.attempts = 0;
      writes.add(_ensureWatchedWorker(key));
    }
    for (final entry in _pendingPositions.entries.toList()) {
      if (entry.key == key) continue;
      final pendingPosition = entry.value;
      if (!pendingPosition.inFlight) {
        pendingPosition.attempts = 0;
        writes.add(_ensurePositionWorker(entry.key));
      }
    }
    for (final entry in _pendingWatched.entries.toList()) {
      if (entry.key == key) continue;
      final pendingWatchedEntry = entry.value;
      if (!pendingWatchedEntry.inFlight) {
        pendingWatchedEntry.attempts = 0;
        writes.add(_ensureWatchedWorker(entry.key));
      }
    }
    await Future.wait(writes);
  }

  /// Saves the final position when switching episodes or when the player is
  /// disposed.
  ///
  /// Positions in the last five seconds are reset to zero only when the
  /// watched mark is durable. Very short positions are not written, but
  /// pending progress and watched writes are still retried.
  Future<void> finalize({
    required int? animeId,
    required String? videoPath,
    required Duration position,
    required Duration duration,
  }) async {
    if (animeId == null || videoPath == null) return;

    final key = _key(animeId, videoPath);
    final finalSeconds = position.inSeconds;
    final durationSeconds = duration.inSeconds;
    final shouldWatch =
        durationSeconds > 0 &&
        finalSeconds > 0 &&
        finalSeconds / durationSeconds >= 0.9 &&
        !_isWatchedCommitted(key, videoPath);

    var attemptedWatched = false;
    if (shouldWatch) {
      final pendingWatched = _pendingWatched.putIfAbsent(
        key,
        () =>
            _PendingWatched(animeId, videoPath, finalSeconds, durationSeconds),
      );
      pendingWatched.positionSeconds = finalSeconds;
      pendingWatched.durationSeconds = durationSeconds;
      await _flushWatchedBounded(key);
      attemptedWatched = true;
    }

    var attemptedPosition = false;
    if (finalSeconds > 5) {
      final nearEnd =
          durationSeconds > 0 && (durationSeconds - finalSeconds) < 5;
      final watchedOk = _isWatchedCommitted(key, videoPath);
      if (nearEnd && shouldWatch && !watchedOk) {
        // Never overwrite the last position with zero unless the watched mark
        // is durable; keep the last position so it can be resumed/retried.
        await _queueFinalPosition(key, animeId, videoPath, position);
        await _flushPositionBounded(key);
      } else {
        final target = nearEnd ? Duration.zero : position;
        await _queueFinalPosition(key, animeId, videoPath, target);
        await _flushPositionBounded(key);
      }
      attemptedPosition = true;
    }

    await _retryPendingOnce(
      skipPositions: attemptedPosition ? {key} : const {},
      skipWatched: attemptedWatched ? {key} : const {},
    );
    _notifyUnsaved();
  }

  /// Explicitly retries every pending write once, resetting the automatic
  /// retry budget so a user-initiated retry can succeed after storage returns.
  Future<void> retryPending() async {
    for (final pending in _pendingPositions.values) {
      pending.attempts = 0;
    }
    for (final pending in _pendingWatched.values) {
      pending.attempts = 0;
    }
    await _retryPendingOnce();
    _notifyUnsaved();
  }

  Future<void> _queueFinalPosition(
    String key,
    int animeId,
    String videoPath,
    Duration position,
  ) async {
    final existing = _pendingPositions[key];
    if (existing == null) {
      _pendingPositions[key] = _PendingPosition(animeId, videoPath, position);
    } else {
      existing.position = position;
      existing.version++;
    }
    if (videoPath == _activeVideoPath) {
      _lastRequestedSeconds = position.inSeconds;
    }
  }

  Future<void> _flushPositionBounded(String key) async {
    final pending = _pendingPositions[key];
    if (pending == null || pending.attempts >= maxAttempts) return;
    await _ensurePositionWorker(key);
  }

  Future<void> _flushWatchedBounded(String key) async {
    final pending = _pendingWatched[key];
    if (pending == null || pending.attempts >= maxAttempts) return;
    await _ensureWatchedWorker(key);
  }

  Future<void> _retryPendingOnce({
    Set<String> skipPositions = const {},
    Set<String> skipWatched = const {},
  }) async {
    for (final key in _pendingPositions.keys.toList()) {
      if (skipPositions.contains(key)) continue;
      await _flushPositionBounded(key);
    }
    for (final key in _pendingWatched.keys.toList()) {
      if (skipWatched.contains(key)) continue;
      await _flushWatchedBounded(key);
    }
  }

  Future<void> _ensurePositionWorker(String key) {
    final pending = _pendingPositions[key];
    if (pending == null || pending.attempts >= maxAttempts) {
      _notifyUnsaved();
      return Future.value();
    }
    final current = _positionWorkers[key];
    if (current != null) return current;
    late final Future<void> worker;
    worker = _runPositionWorker(key).whenComplete(() {
      if (identical(_positionWorkers[key], worker)) {
        _positionWorkers.remove(key);
      }
    });
    _positionWorkers[key] = worker;
    return worker;
  }

  Future<void> _runPositionWorker(String key) async {
    try {
      while (true) {
        final pending = _pendingPositions[key];
        if (pending == null || pending.attempts >= maxAttempts) break;
        if (pending.inFlight) break;
        pending.inFlight = true;
        final attempt = OperationAttempt(
          'persistProgress',
          retryOf: pending.lastAttempt,
        );
        final value = pending.position;
        final version = pending.version;
        try {
          await _service.savePosition(
            pending.animeId,
            pending.videoPath,
            value,
          );
          pending.inFlight = false;
          pending.lastAttempt = null;
          if (pending.videoPath == _activeVideoPath) {
            _lastCommittedSeconds = value.inSeconds;
          }
          if (pending.version == version) {
            _pendingPositions.remove(key);
            if (pending.failureLogged) {
              _logRecovered('position', pending.animeId, attempt);
            }
            _notifyUnsaved();
            break;
          }
          pending.attempts = 0;
        } catch (error, stack) {
          pending.inFlight = false;
          pending.lastAttempt = attempt;
          if (!pending.failureLogged) {
            pending.failureLogged = true;
            _logPositionFailure(pending, attempt, error, stack);
          }
          if (pending.version != version) {
            pending.attempts = 0;
            _notifyUnsaved();
            continue;
          }
          pending.attempts++;
          _notifyUnsaved();
          break;
        }
      }
    } finally {
      _positionWorkers.remove(key);
    }
  }

  Future<void> _ensureWatchedWorker(String key) {
    final pending = _pendingWatched[key];
    if (pending == null || pending.attempts >= maxAttempts) {
      _notifyUnsaved();
      return Future.value();
    }
    final current = _watchedWorkers[key];
    if (current != null) return current;
    late final Future<void> worker;
    worker = _runWatchedWorker(key).whenComplete(() {
      if (identical(_watchedWorkers[key], worker)) {
        _watchedWorkers.remove(key);
      }
    });
    _watchedWorkers[key] = worker;
    return worker;
  }

  Future<void> _runWatchedWorker(String key) async {
    try {
      final pending = _pendingWatched[key];
      if (pending == null ||
          pending.attempts >= maxAttempts ||
          pending.inFlight) {
        return;
      }
      pending.inFlight = true;
      final attempt = OperationAttempt(
        'persistProgress',
        retryOf: pending.lastAttempt,
      );
      final positionSeconds = pending.positionSeconds;
      final durationSeconds = pending.durationSeconds;
      try {
        await _service.markWatched(pending.animeId, pending.videoPath);
        pending.inFlight = false;
        pending.lastAttempt = null;
        _pendingWatched.remove(key);
        _watchedCommitted[key] = true;
        if (pending.failureLogged) {
          _logRecovered('watched', pending.animeId, attempt);
        }
        AppLog.info(
          'Episode marked as watched.',
          event: 'playback.episode.watched',
          source: 'playback_progress_tracker',
          data: {
            'animeId': pending.animeId,
            'positionSeconds': positionSeconds,
            'durationSeconds': durationSeconds,
          },
        );
        _notifyUnsaved();
      } catch (error, stack) {
        pending.inFlight = false;
        pending.lastAttempt = attempt;
        if (!pending.failureLogged) {
          pending.failureLogged = true;
          _logWatchedFailure(pending, attempt, error, stack);
        }
        pending.attempts++;
        _notifyUnsaved();
      }
    } finally {
      _watchedWorkers.remove(key);
    }
  }
}
