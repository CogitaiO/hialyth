import 'dart:async';

import 'package:flutter/foundation.dart';

typedef MangaProgressWriter =
    Future<void> Function(
      int mangaId,
      String chapterKey,
      int chapter,
      int page,
    );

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

/// Debounced progress writer with flush and stale-write protection.
///
/// - [schedule] coalesces rapid page turns into one write after 300 ms.
/// - [flush] writes the latest position immediately (used on exit/background).
/// - Each reader binds a fresh session token per manga. Late writes from an
///   older reader session are dropped so they can never overwrite a newer one.
/// - Writes are serialized; a newer pending position always runs after an
///   older in-flight write and a stale sequence cannot roll progress back.
class MangaProgressSaver {
  MangaProgressSaver({
    required this.writer,
    this.delay = const Duration(milliseconds: 300),
  });

  final MangaProgressWriter writer;
  final Duration delay;

  static final Map<int, int> _activeSessions = {};

  @visibleForTesting
  static void resetSessions() => _activeSessions.clear();

  Timer? _timer;
  int? _mangaId;
  int? _sessionToken;
  int _sequence = 0;
  int _writtenSequence = 0;
  bool _disposed = false;
  _PendingProgress? _pending;
  Future<void> _chain = Future<void>.value();

  int? get activeMangaId => _mangaId;
  bool get hasPendingWrite => _pending != null;

  void bind(int mangaId) {
    _timer?.cancel();
    _timer = null;
    _pending = null;
    _mangaId = mangaId;
    _sequence = 0;
    _writtenSequence = 0;
    _sessionToken = (_activeSessions[mangaId] ?? 0) + 1;
    _activeSessions[mangaId] = _sessionToken!;
  }

  bool get _isCurrentSession =>
      _mangaId != null && _activeSessions[_mangaId] == _sessionToken;

  void schedule(String chapterKey, int chapter, int page) {
    final mangaId = _mangaId;
    if (mangaId == null || _disposed || !_isCurrentSession) return;
    _sequence++;
    _pending = _PendingProgress(
      mangaId: mangaId,
      chapterKey: chapterKey,
      chapter: chapter,
      page: page,
      sequence: _sequence,
    );
    _timer?.cancel();
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(_flushLatest());
    });
  }

  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    return _flushLatest();
  }

  Future<void> _flushLatest() {
    final pending = _pending;
    if (pending == null) return _chain;
    if (pending.sequence <= _writtenSequence) return _chain;
    if (!_isCurrentSession) {
      _pending = null;
      return _chain;
    }
    _pending = null;
    final token = _sessionToken;
    _chain = _chain
        .then((_) async {
          if (_activeSessions[pending.mangaId] != token) return;
          if (pending.sequence <= _writtenSequence) return;
          await writer(
            pending.mangaId,
            pending.chapterKey,
            pending.chapter,
            pending.page,
          );
          if (pending.sequence > _writtenSequence) {
            _writtenSequence = pending.sequence;
          }
        })
        .catchError((_) {
          // Reading must stay resilient; the next change or exit retries saving.
        });
    return _chain;
  }

  /// Flushes once and stops accepting new scheduled updates.
  Future<void> dispose() {
    if (_disposed) return _chain;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    return _flushLatest();
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _pending = null;
  }
}
