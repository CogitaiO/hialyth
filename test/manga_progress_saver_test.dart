import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/services/manga_progress_saver.dart';

void main() {
  setUp(MangaProgressSaver.resetSessions);

  test(
    'debounces rapid page turns and flush writes the latest position',
    () async {
      final writes = <(int, String, int, int)>[];
      final saver = MangaProgressSaver(
        delay: const Duration(milliseconds: 25),
        writer: (mangaId, chapterKey, chapter, page) async {
          writes.add((mangaId, chapterKey, chapter, page));
          return const MangaProgressWriteResult.saved();
        },
      )..bind(7);

      saver.schedule('ch1', 0, 1);
      saver.schedule('ch1', 0, 2);
      saver.schedule('ch2', 1, 0);
      expect(writes, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(writes, [(7, 'ch2', 1, 0)]);

      saver.schedule('ch2', 1, 4);
      await saver.flush();
      expect(writes, [(7, 'ch2', 1, 0), (7, 'ch2', 1, 4)]);

      saver.schedule('ch2', 1, 5);
      await saver.dispose();
      expect(writes, [(7, 'ch2', 1, 0), (7, 'ch2', 1, 4), (7, 'ch2', 1, 5)]);
    },
  );

  test(
    'serializes writes and never overwrites newer progress with stale data',
    () async {
      final events = <String>[];
      final firstStarted = Completer<void>();
      final releaseFirst = Completer<void>();
      final saver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        writer: (mangaId, chapterKey, chapter, page) async {
          events.add('start:$chapterKey:$chapter:$page');
          if (chapter == 0) {
            firstStarted.complete();
            await releaseFirst.future;
          }
          events.add('end:$chapterKey:$chapter:$page');
          return const MangaProgressWriteResult.saved();
        },
      )..bind(9);

      saver.schedule('ch1', 0, 1);
      final firstFlush = saver.flush();
      await firstStarted.future;
      saver.schedule('ch2', 1, 2);
      final secondFlush = saver.flush();
      releaseFirst.complete();
      await Future.wait([firstFlush, secondFlush]);

      expect(events, [
        'start:ch1:0:1',
        'end:ch1:0:1',
        'start:ch2:1:2',
        'end:ch2:1:2',
      ]);
    },
  );

  test('a newer reader session makes an older session stale', () async {
    final oldWrites = <(String, int)>{};
    final newWrites = <(String, int)>{};
    final oldSaver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      writer: (mangaId, chapterKey, chapter, page) async {
        oldWrites.add((chapterKey, page));
        return const MangaProgressWriteResult.saved();
      },
    )..bind(11);
    oldSaver.schedule('ch1', 0, 5);

    final newSaver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      writer: (mangaId, chapterKey, chapter, page) async {
        newWrites.add((chapterKey, page));
        return const MangaProgressWriteResult.saved();
      },
    )..bind(11);
    newSaver.schedule('ch2', 1, 2);

    await oldSaver.flush();
    await oldSaver.dispose();
    expect(oldWrites, isEmpty);

    await newSaver.flush();
    expect(newWrites, {('ch2', 2)});
  });

  test('writer error does not wedge the serialization chain', () async {
    var shouldFail = true;
    final writes = <(String, int)>[];
    final saver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      writer: (mangaId, chapterKey, chapter, page) async {
        if (shouldFail) throw StateError('disk busy');
        writes.add((chapterKey, page));
        return const MangaProgressWriteResult.saved();
      },
    )..bind(15);

    saver.schedule('ch1', 0, 3);
    await saver.flush();
    expect(writes, isEmpty);
    expect(saver.hasPendingWrite, isTrue);
    expect(saver.hasUnsavedProgress, isTrue);

    shouldFail = false;
    saver.schedule('ch1', 0, 4);
    await saver.flush();
    expect(writes, [('ch1', 4)]);
    expect(saver.hasPendingWrite, isFalse);
  });

  test(
    'failed write stays pending until an explicit flush without a new turn',
    () async {
      var attempts = 0;
      final writes = <(String, int)>[];
      final failures = <MangaProgressSaveFailure>[];
      final saver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        onFailure: failures.add,
        writer: (mangaId, chapterKey, chapter, page) async {
          attempts++;
          if (attempts == 1) throw StateError('disk busy');
          writes.add((chapterKey, page));
          return const MangaProgressWriteResult.saved();
        },
      )..bind(17);

      saver.schedule('ch1', 0, 3);
      await saver.flush();
      expect(writes, isEmpty);
      expect(failures.single.stage, MangaProgressSaveStage.primary);
      expect(failures.single.reason.name, 'unknown');
      expect(saver.hasPendingWrite, isTrue);
      expect(saver.hasUnsavedProgress, isTrue);
      expect(MangaProgressSaver.pendingFor(17)?.page, 3);

      await saver.flush();
      expect(attempts, 2);
      expect(writes, [('ch1', 3)]);
      expect(saver.hasPendingWrite, isFalse);
      expect(saver.hasUnsavedProgress, isFalse);
      expect(MangaProgressSaver.pendingFor(17), isNull);
    },
  );

  test(
    'dispose retries the failed position when no newer turn exists',
    () async {
      var attempts = 0;
      final writes = <(String, int)>[];
      final saver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        writer: (mangaId, chapterKey, chapter, page) async {
          attempts++;
          if (attempts == 1) throw StateError('disk busy');
          writes.add((chapterKey, page));
          return const MangaProgressWriteResult.saved();
        },
      )..bind(19);

      saver.schedule('ch2', 1, 4);
      await saver.flush();
      expect(saver.hasPendingWrite, isTrue);

      await saver.dispose();
      expect(attempts, 2);
      expect(writes, [('ch2', 4)]);
      expect(saver.hasPendingWrite, isFalse);

      await saver.dispose();
      saver.schedule('ch2', 1, 5);
      await saver.flush();
      expect(attempts, 2);
    },
  );

  test(
    'overlapping new turn survives a failed in-flight write and keeps order',
    () async {
      final events = <String>[];
      final accepted = <(String, int)>[];
      final firstStarted = Completer<void>();
      final releaseFirst = Completer<void>();
      final saver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        writer: (mangaId, chapterKey, chapter, page) async {
          events.add('start:$chapterKey:$page');
          if (page == 1) {
            firstStarted.complete();
            await releaseFirst.future;
            events.add('fail:$chapterKey:$page');
            throw StateError('disk busy');
          }
          events.add('end:$chapterKey:$page');
          accepted.add((chapterKey, page));
          return const MangaProgressWriteResult.saved();
        },
      )..bind(21);

      saver.schedule('ch1', 0, 1);
      final firstFlush = saver.flush();
      await firstStarted.future;
      saver.schedule('ch1', 0, 2);
      final secondFlush = saver.flush();
      releaseFirst.complete();
      await Future.wait([firstFlush, secondFlush]);

      expect(events, ['start:ch1:1', 'fail:ch1:1', 'start:ch1:2', 'end:ch1:2']);
      expect(accepted, [('ch1', 2)]);
      expect(saver.hasPendingWrite, isFalse);
    },
  );

  test('a superseded queued write never reaches the writer', () async {
    final events = <String>[];
    final firstStarted = Completer<void>();
    final releaseFirst = Completer<void>();
    final saver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      writer: (mangaId, chapterKey, chapter, page) async {
        events.add('start:$chapterKey:$page');
        if (page == 1) {
          firstStarted.complete();
          await releaseFirst.future;
        }
        events.add('end:$chapterKey:$page');
        return const MangaProgressWriteResult.saved();
      },
    )..bind(22);

    saver.schedule('ch1', 0, 1);
    final firstFlush = saver.flush();
    await firstStarted.future;
    saver.schedule('ch1', 0, 2);
    final supersededFlush = saver.flush();
    saver.schedule('ch1', 0, 3);
    releaseFirst.complete();
    await Future.wait([firstFlush, supersededFlush]);

    expect(events, ['start:ch1:1', 'end:ch1:1']);
    expect(saver.hasPendingWrite, isTrue);
    await saver.flush();
    expect(events, ['start:ch1:1', 'end:ch1:1', 'start:ch1:3', 'end:ch1:3']);
    expect(saver.hasPendingWrite, isFalse);
  });

  test('distinguishes primary and preference-mirror failures', () async {
    final failures = <MangaProgressSaveFailure>[];
    var mirrorBroken = true;
    final writes = <(String, int)>[];
    final saver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      onFailure: failures.add,
      writer: (mangaId, chapterKey, chapter, page) async {
        if (mirrorBroken) {
          return const MangaProgressWriteResult.mirrorFailed(WriteRejected());
        }
        writes.add((chapterKey, page));
        return const MangaProgressWriteResult.saved();
      },
    )..bind(23);

    saver.schedule('ch1', 0, 2);
    await saver.flush();
    expect(failures.single.stage, MangaProgressSaveStage.mirror);
    expect(failures.single.reason.name, 'writeRejected');
    expect(saver.hasPendingWrite, isTrue);
    expect(saver.lastFailureStage, MangaProgressSaveStage.mirror);

    mirrorBroken = false;
    await saver.flush();
    expect(writes, [('ch1', 2)]);
    expect(saver.hasPendingWrite, isFalse);
  });

  test(
    'retry attempts are bounded until a newer position is scheduled',
    () async {
      var attempts = 0;
      final failures = <MangaProgressSaveFailure>[];
      final saver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        maxAttempts: 3,
        onFailure: failures.add,
        writer: (mangaId, chapterKey, chapter, page) async {
          attempts++;
          if (page == 1) throw StateError('disk busy');
          return const MangaProgressWriteResult.saved();
        },
      )..bind(25);

      saver.schedule('ch1', 0, 1);
      for (var i = 0; i < 5; i++) {
        await saver.flush();
      }
      expect(attempts, 3);
      expect(failures, hasLength(3));
      expect(saver.hasPendingWrite, isTrue);
      expect(saver.hasUnsavedProgress, isTrue);

      saver.schedule('ch1', 0, 2);
      await saver.flush();
      expect(attempts, 4);
      expect(saver.hasPendingWrite, isFalse);
    },
  );

  test('explicit retry resets a bounded failure budget', () async {
    var attempts = 0;
    var shouldFail = true;
    final saved = <int>[];
    final saver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      maxAttempts: 2,
      writer: (mangaId, chapterKey, chapter, page) async {
        attempts++;
        if (shouldFail) throw StateError('disk busy');
        saved.add(page);
        return const MangaProgressWriteResult.saved();
      },
    )..bind(24);

    saver.schedule('ch1', 0, 3);
    await saver.flush();
    await saver.flush();
    await saver.flush();
    expect(attempts, 2);
    expect(saver.hasPendingWrite, isTrue);

    shouldFail = false;
    await saver.retry();
    expect(attempts, 3);
    expect(saved, [3]);
    expect(saver.hasPendingWrite, isFalse);
  });

  test(
    'immediate reopen drains an in-flight write without duplicating it',
    () async {
      final writes = <(String, int)>[];
      final started = Completer<void>();
      final release = Completer<void>();
      final oldSaver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        writer: (mangaId, chapterKey, chapter, page) async {
          started.complete();
          await release.future;
          writes.add((chapterKey, page));
          return const MangaProgressWriteResult.saved();
        },
      )..bind(27);
      oldSaver.schedule('ch1', 0, 5);
      final oldFlush = oldSaver.flush();
      await started.future;

      final newSaver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        writer: (mangaId, chapterKey, chapter, page) async {
          writes.add((chapterKey, page));
          return const MangaProgressWriteResult.saved();
        },
      )..bind(27);
      final newFlush = newSaver.flush();
      release.complete();
      await Future.wait([oldFlush, newFlush, oldSaver.dispose()]);

      expect(writes, [('ch1', 5)]);
      expect(newSaver.hasPendingWrite, isFalse);
      expect(MangaProgressSaver.pendingFor(27), isNull);
    },
  );

  test(
    'immediate reopen retries a failed position in the new session',
    () async {
      final oldWrites = <(String, int)>[];
      final newWrites = <(String, int)>[];
      final oldSaver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        writer: (mangaId, chapterKey, chapter, page) async {
          oldWrites.add((chapterKey, page));
          throw StateError('disk busy');
        },
      )..bind(29);
      oldSaver.schedule('ch3', 2, 7);
      await oldSaver.flush();
      expect(oldWrites, [('ch3', 7)]);

      final newSaver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        writer: (mangaId, chapterKey, chapter, page) async {
          newWrites.add((chapterKey, page));
          return const MangaProgressWriteResult.saved();
        },
      )..bind(29);
      expect(MangaProgressSaver.pendingFor(29)?.chapterKey, 'ch3');
      await newSaver.flush();
      await oldSaver.dispose();

      expect(newWrites, [('ch3', 7)]);
      expect(newSaver.hasPendingWrite, isFalse);
    },
  );

  test(
    'drain flushes an active pending position and waits for its chain',
    () async {
      var writes = 0;
      final saver = MangaProgressSaver(
        delay: const Duration(hours: 1),
        writer: (mangaId, chapterKey, chapter, page) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          writes++;
          return const MangaProgressWriteResult.saved();
        },
      )..bind(31);
      saver.schedule('ch1', 0, 2);

      await MangaProgressSaver.drain(31);
      expect(writes, 1);
      expect(saver.hasPendingWrite, isFalse);
    },
  );
}
