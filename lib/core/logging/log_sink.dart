import 'dart:async';
import 'dart:collection';

import 'log_record.dart';

/// Adapters receive snapshots in call order. Do not log back into AppLog.
abstract class LogSink {
  FutureOr<void> write(LogRecord record);
  FutureOr<void> flush() {}
  FutureOr<void> close() {}
}

/// Bounded local history, also useful for assertions without filesystem I/O.
class MemoryRingSink extends LogSink {
  MemoryRingSink({this.capacity = 200}) : assert(capacity > 0);

  final int capacity;
  final _records = Queue<LogRecord>();
  int _evicted = 0;

  int get evicted => _evicted;
  List<LogRecord> get records => List.unmodifiable(_records);

  @override
  void write(LogRecord record) {
    if (_records.length == capacity) {
      _records.removeFirst();
      _evicted++;
    }
    _records.addLast(record);
  }
}
