import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/core/logging/jsonl_file_sink.dart';
import 'package:nekaido_pre/core/logging/logger_core.dart';

void main() {
  late Directory documents;
  late Directory logs;
  final now = DateTime(2026, 12, 27, 8, 9, 3, 123);

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('hialyth_logger_');
    logs = Directory('${documents.path}/HialythLogs');
  });

  tearDown(() async {
    await AppLog.resetForTests();
    await documents.delete(recursive: true);
  });

  test(
    'concurrent init, startup replay, UTF-8 records and idempotent close',
    () async {
      final memory = MemoryRingSink();
      AppLog.debug('before init', event: 'test.early');
      final first = initLogger(
        documents: documents,
        clock: () => now,
        extraSinks: [memory],
      );
      AppLog.info(
        'Привет\n世界',
        event: 'test.start',
        source: 'tests',
        data: {'n': 2},
      );
      final Future<void> Function() start = initLogger;
      await Future.wait([first, start()]);
      AppLog.warning('retry', event: 'test.retry');
      AppLog.error(
        'failed',
        event: 'test.failed',
        error: StateError('bad'),
        stackTrace: StackTrace.current,
      );
      await AppLog.flush();
      final file = logs.listSync().single as File;
      expect(file.uri.pathSegments.last, 'hialyth-20261227-080903.jsonl');
      final text = utf8.decode(await file.readAsBytes());
      expect(text, endsWith('\n'));
      final rows = const LineSplitter().convert(text).map(jsonDecode).toList();
      expect(rows, memory.records.map((r) => r.toJson()).toList());
      expect(rows.map((r) => r['level']), [
        'debug',
        'info',
        'warning',
        'error',
      ]);
      expect(rows.map((r) => r['session']).toSet(), hasLength(1));
      expect(rows[1], containsPair('message', 'Привет\n世界'));
      expect(rows.last['error']['stack'], isNotEmpty);
      expect(rows.last['ts'], startsWith('2026-12-27T08:09:03.123'));
      expect(AppLog.recent, memory.records);
      await Future.wait([AppLog.close(), AppLog.close()]);
      AppLog.error('after close', event: 'test.late');
      await AppLog.flush();
      expect(await file.readAsString(), text);
    },
  );

  test(
    'one file line per event in submission order across concurrent callers',
    () async {
      await initLogger(documents: documents);
      final submitted = <int>[];
      await Future.wait(
        List.generate(300, (i) async {
          if (i.isEven) await Future<void>.delayed(Duration.zero);
          submitted.add(i);
          AppLog.info('parallel', event: 'test.parallel', data: {'i': i});
        }),
      );
      await AppLog.close();
      final lines = await (logs.listSync().single as File).readAsLines();
      expect(lines.map((line) => jsonDecode(line)['data']['i']), submitted);
      expect(AppLog.recent.map((r) => r.data!['i']), submitted.skip(100));
    },
  );

  test(
    'rotate owned sessions only and keep same-second launches separate',
    () async {
      await logs.create();
      final old = Directory('${documents.path}/NekaidoLogs')..createSync();
      final legacy = File('${old.path}/log.txt')..writeAsStringSync('legacy');
      final unrelated = File('${logs.path}/report.jsonl')
        ..writeAsStringSync('keep');
      for (var day = 10; day < 23; day++) {
        File('${logs.path}/hialyth-202612$day-000000.jsonl').createSync();
      }
      for (var i = 0; i < 2; i++) {
        await initLogger(documents: documents, clock: () => now);
        AppLog.info('launch $i', event: 'test.launch');
        await AppLog.resetForTests();
      }
      final owned = logs
          .listSync()
          .whereType<File>()
          .where((f) => f.path != unrelated.path)
          .toList();
      expect(owned, hasLength(10));
      expect(owned.any((f) => f.path.contains('20261214')), isFalse);
      expect(owned.any((f) => f.path.contains('20261215')), isTrue);
      final launches = owned
          .where((f) => f.path.contains('20261227'))
          .map((f) => jsonDecode(f.readAsStringSync()))
          .toList();
      expect(
        launches.map((r) => r['message']),
        unorderedEquals(['launch 0', 'launch 1']),
      );
      expect(launches.map((r) => r['session']).toSet(), hasLength(2));
      expect(legacy.readAsStringSync(), 'legacy');
      expect(old.listSync(), hasLength(1));
      expect(unrelated.readAsStringSync(), 'keep');
    },
  );

  test('startup replay accounts for overwritten history', () async {
    for (var i = 0; i < 215; i++) {
      AppLog.info('$i', event: 'test.early');
    }
    await initLogger(documents: documents);
    await AppLog.close();
    final lines = await (logs.listSync().single as File).readAsLines();
    expect(lines, hasLength(201));
    expect(jsonDecode(lines.first)['message'], '15');
    expect(jsonDecode(lines.last)['event'], 'logger.startup.overflow');
    expect(jsonDecode(lines.last)['data']['dropped'], 15);
  });

  test('clock rollback retains the immediately preceding session', () async {
    for (var i = 0; i < 13; i++) {
      await initLogger(
        documents: documents,
        clock: () => now.subtract(Duration(hours: i)),
      );
      if (i > 0) {
        final last = File(AppLog.previousSessionPath!);
        expect(
          jsonDecode(await last.readAsString())['message'],
          'launch ${i - 1}',
        );
      }
      AppLog.info('launch $i', event: 'test.launch');
      await AppLog.resetForTests();
    }
    expect(logs.listSync(), hasLength(10));
  });

  test('concurrent file opens allocate independent session files', () async {
    final sinks = await Future.wait([
      JsonlFileSink.open(documents, now),
      JsonlFileSink.open(documents, now),
    ]);
    for (var i = 0; i < sinks.length; i++) {
      await sinks[i].write(_record(i));
      await sinks[i].close();
    }
    expect(
      logs.listSync().whereType<File>().map(
        (file) => jsonDecode(file.readAsStringSync())['message'],
      ),
      unorderedEquals(['0', '1']),
    );
  });

  test('a linked log directory cannot redirect writes or cleanup', () async {
    if (Platform.isWindows) return; // Link creation can require elevation.
    final old = Directory('${documents.path}/NekaidoLogs')..createSync();
    for (var i = 10; i < 21; i++) {
      File('${old.path}/hialyth-202612$i-000000.jsonl').createSync();
    }
    Link(logs.path).createSync(old.path);
    await initLogger(documents: documents);
    AppLog.info('still captured', event: 'test.link');
    await AppLog.close();
    expect(AppLog.recent.first.event, 'logger.sink.failed');
    expect(AppLog.recent.last.message, 'still captured');
    expect(old.listSync(), hasLength(11));
    expect(
      old.listSync().whereType<File>().every((f) => f.lengthSync() == 0),
      isTrue,
    );
  });

  test(
    'directory and adapter failures leave memory and viewer operational',
    () async {
      File(logs.path).createSync();
      final printed = <String?>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message);
      addTearDown(() => debugPrint = original);
      final memory = MemoryRingSink();
      await initLogger(documents: documents, extraSinks: [_Broken(), memory]);
      final viewer = talker.stream.firstWhere(
        (r) => r.message == 'still working',
      );
      AppLog.warning('a', event: 'test.first');
      AppLog.error(
        'still working',
        event: 'test.second',
        error: ArgumentError('invalid'),
        stackTrace: StackTrace.current,
      );
      await AppLog.close();
      expect(
        memory.records.where((r) => r.event == 'logger.sink.failed'),
        hasLength(2),
      );
      expect(
        memory.records
            .where((r) => r.event.startsWith('test.'))
            .map((r) => r.message),
        ['a', 'still working'],
      );
      final item = await viewer;
      expect(item.logLevel?.name, 'error');
      expect(item.exception.toString(), contains('invalid'));
      expect(item.stackTrace, isNotNull);
      expect(
        printed,
        containsAll([
          contains('File logging unavailable'),
          contains('adapter'),
          contains('test.second'),
        ]),
      );
    },
  );

  test('a broken fallback cannot poison queued writes or flush', () async {
    final memory = MemoryRingSink();
    final core = LoggerCore([
      _Broken(),
      memory,
    ], onFailure: (_) => throw StateError('fallback error'));
    core.add(_record(1));
    core.add(_record(2));
    await core.close();
    expect(memory.records.map((r) => r.message), ['1', '2']);
  });

  test(
    'stalled adapter is retired without overlapping writes or blocking close',
    () async {
      final gate = _Gate();
      final memory = MemoryRingSink();
      final failures = <String>[];
      final core = LoggerCore(
        [gate, memory],
        onFailure: failures.add,
        sinkTimeout: const Duration(milliseconds: 20),
      );
      core.add(_record(1));
      core.add(_record(2));
      await core.close();
      expect(memory.records.map((r) => r.message), ['1', '2']);
      expect(failures, hasLength(1));
      expect(gate.calls, 1);
      expect(gate.closed, isFalse);
      gate.done.complete();
      await Future<void>.delayed(Duration.zero);
      expect(gate.closed, isTrue);
    },
  );

  test(
    'bounded queue reserves space for errors and reports dropped events',
    () async {
      final memory = MemoryRingSink();
      final core = LoggerCore([memory], onFailure: fail, capacity: 8);
      for (var i = 0; i < 20; i++) {
        core.add(_record(i));
      }
      core.add(_record(20, LogLevel.error));
      await core.close();
      expect(memory.records, hasLength(9));
      expect(memory.records[7].level, LogLevel.error);
      expect(memory.records.last.event, 'logger.queue.overflow');
      expect(memory.records.last.data!['dropped'], 13);
    },
  );
}

LogRecord _record(int index, [LogLevel level = LogLevel.debug]) => LogRecord(
  timestamp: DateTime.now(),
  level: level,
  event: 'test.message',
  session: 'session',
  source: 'test',
  message: '$index',
);

class _Broken extends LogSink {
  @override
  void write(LogRecord record) => throw StateError('adapter error');
}

class _Gate extends LogSink {
  final done = Completer<void>();
  int calls = 0;
  bool closed = false;

  @override
  Future<void> write(LogRecord record) {
    calls++;
    return done.future;
  }

  @override
  void close() => closed = true;
}
