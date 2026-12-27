import 'dart:async';

import 'log_record.dart';
import 'log_sink.dart';

/// A single ordered pipeline. Only flush/close wait for adapters.
class LoggerCore {
  LoggerCore(
    Iterable<LogSink> sinks, {
    required this.onFailure,
    this.capacity = 1024,
    this.sinkTimeout = const Duration(seconds: 3),
  }) : _sinks = List.of(sinks);

  final List<LogSink> _sinks;
  final void Function(String) onFailure;
  final int capacity;
  final Duration sinkTimeout;
  Future<void> _tail = Future.value();
  Future<void>? _closing;
  int _pending = 0;
  int _dropped = 0;

  /// Replay early startup events once, without re-sending to existing sinks.
  Future<void> attach(List<LogSink> adapters, MemoryRingSink history) {
    return _tail = _tail.then((_) async {
      _sinks.addAll(adapters);
      final early = history.records;
      for (final record in early) {
        await _deliver((sink) {
          if (adapters.any((adapter) => identical(adapter, sink))) {
            return sink.write(record);
          }
        });
      }
      if (history.evicted > 0 && early.isNotEmpty) {
        final summary = LogRecord(
          timestamp: DateTime.now(),
          session: early.last.session,
          level: LogLevel.warning,
          event: 'logger.startup.overflow',
          source: 'logger',
          message: 'Startup history capacity exceeded before initialization',
          data: {'dropped': history.evicted},
        );
        await _deliver((sink) => sink.write(summary));
      }
    });
  }

  void add(LogRecord record) {
    if (_closing != null) return;
    // Reserve the final eighth of the queue for warnings and errors.
    final urgent = record.level.index >= LogLevel.warning.index;
    if (_pending >= (urgent ? capacity : capacity - capacity ~/ 8)) {
      _dropped++;
      return;
    }
    _pending++;
    _tail = _tail.then((_) async {
      await _deliver((sink) => sink.write(record));
      _pending--;
      if (_pending == 0 && _dropped > 0) {
        final count = _dropped;
        _dropped = 0;
        final summary = LogRecord(
          timestamp: DateTime.now(),
          session: record.session,
          level: LogLevel.warning,
          event: 'logger.queue.overflow',
          source: 'logger',
          message: 'Log queue capacity exceeded',
          data: {'dropped': count},
        );
        await _deliver((sink) => sink.write(summary));
      }
    });
  }

  Future<void> flush() =>
      _closing ?? (_tail = _tail.then((_) => _deliver((sink) => sink.flush())));

  Future<void> close() => _closing ??= flush().then(
    (_) => _deliver((sink) => sink.close(), closing: true),
  );

  Future<void> _deliver(
    FutureOr<void> Function(LogSink) action, {
    bool closing = false,
  }) => Future.wait([
    for (final sink in List.of(_sinks)) _invoke(sink, action, closing),
  ]);

  Future<void> _invoke(
    LogSink sink,
    FutureOr<void> Function(LogSink) action,
    bool closing,
  ) async {
    final work = Future<void>.sync(() => action(sink));
    try {
      await work.timeout(sinkTimeout);
    } catch (error) {
      // Quarantine a broken adapter. Timeout does not cancel I/O: wait for
      // completion before releasing the handle, outside the ordered queue.
      _sinks.removeWhere((adapter) => identical(adapter, sink));
      if (!closing) {
        unawaited(
          work.catchError((_) {}).then((_) => sink.close()).catchError((_) {}),
        );
      }
      try {
        onFailure(
          'Logging adapter ${sink.runtimeType} failed: ${error.runtimeType}',
        );
      } catch (_) {
        // A broken fallback must not poison the next queued write.
      }
    }
  }
}
