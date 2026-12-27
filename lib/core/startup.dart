import 'dart:async';

import 'logger.dart';
import 'operation.dart';

enum StartupStage {
  logging,
  media,
  desktop,
  preferences,
  defaults,
  directory,
  animeDatabase,
  normalization,
  mangaDatabase,
  showcase,
  application,
}

/// One owner for process-lifetime resources. A successful step transfers
/// its result to the next step exactly once, including across retries.
final class Startup {
  Startup(
    Map<StartupStage, FutureOr<void> Function()> steps, {
    required this.onWaiting,
    this.slowAfter = const Duration(seconds: 10),
  }) : _remaining = Map.of(steps);

  final Map<StartupStage, FutureOr<void> Function()> _remaining;
  final void Function(StartupStage) onWaiting;
  final Duration slowAfter;
  OperationAttempt? _last;
  Future<OperationOutcome<void>>? _running;

  Future<OperationOutcome<void>> run() => _running ??= Future.microtask(_run);

  Future<OperationOutcome<void>> _run() async {
    final attempt = _last = OperationAttempt('startup', retryOf: _last);
    final clock = Stopwatch()..start();
    AppLog.info(
      'Application starting',
      event: 'app.startup.started',
      data: attempt.fields,
    );
    while (_remaining.isNotEmpty) {
      final stage = _remaining.keys.first;
      // Timing out a Future cannot cancel a database open or a transaction.
      // Show recovery information while retaining exclusive ownership.
      final timer = Timer(slowAfter, () {
        AppLog.warning(
          'Startup still pending',
          event: 'app.startup.waiting',
          data: {
            ...attempt.fields,
            'stage': stage.name,
            'durationMs': clock.elapsedMilliseconds,
          },
        );
        onWaiting(stage);
      });
      try {
        await _remaining[stage]!();
        _remaining.remove(stage);
      } catch (error, stack) {
        final failure = OperationFailure(attempt, stage.name, error, stack);
        AppLog.error(
          'Critical startup error',
          event: 'app.startup.error',
          data: {...failure.fields, 'durationMs': clock.elapsedMilliseconds},
          error: failure.cause,
          stackTrace: failure.stack,
        );
        _running = null;
        return failure;
      } finally {
        timer.cancel();
      }
    }
    AppLog.info(
      'Application initialized',
      event: 'app.startup.completed',
      data: {...attempt.fields, 'durationMs': clock.elapsedMilliseconds},
    );
    return const Applied<void>(null);
  }
}
