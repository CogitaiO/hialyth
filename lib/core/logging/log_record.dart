import 'dart:math' show min;

enum LogLevel { debug, info, warning, error }

/// All adapters see the same bounded snapshot, even if the caller mutates
/// the original objects while a previous write is still in flight.
final class LogRecord {
  LogRecord({
    required this.timestamp,
    required this.level,
    required String event,
    required String session,
    required String source,
    required String message,
    Map<String, Object?>? data,
    Object? error,
    StackTrace? stackTrace,
  }) : event = _eventName(event),
       session = _clip(session, 128),
       source = _clip(source, 128),
       message = _clip(message, maxMessageLength),
       data = data == null ? null : _Snapshot().map(data, 0),
       error = error == null ? null : _exception(error, stackTrace);

  static const maxEventLength = 128;
  static const maxMessageLength = 4096;
  static const maxStringLength = 2048;
  static const maxDepth = 8;
  static const maxCollectionItems = 64;
  static const maxDataBudget = 8192;
  static const maxErrorMessageLength = 2048;
  static const maxStackLength = 4096;
  static const maxStackLines = 64;

  final DateTime timestamp;
  final LogLevel level;
  final String event;
  final String session;
  final String source;
  final String message;
  final Map<String, Object?>? data;
  final Map<String, Object?>? error;

  Map<String, Object?> toJson() => {
    'schema': 1,
    'ts': _timestamp(timestamp),
    'level': level.name,
    'event': event,
    'session': session,
    'source': source,
    'message': message,
    if (data?.isNotEmpty ?? false) 'data': data,
    if (error != null) 'error': error,
  };
}

String _timestamp(DateTime time) {
  final minutes = time.timeZoneOffset.inMinutes;
  final local = time.toIso8601String().replaceFirst(RegExp(r'(\.000)?Z?$'), '');
  final hours = (minutes.abs() ~/ 60).toString().padLeft(2, '0');
  final remainder = (minutes.abs() % 60).toString().padLeft(2, '0');
  return '$local${minutes < 0 ? '-' : '+'}$hours:$remainder';
}

final _validEvent = RegExp(r'^[a-z0-9_]+(\.[a-z0-9_]+)*$');

String _eventName(String raw) {
  final name = _clip(raw, LogRecord.maxEventLength);
  if (_validEvent.hasMatch(name)) return name;
  final normalized = name
      .toLowerCase()
      .split('.')
      .map(
        (part) => part
            .replaceAll(RegExp('[^a-z0-9]+'), '_')
            .replaceAll(RegExp(r'^_|_$'), ''),
      )
      .where((part) => part.isNotEmpty)
      .join('.');
  return normalized.isEmpty ? 'unknown' : normalized;
}

String _clip(String text, int limit) {
  if (limit <= 0) return '';
  if (text.length <= limit) return text;
  var end = limit - 1;
  // Avoid splitting a UTF-16 surrogate pair.
  if (end > 0 && (text.codeUnitAt(end - 1) & 0xfc00) == 0xd800) end--;
  return '${text.substring(0, end)}…';
}

String _describe(Object? value) {
  try {
    return switch (value) {
      DateTime date => _timestamp(date),
      Enum item => item.name,
      BigInt n when n.bitLength > 16384 => 'BigInt(${n.bitLength} bits)',
      _ => value.toString(),
    };
  } catch (_) {
    return '<${_type(value)}>';
  }
}

String _type(Object? value) {
  try {
    return _clip(value.runtimeType.toString(), 128);
  } catch (_) {
    return 'unknown';
  }
}

Map<String, Object?> _exception(Object error, StackTrace? trace) {
  final message = _clip(_describe(error), LogRecord.maxErrorMessageLength);
  var stack = '';
  if (trace != null) {
    try {
      final lines = _clip(
        trace.toString(),
        LogRecord.maxStackLength,
      ).replaceAll('\r\n', '\n').replaceAll('\r', '\n').trimRight().split('\n');
      stack = lines.take(LogRecord.maxStackLines).join('\n');
      if (lines.length > LogRecord.maxStackLines) {
        stack = _clip('$stack\n…', LogRecord.maxStackLength);
      }
    } catch (_) {
      // Even if formatting a custom trace fails, preserve the original error.
    }
  }
  return Map.unmodifiable({
    'type': _type(error),
    if (message.isNotEmpty) 'message': message,
    if (stack.isNotEmpty) 'stack': stack,
  });
}

/// Charge the shared budget for each visited item as well as text. This
/// bounds wide trees of empty collections as well as large strings.
class _Snapshot {
  final _path = Set<Object>.identity();
  int _remaining = LogRecord.maxDataBudget;

  String _text(Object? value, int limit) {
    final result = _clip(_describe(value), min(_remaining, limit));
    _remaining -= result.length;
    return result;
  }

  Map<String, Object?> map(Map input, int depth) {
    final output = <String, Object?>{};
    _path.add(input);
    try {
      for (final entry in input.entries.take(LogRecord.maxCollectionItems)) {
        if (_remaining <= 0) break;
        final key = _text(entry.key, 128);
        output[key] = _value(entry.value, depth + 1);
      }
    } catch (_) {
      output['<error>'] = 'Unreadable map';
    } finally {
      _path.remove(input);
    }
    return Map.unmodifiable(output);
  }

  Object? _value(Object? value, int depth) {
    if (--_remaining < 0) return null;
    if (value == null || value is bool || (value is num && value.isFinite)) {
      _remaining -= value.toString().length;
      return value;
    }
    if (depth >= LogRecord.maxDepth) return '[MaxDepth]';
    if (_path.contains(value)) return '[Circular]';
    if (value is Map) return map(value, depth);
    if (value is Iterable) {
      final items = <Object?>[];
      _path.add(value);
      try {
        for (final item in value.take(LogRecord.maxCollectionItems)) {
          if (_remaining <= 0) break;
          items.add(_value(item, depth + 1));
        }
      } catch (_) {
        items.add('[Unreadable iterable]');
      } finally {
        _path.remove(value);
      }
      return List<Object?>.unmodifiable(items);
    }
    return _text(value, LogRecord.maxStringLength);
  }
}
