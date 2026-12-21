import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_progress_saver.dart';

void main() {
  setUp(MangaProgressSaver.resetSessions);

  test('debounces rapid page turns and flush writes the latest position',
      () async {
    final writes = <(int, int, int)>[];
    final saver = MangaProgressSaver(
      delay: const Duration(milliseconds: 25),
      writer: (mangaId, chapter, page) async {
        writes.add((mangaId, chapter, page));
      },
    )..bind(7);

    saver.schedule(0, 1);
    saver.schedule(0, 2);
    saver.schedule(1, 0);
    expect(writes, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(writes, [(7, 1, 0)]);

    saver.schedule(1, 4);
    await saver.flush();
    expect(writes, [(7, 1, 0), (7, 1, 4)]);

    saver.schedule(1, 5);
    await saver.dispose();
    expect(writes, [(7, 1, 0), (7, 1, 4), (7, 1, 5)]);
  });

  test('serializes writes and never overwrites newer progress with stale data',
      () async {
    final events = <String>[];
    final firstStarted = Completer<void>();
    final releaseFirst = Completer<void>();
    final saver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      writer: (mangaId, chapter, page) async {
        events.add('start:$chapter:$page');
        if (chapter == 0) {
          firstStarted.complete();
          await releaseFirst.future;
        }
        events.add('end:$chapter:$page');
      },
    )..bind(9);

    saver.schedule(0, 1);
    final firstFlush = saver.flush();
    await firstStarted.future;
    saver.schedule(1, 2);
    final secondFlush = saver.flush();
    releaseFirst.complete();
    await Future.wait([firstFlush, secondFlush]);

    expect(events, ['start:0:1', 'end:0:1', 'start:1:2', 'end:1:2']);
  });

  test('a newer reader session makes an older session stale', () async {
    final oldWrites = <(int, int)>[];
    final newWrites = <(int, int)>[];
    final oldSaver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      writer: (mangaId, chapter, page) async {
        oldWrites.add((chapter, page));
      },
    )..bind(11);
    oldSaver.schedule(0, 5);

    final newSaver = MangaProgressSaver(
      delay: const Duration(hours: 1),
      writer: (mangaId, chapter, page) async {
        newWrites.add((chapter, page));
      },
    )..bind(11);
    newSaver.schedule(1, 2);

    await oldSaver.flush();
    await oldSaver.dispose();
    expect(oldWrites, isEmpty);

    await newSaver.flush();
    expect(newWrites, [(1, 2)]);
  });
}
