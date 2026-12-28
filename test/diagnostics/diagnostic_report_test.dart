import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/diagnostics/diagnostic_report.dart';
import 'package:nekaido_pre/core/logger.dart';

const secret = 'PRIVATE_5af70c';

Map<String, Object?> _entry(String event, {int index = 0}) => {
  'schema': 1,
  'level': 'error',
  'ts': DateTime.utc(2026, 12, 27, 8, 0, index).toIso8601String(),
  'event': event,
  'source': 'private.$secret',
  'message': '/storage/emulated/0/$secret.mkv\nBearer $secret',
  'session': secret,
  'error': {
    'message': 'content://$secret',
    'type': 'FileSystemException',
    'stack': '/home/$secret',
  },
  'data': {
    'animeId': 71826541,
    'rootId': 'content://$secret',
    'operationId': secret,
    'parentOperationId': secret,
    'path': '/home/$secret',
    'title': secret,
    'notes': [secret],
    'malId': 71826541,
    'positionSeconds': 71826541,
    'headers': {'Authorization': secret},
    'durationMs': 45,
    'totalMs': 22.5,
    'stages': {
      'hash': {'calls': 3, 'ms': 1.5, 'query': secret},
      secret: {'ms': 1},
      'listPages': {'ms': secret},
    },
  },
};

Map<String, String> _unzip(DiagnosticReport report) => {
  for (final file in ZipDecoder().decodeBytes(report.bytes, verify: true))
    file.name: utf8.decode(file.content),
};

void main() {
  test(
    'controller events export only known fields in the preview and ZIP',
    () async {
      final dir = Directory.systemTemp.createTempSync('controller_export_');
      addTearDown(() => dir.delete(recursive: true));
      final previous = File('${dir.path}/old.jsonl');
      const examples = {
        'desktop.window.init.failed': {'reason': 'unavailable'},
        'desktop.window.setup.failed': {'reason': 'unsupported'},
        'desktop.window.show.failed': {'reason': 'timeout'},
        'desktop.window.focus.failed': {'reason': 'unknown'},
        'discord.init.failed': {'reason': 'unavailable'},
        'discord.rpc.init.failed': {'reason': 'unknown'},
        'discord.presence.update.failed': {'reason': 'timeout'},
        'discord.presence.clear.failed': {'reason': 'unavailable'},
        'discord.rpc.shutdown.failed': {'reason': 'unknown'},
        'startup.migration.marker.failed': {
          'stage': 'file',
          'reason': 'writeRejected',
        },
        'showcase.presets.add.failed': {'reason': 'writeRejected'},
        'showcase.marker.failed': {'reason': 'writeRejected'},
        'showcase.anime.add.failed': {'reason': 'writeRejected'},
        'showcase.cover.pick.failed': {'reason': 'accessDenied'},
        'showcase.library.clear.failed': {'reason': 'unknown'},
        'showcase.anime.remove.failed': {'reason': 'writeRejected'},
        'manga.page.failed': {
          'operation': 'readPage',
          'stage': 'read',
          'reason': 'corruptEntry',
        },
        'manga.progress.persist.failed': {
          'operation': 'persistProgress',
          'stage': 'repository',
          'reason': 'writeRejected',
        },
        'manga.progress.complete.failed': {
          'operation': 'completeManga',
          'stage': 'reload',
          'reason': 'unavailable',
        },
        'manga.reader.load.failed': {
          'operation': 'openReader',
          'stage': 'load',
          'reason': 'missing',
        },
        'manga.reader.chapter.failed': {
          'operation': 'openChapter',
          'stage': 'prepare',
          'reason': 'unknown',
        },
        'manga.ignore.rollback.failed': {
          'operation': 'mutation',
          'stage': 'rollbackIgnore',
          'reason': 'writeRejected',
        },
        'manga.progress.rollback.failed': {
          'operation': 'mutation',
          'stage': 'rollbackProgress',
          'reason': 'writeRejected',
        },
        'manga.merge.progress.rollback.failed': {
          'operation': 'mutation',
          'stage': 'rollbackProgress',
          'reason': 'writeRejected',
        },
        'anime.scan.failed': {
          'operation': 'scan',
          'stage': 'commit',
          'reason': 'writeRejected',
        },
        'player.progress.save.failed': {
          'operation': 'persistProgress',
          'stage': 'watched',
          'reason': 'writeRejected',
        },
        'player.progress.save.recovered': {
          'operation': 'persistProgress',
          'stage': 'position',
        },
        'player.command.failed': {
          'operation': 'seek',
          'stage': 'command',
          'reason': 'timeout',
        },
        'player.playback.failed': {
          'operation': 'playback',
          'stage': 'backend',
          'reason': 'decode',
        },
        'player.stream.failed': {
          'operation': 'stream',
          'stage': 'position',
          'reason': 'unavailable',
        },
      };
      final records = [
        for (final example in examples.entries) ...[
          {
            ..._entry(example.key),
            'data': {
              ...example.value,
              'path': secret,
              'cause': [secret],
            },
          },
          {
            ..._entry(example.key),
            'data': {
              'operation': secret,
              'stage': {'message': secret},
              'reason': secret,
              'committed': [secret],
            },
          },
        ],
      ];
      previous.writeAsStringSync('${records.map(jsonEncode).join('\n')}\n');
      for (final includePrevious in [false, true]) {
        final report = await DiagnosticReport.create(
          environment: const {},
          summary: const {},
          current: records,
          previousPath: includePrevious ? previous.path : null,
        );
        final files = _unzip(report);
        expect(files, report.files);
        expect(files.toString(), isNot(contains(secret)));
        expect(files.containsKey('logs/previous.jsonl'), includePrevious);
        for (final session in ['current', if (includePrevious) 'previous']) {
          final events = const LineSplitter()
              .convert(files['logs/$session.jsonl']!)
              .map((line) => jsonDecode(line) as Map)
              .toList();
          expect(events, hasLength(examples.length * 2));
          for (final (index, example) in examples.entries.indexed) {
            expect(events[index * 2]['event'], example.key);
            expect(events[index * 2]['data'], example.value);
            expect(events[index * 2 + 1].containsKey('data'), isFalse);
          }
        }
      }
    },
  );

  test('operation fields are closed per event in both sessions', () async {
    final dir = Directory.systemTemp.createTempSync('hialyth_export_');
    addTearDown(() => dir.delete(recursive: true));
    final previous = File('${dir.path}/old.jsonl');
    final records = [
      {
        ..._entry('player.operation.failed'),
        'error': {'type': 'PlaybackException', 'message': secret},
        'data': {
          'operation': 'configureLanguages',
          'stage': 'directory',
          'reason': 'timeout',
        },
      },
      {
        ..._entry('app.startup.error'),
        'data': {
          'operation': 'configureLanguages',
          'stage': [secret],
          'reason': secret,
        },
      },
      {
        ..._entry('metadata.lookup.issue'),
        'data': {
          'provider': 'jikan',
          'stage': 'search',
          'reason': 'rateLimited',
          'headers': [secret],
        },
      },
      {
        ..._entry('metadata.lookup.issue'),
        'data': {
          'provider': secret,
          'stage': [secret],
          'reason': secret,
        },
      },
      {
        ..._entry('manga.scan.failed'),
        'data': {
          'operation': 'scan',
          'stage': 'commit',
          'reason': 'writeRejected',
        },
      },
    ];
    previous.writeAsStringSync('${records.map(jsonEncode).join('\n')}\n');
    final report = await DiagnosticReport.create(
      environment: const {},
      summary: const {},
      current: records,
      previousPath: previous.path,
    );
    final files = _unzip(report);
    expect(files, report.files);
    expect(files.toString(), isNot(contains(secret)));
    for (final session in ['current', 'previous']) {
      final events = const LineSplitter()
          .convert(files['logs/$session.jsonl']!)
          .map((line) => jsonDecode(line) as Map)
          .toList();
      expect(events.first['errorType'], 'PlaybackException');
      expect(events.first['data'], {
        'operation': 'configureLanguages',
        'reason': 'timeout',
      });
      expect(events[1].containsKey('data'), isFalse);
      expect(events[2]['data'], {
        'provider': 'jikan',
        'stage': 'search',
        'reason': 'rateLimited',
      });
      expect(events[3].containsKey('data'), isFalse);
      expect(events.last['data']['stage'], 'commit');
    }
  });

  test(
    'ZIP matches preview and rejects private fields at every depth',
    () async {
      final report = await DiagnosticReport.create(
        environment: const {
          'version': '0.7.4-beta.6',
          'build': 26,
          'sdk': 36,
          'model': 'Example 12',
          'abi': 'arm64-v8a',
          'serial': secret,
          'androidId': secret,
        },
        summary: const {
          'episodes': 14,
          'animeTitles': 2,
          'mangaTitles': secret,
          'account': secret,
          'autoSkip': true,
          'animeScanErrors': [secret],
        },
        current: [
          _entry('player.video.load.failed'),
          _entry('manga.scan.timings', index: 2),
          _entry('app.startup.completed', index: 3),
          _entry('some.$secret', index: 4)..['error'] = {'type': secret},
          _entry('player.mpv.log')..['level'] = secret,
        ],
      );
      final files = _unzip(report);
      expect(report.id, matches(RegExp(r'^[a-f0-9]{12}$')));
      expect(files, report.files);
      expect(
        files.keys,
        unorderedEquals([
          'report.json',
          'environment.json',
          'library-summary.json',
          'performance.json',
          'logs/current.jsonl',
        ]),
      );
      expect(files.toString(), isNot(contains(secret)));
      expect(files.toString(), isNot(contains('71826541')));
      expect(files.toString(), isNot(contains('2026-12-27')));
      expect(jsonDecode(files['library-summary.json']!), {
        'episodes': 14,
        'animeTitles': 2,
      });
      expect(jsonDecode(files['environment.json']!)['autoSkip'], true);
      expect(jsonDecode(files['environment.json']!)['version'], '0.7.4-beta.6');
      final rows = const LineSplitter()
          .convert(files['logs/current.jsonl']!)
          .map(jsonDecode)
          .toList();
      expect(rows, hasLength(4));
      expect(rows.first['errorType'], 'FileSystemException');
      expect(rows.first['data'], {
        'animeId': 'anime_1',
        'rootId': 'root_1',
        'operationId': 'operation_1',
        'parentOperationId': 'operation_1',
      });
      expect(rows[1]['data']['animeId'], rows.first['data']['animeId']);
      expect(rows[1]['offsetMs'], 2000);
      expect(rows.last['errorType'], 'other');
      expect(rows.last['event'], 'unknown');
      final metrics = jsonDecode(files['performance.json']!);
      expect(metrics['manga.scan.timings']['stages']['hash'], {
        'ms': 1.5,
        'calls': 3,
      });
      expect(metrics['app.startup.completed']['durationMs'], 45);
      expect(() => report.files.clear(), throwsUnsupportedError);
      expect(() => report.bytes[0] = 0, throwsUnsupportedError);
    },
  );

  test(
    'previous session is opt-in, bounded and tolerant of partial JSONL',
    () async {
      final dir = Directory.systemTemp.createTempSync('hialyth_export_');
      addTearDown(() => dir.delete(recursive: true));
      addTearDown(AppLog.resetForTests);
      await initLogger(documents: dir);
      expect(AppLog.previousSessionPath, isNull);
      await AppLog.resetForTests();
      await initLogger(documents: dir);
      final previous = File(AppLog.previousSessionPath!);
      final line = jsonEncode(_entry('app.flutter.error'));
      previous.writeAsStringSync(
        '${'x' * 600000}\n$line\nbroken\n{"schema":2}\n{"partial":',
      );
      Future<DiagnosticReport> create({bool include = false}) =>
          DiagnosticReport.create(
            environment: const {},
            summary: const {},
            current: [_entry('app.platform.error')],
            previousPath: include ? previous.path : null,
          );
      final current = await create();
      expect(_unzip(current), isNot(contains('logs/previous.jsonl')));
      final both = await create(include: true);
      expect(both.previousIncluded, isTrue);
      expect(both.id, isNot(current.id));
      final files = _unzip(both);
      expect(jsonDecode(files['report.json']!)['previousPartial'], isTrue);
      expect(both.incomplete, isTrue);
      expect(files.toString(), isNot(contains(secret)));
      expect(
        jsonDecode(files['logs/previous.jsonl']!)['data']['animeId'],
        'anime_1',
      );
      expect(both.eventCount, 2);
      previous.writeAsStringSync('$line\n' * 250);
      expect((await create(include: true)).eventCount, 201);
      previous.deleteSync();
      final missing = await create(include: true);
      expect(missing.previousIncluded, isFalse);
      expect(
        jsonDecode(missing.files['report.json']!)['previous'],
        'unavailable',
      );
    },
  );

  test('empty session still provides a readable report', () async {
    final report = await DiagnosticReport.create(
      environment: const {},
      summary: const {},
      current: const [],
    );
    expect(_unzip(report)['logs/current.jsonl'], '');
    expect(report.eventCount, 0);
  });
}
