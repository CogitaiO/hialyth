import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/diagnostics/diagnostic_report.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/core/startup.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RejectDefaults extends Fake implements SharedPreferences {
  @override
  Object? get(String key) => null;
  @override
  Set<String> getKeys() => {};
  @override
  Future<bool> setString(String key, String value) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(AppLog.resetForTests);

  test('retry resumes at the failed step, preserves cause and aliases both attempts', () async {
    await initLogger(fileLogging: false);
    const error = PathAccessException('/PrivateTitle', OSError('denied', 13));
    final stages = <String>[];
    var fail = true;
    final startup = Startup({
      StartupStage.animeDatabase: () => stages.add('open'),
      StartupStage.normalization: () async {
        stages.add('normalize');
        if (fail) throw error;
      },
      StartupStage.application: () => stages.add('app'),
    }, onWaiting: (_) => failTest());
    final first = startup.run();
    expect(startup.run(), same(first));
    final failure = await first as OperationFailure;
    expect(failure.cause, same(error));
    expect(failure.stack.toString(), contains('startup_test.dart'));
    expect(failure.reason, FailureReason.accessDenied);
    fail = false;
    final second = startup.run();
    expect(startup.run(), same(second));
    expect(await second, isA<Applied<void>>());
    expect(startup.run(), same(second));
    expect(stages, ['open', 'normalize', 'normalize', 'app']);
    await AppLog.flush();
    final report = await DiagnosticReport.create(
      environment: const {},
      summary: const {},
      current: AppLog.recent.map((e) => e.toJson()).toList(),
    );
    expect(report.files.toString(), isNot(contains('PrivateTitle')));
    expect(report.files.toString(), isNot(contains(failure.attempt.id)));
    final events = const LineSplitter()
        .convert(report.files['logs/current.jsonl']!)
        .map((line) => jsonDecode(line) as Map)
        .toList();
    expect(events.map((e) => e['event']), [
      'app.startup.started',
      'app.startup.error',
      'app.startup.started',
      'app.startup.completed',
    ]);
    expect(events[1]['data']['stage'], 'normalization');
    expect(events[1]['data']['reason'], 'accessDenied');
    expect(events[1]['data']['operationId'], 'operation_1');
    expect(events[2]['data']['parentOperationId'], 'operation_1');
    expect(events[3]['data']['operationId'], 'operation_2');
  });

  test('slow second open remains exclusive until it settles', () async {
    final gate = Completer<void>();
    final waiting = Completer<StartupStage>();
    var opens = 0;
    var launches = 0;
    final startup = Startup(
      {
        StartupStage.mangaDatabase: () {
          opens++;
          return gate.future;
        },
        StartupStage.application: () {
          launches++;
        },
      },
      slowAfter: Duration.zero,
      onWaiting: waiting.complete,
    );
    final first = startup.run();
    expect(await waiting.future, StartupStage.mangaDatabase);
    expect(startup.run(), same(first));
    expect(launches, 0);
    gate.complete();
    await first;
    await startup.run();
    expect((opens, launches), (1, 1));
    await AppLog.flush();
    expect(AppLog.recent.map((r) => r.event), [
      'app.startup.started',
      'app.startup.waiting',
      'app.startup.completed',
    ]);
  });

  test('a rejected startup default is not acknowledged', () async {
    final result = await Startup({
      StartupStage.defaults: PreferencesStore(_RejectDefaults())
          .ensureMetadataSourceDefaults,
    }, onWaiting: (_) => failTest()).run();
    expect((result as OperationFailure).reason, FailureReason.writeRejected);
  });

  testWidgets(
    'a pending database open exposes the stage and Android diagnostics, not another retry',
    (tester) async {
      await tester.pumpWidget(
        const StartupErrorApp(stage: StartupStage.mangaDatabase),
      );
      await tester.pumpAndSettle();
      expect(find.text('Opening the manga library'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Create diagnostic report'), findsOneWidget);
    },
  );
}

Never failTest() => fail('Unexpected startup delay');
