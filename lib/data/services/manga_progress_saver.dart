import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/operation.dart';

/// Outcome of one progress write. A mirror failure means the primary progress
/// was stored, but the preference copy could not be updated.
class MangaProgressWriteResult {
  const MangaProgressWriteResult.saved()
    : mirrorError = null,
      mirrorStack = null;

  const MangaProgressWriteResult.mirrorFailed(
    this.mirrorError, [
    this.mirrorStack,
  ]);

  final Object? mirrorError;
  final StackTrace? mirrorStack;

  bool get isSaved => mirrorError == null;
}

enum MangaProgressSaveStage { primary, mirror }

class MangaProgressSaveFailure implements Exception, ClassifiedFailure {
  MangaProgressSaveFailure(
    this.stage,
    this.cause, [
    this.stackTrace,
    FailureReason? reason,
  ]) : reason = reason ?? failureReason(cause);

  final MangaProgressSaveStage stage;
  final Object cause;
  final StackTrace? stackTrace;
  @override
  final FailureReason reason;

  @override
  String toString() =>
      'MangaProgressSaveFailure(${stage.name}, ${cause.runtimeType})';
}

typedef MangaProgressWriter = Future<MangaProgressWriteResult> Function(
  int mangaId,
  String chapterKey,
  int chapter,
  int page,
);

typedef MangaProgressFailureHandler = void Function(
  MangaProgressSaveFailure failure,
);

class MangaProgressPosition {
  const MangaProgressPosition({
    required this.chapterKey,
    required this.chapter,
    required this.page,
  });

  final String chapterKey;
  final int chapter;
  final int page;
}

class _PendingProgress {
  const _PendingProgress({
    required this.mangaId,
    required this.chapterKey,
    required this.chapter,
    required this.page,
    required this.sequence,
  });

  final int mangaId;
  final String chapterKey;
  final int chapter;
  final int page;
  final int sequence;
}

class _SessionState {
  int token = 0;
  int nextSequence = 0;
  int writtenSequence = 0;
  Future<void> chain = Future<void>.value();
  MangaProgressSaver? active;
}

/// Debounced progress writer with flush, bounded retry and stale-write
/// protection.
///
/// - [schedule] coalesces rapid page turns into one write after [delay].
/// - [flush] writes the latest position immediately (used on exit/background).
/// - The latest desired position stays pending until the writer acknowledges
///   it. A failed write remains available for a later flush or disposal.
/// - Each reader binds a fresh session token per manga. Late writes from an
///   older reader session are dropped so they can never overwrite a newer one.
///   An unacknowledged position is transferred to the next session instead of
///   being discarded when a reader is reopened immediately.
/// - Writes are serialized through one per-manga queue, so a newer position
///   always runs after an older in-flight write and a stale sequence cannot
///   roll progress back.
class MangaProgressSaver {
  MangaProgressSaver({
    required this.writer,
    this.delay = const Duration(milliseconds: 300),
    this.maxAttempts = 3,
    this.onFailure,
  });

  final MangaProgressWriter writer;
  final Duration delay;
  final int maxAttempts;
  final MangaProgressFailureHandler? onFailure;

  static final Map<int, _SessionState> _sessions = {};

  @visibleForTesting
  static void resetSessions() => _sessions.clear();

  Timer? _timer;
  _SessionState? _state;
  int? _mangaId;
  int? _sessionToken;
  bool _disposed = false;
  bool _unsaved = false;
  int _attempts = 0;
  int _attemptedSequence = 0;
  Future<void>? _disposeFuture;
  _PendingProgress? _pending;

  int? get activeMangaId => _mangaId;
  bool get hasPendingWrite => _pending != null;
  bool get hasUnsavedProgress => _unsaved;
  MangaProgressSaveStage? get lastFailureStage => _lastFailureStage;
  MangaProgressSaveStage? _lastFailureStage;

  bool get _isCurrentSession =>
      _state != null &&
      _mangaId != null &&
      _state!.token == _sessionToken &&
      _state!.active == this;

  static MangaProgressPosition? pendingFor(int mangaId) {
    final state = _sessions[mangaId];
    final active = state?.active;
    final pending = active?._pending;
    if (pending == null) return null;
    if (state != null && pending.sequence <= state.writtenSequence) {
      return null;
    }
    return MangaProgressPosition(
      chapterKey: pending.chapterKey,
      chapter: pending.chapter,
      page: pending.page,
    );
  }

  /// Waits for queued writes and flushes any pending position for [mangaId].
  /// Used before an immediately reopened reader reads progress so the previous
  /// session has a chance to finish first.
  static Future<void> drain(int mangaId) async {
    final state = _sessions[mangaId];
    if (state == null) return;
    final active = state.active;
    if (active != null && !active._disposed && active._pending != null) {
      active._timer?.cancel();
      active._timer = null;
      await active._queueAttempt();
    }
    await state.chain;
  }

  void bind(int mangaId) {
    _timer?.cancel();
    _timer = null;
    _pending = null;
    _unsaved = false;
    _lastFailureStage = null;
    _attempts = 0;
    _attemptedSequence = 0;
    final state = _sessions.putIfAbsent(mangaId, () => _SessionState());
    final previous = state.active;
    if (previous != null && previous != this) {
      final carried = previous._pending;
      if (carried != null) {
        _pending = carried;
        _unsaved = previous._unsaved;
        _lastFailureStage = previous._lastFailureStage;
        previous._pending = null;
      }
      previous._timer?.cancel();
      previous._timer = null;
      previous._detachIfIdle(state);
    }
    _state = state;
    _mangaId = mangaId;
    _sessionToken = ++state.token;
    state.active = this;
  }

  void _detachIfIdle(_SessionState state) {
    if (_disposed && _pending == null && identical(state.active, this)) {
      state.active = null;
    }
  }

  void schedule(String chapterKey, int chapter, int page) {
    final state = _state;
    final mangaId = _mangaId;
    if (state == null || mangaId == null || _disposed || !_isCurrentSession) {
      return;
    }
    final sequence = ++state.nextSequence;
    _pending = _PendingProgress(
      mangaId: mangaId,
      chapterKey: chapterKey,
      chapter: chapter,
      page: page,
      sequence: sequence,
    );
    _unsaved = false;
    _lastFailureStage = null;
    _attempts = 0;
    _attemptedSequence = 0;
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(_queueAttempt());
    });
  }

  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    if (_disposed) return _state?.chain ?? Future<void>.value();
    return _queueAttempt();
  }

  Future<void> _queueAttempt() {
    final state = _state;
    if (state == null) return Future<void>.value();
    final pending = _pending;
    if (pending == null) return state.chain;
    if (pending.sequence <= state.writtenSequence) {
      _pending = null;
      _unsaved = false;
      return state.chain;
    }
    if (!_isCurrentSession) return state.chain;
    if (_attemptedSequence != pending.sequence) {
      _attemptedSequence = pending.sequence;
      _attempts = 0;
    }
    if (_attempts >= maxAttempts) return state.chain;
    _attempts++;
    final token = _sessionToken;
    final next = state.chain.then((_) async {
      if (_state != state || _sessionToken != token) return;
      if (pending.sequence <= state.writtenSequence) {
        if (_pending?.sequence == pending.sequence) {
          _pending = null;
          _unsaved = false;
          _lastFailureStage = null;
        }
        return;
      }
      if (_pending?.sequence != pending.sequence) return;
      try {
        final dynamic result = await writer(
          pending.mangaId,
          pending.chapterKey,
          pending.chapter,
          pending.page,
        );
        if (result is MangaProgressWriteResult && !result.isSaved) {
          final failure = MangaProgressSaveFailure(
            MangaProgressSaveStage.mirror,
            result.mirrorError ?? const WriteRejected(),
            result.mirrorStack ?? StackTrace.current,
          );
          _recordFailure(state, pending, failure);
        } else {
          _acknowledge(state, pending);
        }
      } catch (error, stack) {
        final failure = error is MangaProgressSaveFailure
            ? error
            : MangaProgressSaveFailure(
                MangaProgressSaveStage.primary,
                error,
                stack,
              );
        _recordFailure(state, pending, failure);
      }
    });
    state.chain = next.catchError((_) {});
    return state.chain;
  }

  void _acknowledge(_SessionState state, _PendingProgress pending) {
    if (pending.sequence > state.writtenSequence) {
      state.writtenSequence = pending.sequence;
    }
    if (_pending?.sequence == pending.sequence) {
      _pending = null;
      _unsaved = false;
      _lastFailureStage = null;
    }
    final active = state.active;
    if (active != null && active != this) {
      final activePending = active._pending;
      if (activePending != null &&
          activePending.sequence <= state.writtenSequence) {
        active._pending = null;
        active._unsaved = false;
        active._lastFailureStage = null;
      }
    }
    _detachIfIdle(state);
  }

  void _recordFailure(
    _SessionState state,
    _PendingProgress pending,
    MangaProgressSaveFailure failure,
  ) {
    if (_pending?.sequence == pending.sequence) {
      _unsaved = true;
      _lastFailureStage = failure.stage;
    } else if (_pending != null) {
      _unsaved = true;
    }
    final active = state.active;
    if (active != null && active != this) {
      if (active._pending?.sequence == pending.sequence) {
        active._unsaved = true;
        active._lastFailureStage = failure.stage;
      } else if (active._pending != null) {
        active._unsaved = true;
      }
      active.onFailure?.call(failure);
    } else {
      onFailure?.call(failure);
    }
  }

  /// Explicit user retry resets the automatic attempt budget.
  Future<void> retry() {
    _attempts = 0;
    _attemptedSequence = 0;
    return flush();
  }

  /// Flushes once and stops accepting new scheduled updates.
  Future<void> dispose() {
    if (_disposeFuture != null) return _disposeFuture!;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    final state = _state;
    if (state == null) return _disposeFuture = Future<void>.value();
    if (_pending != null && _attempts >= maxAttempts) {
      _attempts = 0;
      _attemptedSequence = 0;
    }
    final pending = _disposeFuture = _queueAttempt();
    _detachIfIdle(state);
    return pending;
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _pending = null;
    _unsaved = false;
    _lastFailureStage = null;
    final state = _state;
    if (state != null) _detachIfIdle(state);
  }
}
