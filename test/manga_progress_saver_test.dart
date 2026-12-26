import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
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
      },
    )..bind(11);
    oldSaver.schedule('ch1', 0, 5);

    final newSaver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      writer: (mangaId, chapterKey, chapter, page) async {
        newWrites.add((chapterKey, page));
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
      },
    )..bind(15);

    saver.schedule('ch1', 0, 3);
    await saver.flush();
    expect(writes, isEmpty);

    shouldFail = false;
    saver.schedule('ch1', 0, 4);
    await saver.flush();
    expect(writes, [('ch1', 4)]);
  });
}
