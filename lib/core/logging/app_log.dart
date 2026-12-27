import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'jsonl_file_sink.dart';
import 'log_record.dart';
import 'log_sink.dart';
import 'logger_core.dart';
import 'talker_sink.dart';

/// Starts one session per process. [documents] overrides the documents root;
/// pass `fileLogging: false` for an entirely in-memory session.
Future<void> initLogger({
  Directory? documents,
  DateTime Function()? clock,
  List<LogSink> extraSinks = const [],
  bool fileLogging = true,
}) => AppLog._initializing ??= AppLog._initialize(
  documents,
  clock,
  extraSinks,
  fileLogging,
);

void _fallback(String message) {
  try {
    debugPrint(message);
  } catch (_) {
    // A failing diagnostics hook must not mask the application's exception.
  }
}

/// Use a stable dotted event and put variable context in data. Logging never
/// handles an application exception or decides whether it should propagate.
abstract final class AppLog {
  static DateTime Function() _clock = DateTime.now;
  static String _session = _newSession();
  static Future<void>? _initializing;
  static Future<void>? _closing;
  static bool _degraded = false;
  static String? _previousSessionPath;

  /// Only for local reading. Never include a path in a diagnostic report.
  static String? get previousSessionPath => _previousSessionPath;
  static MemoryRingSink _memory = MemoryRingSink();
  static LoggerCore _core = _newCore();

  static LoggerCore _newCore() =>
      LoggerCore([_memory, TalkerSink()], onFailure: _reportFailure);

  static void _reportFailure(String message) {
    _degraded = true;
    _fallback(message);
    warning(message, event: 'logger.sink.failed', source: 'logger');
  }

  static String _newSession() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';

  /// Snapshot in delivery order. Await [flush] first for pending events.
  static List<LogRecord> get recent => _memory.records;
  static bool get historyTruncated => _memory.evicted > 0;

  static Future<void> _initialize(
    Directory? documents,
    DateTime Function()? clock,
    List<LogSink> extraSinks,
    bool fileLogging,
  ) async {
    if (_closing != null) return;
    _clock = clock ?? DateTime.now;
    final sinks = <LogSink>[...extraSinks];
    if (fileLogging) {
      try {
        const timeout = Duration(seconds: 3);
        final root =
            documents ??
            await getApplicationDocumentsDirectory().timeout(timeout);
        final opening = JsonlFileSink.open(root, _clock());
        final file = await opening.timeout(
          timeout,
          onTimeout: () {
            // A timeout does not cancel the underlying open. Release a handle
            // that arrives after startup has continued with the memory sinks.
            unawaited(opening.then((sink) => sink.close()).catchError((_) {}));
            throw TimeoutException('Opening log file');
          },
        );
        _previousSessionPath = file.previousSessionPath;
        sinks.add(file);
      } catch (error) {
        _reportFailure('File logging unavailable: ${error.runtimeType}');
      }
    }
    await _core.attach(sinks, _memory);
  }

  static void debug(
    String message, {
    required String event,
    String source = 'app',
    Map<String, Object?>? data,
    Object? error,
    StackTrace? stackTrace,
  }) => _log(LogLevel.debug, message, event, source, data, error, stackTrace);

  static void info(
    String message, {
    required String event,
    String source = 'app',
    Map<String, Object?>? data,
    Object? error,
    StackTrace? stackTrace,
  }) => _log(LogLevel.info, message, event, source, data, error, stackTrace);

  static void warning(
    String message, {
    required String event,
    String source = 'app',
    Map<String, Object?>? data,
    Object? error,
    StackTrace? stackTrace,
  }) => _log(LogLevel.warning, message, event, source, data, error, stackTrace);

  static void error(
    String message, {
    required String event,
    String source = 'app',
    Map<String, Object?>? data,
    Object? error,
    StackTrace? stackTrace,
  }) => _log(LogLevel.error, message, event, source, data, error, stackTrace);

  static void _log(
    LogLevel level,
    String message,
    String event,
    String source,
    Map<String, Object?>? data,
    Object? error,
    StackTrace? stackTrace,
  ) {
    if (_closing != null) return;
    try {
      final record = LogRecord(
        timestamp: _clock(),
        level: level,
        event: event,
        session: _session,
        source: source,
        message: message,
        data: data,
        error: error,
        stackTrace: stackTrace,
      );
      if (_degraded && level == LogLevel.error) {
        _fallback('Logging degraded; error event: ${record.event}');
      }
      _core.add(record);
    } catch (failure) {
      _fallback('Could not capture log record: ${failure.runtimeType}');
    }
  }

  static Future<void> flush() async {
    await _initializing;
    await _core.flush();
  }

  static Future<void> close() => _closing ??= _close();

  static Future<void> _close() async {
    await _initializing;
    await _core.close();
  }

  @visibleForTesting
  static Future<void> resetForTests() async {
    await close();
    _clock = DateTime.now;
    _session = _newSession();
    _initializing = null;
    _closing = null;
    _degraded = false;
    _previousSessionPath = null;
    _memory = MemoryRingSink();
    _core = _newCore();
  }
}
