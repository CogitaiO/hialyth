import 'package:talker_flutter/talker_flutter.dart' hide LogLevel;

import 'log_record.dart';
import 'log_sink.dart';

/// Shared only with the legacy settings viewer.
final talker = Talker(
  settings: TalkerSettings(useConsoleLogs: false, maxHistoryItems: 200),
);

class TalkerSink extends LogSink {
  @override
  void write(LogRecord record) {
    final error = record.error;
    final trace = error?['stack'] as String?;
    final stack = trace == null ? null : StackTrace.fromString(trace);
    final detail = error == null
        ? null
        : [error['type'], error['message']].whereType<String>().join(': ');
    final log = switch (record.level) {
      LogLevel.debug => talker.debug,
      LogLevel.info => talker.info,
      LogLevel.warning => talker.warning,
      LogLevel.error => talker.error,
    };
    final context = record.data;
    final message = context == null || context.isEmpty
        ? record.message
        : '${record.message}\n${record.event} $context';
    log(message, detail, stack);
  }
}
