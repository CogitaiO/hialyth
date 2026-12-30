import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/logging/log_record.dart';

String _repeat(String value, int count) => List.filled(count, value).join();

LogRecord _record({
  DateTime? timestamp,
  LogLevel level = LogLevel.info,
  String event = 'app.start',
  String session = 'session-1',
  String source = 'test',
  String message = 'message',
  Map<String, Object?>? data,
  Object? error,
  StackTrace? stackTrace,
}) {
  return LogRecord(
    timestamp: timestamp ?? DateTime.utc(2026, 1, 2, 3, 4, 5),
    level: level,
    event: event,
    session: session,
    source: source,
    message: message,
    data: data,
    error: error,
    stackTrace: stackTrace,
  );
}

class _FakeStackTrace implements StackTrace {
  _FakeStackTrace(this.value);

  final String value;

  @override
  String toString() => value;
}

class _ThrowingStackTrace implements StackTrace {
  @override
  String toString() => throw StateError('stack failure');
}

class _ThrowingToString {
  @override
  String toString() => throw StateError('toString failure');
}

class _EmptyToString {
  @override
  String toString() => '';
}

class _ToJsonTrap {
  int toJsonCalls = 0;

  @override
  String toString() => 'trap-value';

  Object? toJson() {
    toJsonCalls++;
    throw StateError('toJson must not be called');
  }
}

enum _Sample { someValue }

void main() {
  group('LogRecord JSON schema', () {
    test('serializes required fields and omits empty optional fields', () {
      final record = _record(
        timestamp: DateTime.utc(2026, 1, 2, 3, 4, 5, 6, 7),
      );
      final json = record.toJson();

      expect(json.keys.toSet(), {
        'schema',
        'ts',
        'level',
        'event',
        'session',
        'source',
        'message',
      });
      expect(json['schema'], 1);
      expect(json['ts'], '2026-01-02T03:04:05.006007+00:00');
      expect(json['level'], 'info');
      expect(json['event'], 'app.start');
      expect(json['session'], 'session-1');
      expect(json['source'], 'test');
      expect(json['message'], 'message');
      expect(jsonEncode(json), isNotEmpty);
    });

    test('formats UTC and local timestamps with explicit numeric offsets', () {
      final utcJson = _record(timestamp: DateTime.utc(2026, 1, 2, 3, 4, 5))
          .toJson();
      expect(utcJson['ts'], '2026-01-02T03:04:05+00:00');
      expect((utcJson['ts'] as String).endsWith('Z'), isFalse);

      final local = DateTime(2026, 1, 2, 3, 4, 5, 6);
      final localJson = _record(timestamp: local).toJson();
      final offsetMinutes = local.timeZoneOffset.inMinutes;
      final sign = offsetMinutes < 0 ? '-' : '+';
      final absolute = offsetMinutes.abs();
      final expectedOffset =
          '$sign${(absolute ~/ 60).toString().padLeft(2, '0')}:'
          '${(absolute % 60).toString().padLeft(2, '0')}';
      expect(localJson['ts'], '2026-01-02T03:04:05.006$expectedOffset');
    });

    test('serializes every level in lowercase', () {
      expect(LogLevel.values.map((level) => level.name), [
        'debug',
        'info',
        'warning',
        'error',
      ]);

      for (final level in LogLevel.values) {
        final json = _record(level: level).toJson();
        expect(json['level'], level.name);
        expect(json['level'], level.name.toLowerCase());
      }
    });

    test('normalizes event names to stable dotted lowercase', () {
      expect(_record(event: 'Player.Open').event, 'player.open');
      expect(
        _record(event: ' Player.. Open!!  File_2 ').event,
        'player.open_file_2',
      );
      expect(
        _record(event: ' Player.. Open!!  File_2 ').toJson()['event'],
        'player.open_file_2',
      );
      expect(_record(event: '  !!!  ').event, 'unknown');
      expect(
        LogRecord(
          event: '',
          timestamp: DateTime.utc(2026),
          level: LogLevel.info,
          session: 's',
          source: 'src',
          message: 'm',
        ).event,
        'unknown',
      );

      final longEvent = _record(event: _repeat('a', 300)).event;
      expect(longEvent.length, lessThanOrEqualTo(LogRecord.maxEventLength));
      expect(
        RegExp(r'^[a-z0-9_]+(\.[a-z0-9_]+)*$').hasMatch(longEvent),
        isTrue,
      );

      final dottedLong = _record(
        event: '${List.filled(40, 'segment').join('.')}.tail',
      ).event;
      expect(dottedLong.length, lessThanOrEqualTo(LogRecord.maxEventLength));
      expect(dottedLong.endsWith('.'), isFalse);
      expect(
        RegExp(r'^[a-z0-9_]+(\.[a-z0-9_]+)*$').hasMatch(dottedLong),
        isTrue,
      );
    });

    test('returns fresh top-level JSON maps', () {
      final record = _record();
      final first = record.toJson();
      first['message'] = 'changed';
      expect(record.toJson()['message'], 'message');
    });
  });

  group('LogRecord snapshots', () {
    test('data is an immutable snapshot isolated from the input', () {
      final inputList = <Object?>[1, 2];
      final inputMap = <String, Object?>{
        'list': inputList,
        'nested': <String, Object?>{'a': 1},
      };
      final record = _record(data: inputMap);

      inputMap['later'] = true;
      inputList.add(3);

      final data = record.data!;
      expect(data.containsKey('later'), isFalse);
      expect(data['list'], [1, 2]);
      expect(data['nested'], {'a': 1});

      expect(() => data['x'] = 1, throwsUnsupportedError);
      expect(
        () => (data['nested'] as Map<String, Object?>)['b'] = 2,
        throwsUnsupportedError,
      );
      expect(
        () => (data['list'] as List<Object?>).add(3),
        throwsUnsupportedError,
      );
      expect(
        () => (record.toJson()['data'] as Map<String, Object?>)['y'] = 1,
        throwsUnsupportedError,
      );
    });

    test('data serializes supported scalar and nested types', () {
      final record = _record(
        data: {
          'null': null,
          'bool': true,
          'int': 42,
          'double': 1.5,
          'string': 'text',
          'date': DateTime.utc(2026, 1, 2, 3, 4, 5),
          'uri': Uri.parse('https://example.com/a?b=1'),
          'enum': _Sample.someValue,
          'nested': {
            'list': [
              1,
              'two',
              true,
              null,
              {'deep': 'ok'},
            ],
          },
          'big': BigInt.parse('123456789012345678901234567890'),
        },
      );
      final data = record.data!;

      expect(data.containsKey('null'), isTrue);
      expect(data['null'], isNull);
      expect(data['bool'], true);
      expect(data['int'], 42);
      expect(data['double'], 1.5);
      expect(data['string'], 'text');
      expect(data['date'], '2026-01-02T03:04:05+00:00');
      expect(data['uri'], 'https://example.com/a?b=1');
      expect(data['enum'], 'someValue');
      expect(data['big'], '123456789012345678901234567890');

      final nested = data['nested'] as Map<String, Object?>;
      expect(nested['list'], [
        1,
        'two',
        true,
        null,
        {'deep': 'ok'},
      ]);
      expect(
        () => (nested['list'] as List<Object?>).add(1),
        throwsUnsupportedError,
      );
      final deepMap =
          (nested['list'] as List<Object?>)[4] as Map<String, Object?>;
      expect(() => deepMap['x'] = 1, throwsUnsupportedError);
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('handles null and empty data maps', () {
      final omitted = _record();
      expect(omitted.data, isNull);
      expect(omitted.toJson().containsKey('data'), isFalse);

      final empty = _record(data: <String, Object?>{});
      expect(empty.data, isNotNull);
      expect(empty.data, isEmpty);
      expect(empty.toJson().containsKey('data'), isFalse);
      expect(() => empty.data!['x'] = 1, throwsUnsupportedError);
    });

    test('error snapshot has type, message and stack and is immutable', () {
      final record = _record(
        error: 'oops',
        stackTrace: _FakeStackTrace('line1\nline2'),
      );
      final error = record.error!;
      expect(error, {
        'type': 'String',
        'message': 'oops',
        'stack': 'line1\nline2',
      });
      expect(() => error['type'] = 'changed', throwsUnsupportedError);
      expect(record.toJson()['error'], error);

      final decoded =
          jsonDecode(jsonEncode(record.toJson())) as Map<String, Object?>;
      expect(decoded['error'], {
        'type': 'String',
        'message': 'oops',
        'stack': 'line1\nline2',
      });
    });

    test('omits error when absent and skips empty error fields', () {
      final noError = _record();
      expect(noError.error, isNull);
      expect(noError.toJson().containsKey('error'), isFalse);

      final stackOnly = _record(stackTrace: _FakeStackTrace('line'));
      expect(stackOnly.error, isNull);
      expect(stackOnly.toJson().containsKey('error'), isFalse);

      final emptyMessage = _record(error: _EmptyToString());
      expect(emptyMessage.error!.containsKey('message'), isFalse);
      expect(emptyMessage.error!.containsKey('stack'), isFalse);
      expect(emptyMessage.error!['type'], contains('_EmptyToString'));
      expect(emptyMessage.toJson()['error'], isMap);

      final stringEmpty = _record(error: '');
      expect(stringEmpty.error!['type'], 'String');
      expect(stringEmpty.error!.containsKey('message'), isFalse);
      expect(stringEmpty.error!.containsKey('stack'), isFalse);
    });
  });

  group('LogRecord safe serialization', () {
    test('breaks cycles in maps and lists', () {
      final cyclicMap = <String, Object?>{};
      cyclicMap['self'] = cyclicMap;
      final cyclicList = <Object?>[];
      cyclicList.add(cyclicList);
      cyclicMap['list'] = cyclicList;

      final record = _record(data: cyclicMap);
      final data = record.data!;
      expect(data['self'], '[Circular]');
      expect(data['list'], ['[Circular]']);
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('limits nesting depth', () {
      Object? deep = 'leaf';
      for (var i = 0; i < LogRecord.maxDepth + 3; i++) {
        deep = <Object?>[deep];
      }
      final record = _record(data: {'deep': deep});

      expect(record.toJson()['data'].toString(), contains('[MaxDepth]'));
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('limits collection item counts', () {
      final record = _record(
        data: {
          'list': List<Object?>.generate(200, (index) => index),
          'map': <String, Object?>{for (var i = 0; i < 200; i++) 'k$i': i},
        },
      );
      final data = record.data!;
      expect(
        (data['list'] as List<Object?>).length,
        LogRecord.maxCollectionItems,
      );
      expect(
        (data['map'] as Map<String, Object?>).length,
        LogRecord.maxCollectionItems,
      );
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('truncates long strings and message fields', () {
      final record = _record(
        message: _repeat('m', 10000),
        data: {'text': _repeat('x', 10000)},
      );
      final json = record.toJson();
      final message = json['message'] as String;
      expect(message.length, LogRecord.maxMessageLength);
      expect(record.message, message);
      expect(message, endsWith('…'));

      final text = record.data!['text'] as String;
      expect(text.length, LogRecord.maxStringLength);
      expect(text, endsWith('…'));
      expect(() => jsonEncode(json), returnsNormally);
    });

    test('enforces the total data budget', () {
      final payload = <String, Object?>{
        for (var i = 0; i < 20; i++) 'key$i': _repeat('y', 2000),
      };
      final record = _record(data: payload);
      final data = record.data!;

      expect(data, isNotEmpty);
      expect(data.length, lessThan(20));

      var totalChars = 0;
      for (final entry in data.entries) {
        totalChars += entry.key.length;
        totalChars += (entry.value as String).length;
      }
      expect(totalChars, lessThanOrEqualTo(LogRecord.maxDataBudget));
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('converts non-finite doubles to JSON-safe strings', () {
      final record = _record(
        data: {
          'nan': double.nan,
          'inf': double.infinity,
          'negativeInf': double.negativeInfinity,
          'finite': 2.5,
        },
      );
      final data = record.data!;
      expect(data['nan'], 'NaN');
      expect(data['inf'], 'Infinity');
      expect(data['negativeInf'], '-Infinity');
      expect(data['finite'], 2.5);
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('survives bad toString implementations in data and error', () {
      final record = _record(
        data: {'bad': _ThrowingToString()},
        error: _ThrowingToString(),
        stackTrace: _ThrowingStackTrace(),
      );

      expect(record.data!['bad'], contains('_ThrowingToString'));
      expect(record.error!['type'], contains('_ThrowingToString'));
      expect(record.error!.containsKey('stack'), isFalse);
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('never calls an arbitrary toJson method', () {
      final trap = _ToJsonTrap();
      final record = _record(data: {'trap': trap}, error: trap);

      expect(trap.toJsonCalls, 0);
      expect(record.data!['trap'], 'trap-value');
      expect(record.error!['type'], contains('_ToJsonTrap'));
      expect(record.error!['message'], 'trap-value');
      expect(trap.toJsonCalls, 0);
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('limits huge BigInt values', () {
      final big = BigInt.parse(_repeat('9', 10000));
      final record = _record(data: {'big': big});
      final value = record.data!['big'];

      expect(value, isA<String>());
      expect((value as String).length, lessThanOrEqualTo(64));
      expect(value, contains('BigInt'));
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('limits stack lines and total stack length', () {
      final manyLines = List.generate(200, (i) => 'frame $i').join('\n');
      final record = _record(
        error: 'boom',
        stackTrace: _FakeStackTrace(manyLines),
      );
      final stack = record.error!['stack'] as String;
      expect(
        stack.split('\n').length,
        lessThanOrEqualTo(LogRecord.maxStackLines + 1),
      );
      expect(stack, startsWith('frame 0'));
      expect(stack, isNot(contains('frame 199')));
      expect(stack.length, lessThanOrEqualTo(LogRecord.maxStackLength));

      final giant = _record(
        error: 'boom',
        stackTrace: _FakeStackTrace(_repeat('z', 10000)),
      );
      final giantStack = giant.error!['stack'] as String;
      expect(giantStack.length, LogRecord.maxStackLength);
      expect(giantStack, endsWith('…'));
      expect(() => jsonEncode(giant.toJson()), returnsNormally);
    });

    test('normalizes line endings and omits empty stacks', () {
      final crlf = _record(
        error: 'boom',
        stackTrace: _FakeStackTrace('a\r\nb\rc'),
      );
      expect(crlf.error!['stack'], 'a\nb\nc');

      final blank = _record(
        error: 'boom',
        stackTrace: _FakeStackTrace('  \n '),
      );
      expect(blank.error!.containsKey('stack'), isFalse);
    });

    test('truncates long error messages', () {
      final record = _record(error: _repeat('e', 10000));
      final error = record.error!;
      expect(error['type'], 'String');
      expect(
        (error['message'] as String).length,
        LogRecord.maxErrorMessageLength,
      );
      expect(error['message'], endsWith('…'));
      expect(() => jsonEncode(record.toJson()), returnsNormally);
    });

    test('produces JSON round-trippable output', () {
      final record = _record(
        data: {
          'nested': {
            'list': <Object?>[1, true, null, 's'],
          },
        },
        error: 'oops',
      );
      final decoded =
          jsonDecode(jsonEncode(record.toJson())) as Map<String, Object?>;
      expect(decoded['schema'], 1);
      expect(decoded['data'], {
        'nested': {
          'list': [1, true, null, 's'],
        },
      });
      expect(decoded['error'], {'type': 'String', 'message': 'oops'});
    });
  });
}
