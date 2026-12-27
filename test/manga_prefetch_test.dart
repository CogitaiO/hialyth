import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_page_loader.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('hialyth_prefetch_');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  MangaPage filePage(String name, List<int> bytes) {
    final file = File('${temp.path}/$name')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync([...testPngBytes, ...bytes]);
    return MangaPage.image(source: file.path);
  }

  test('prefetch warms neighbors and obeys the memory budget', () async {
    final a = filePage('a.jpg', [1, 2, 3, 4]);
    final b = filePage('b.jpg', [5, 6, 7, 8]);
    final c = filePage('c.jpg', [9, 10, 11, 12]);
    final budget = 2 * (testPngBytes.length + 4);
    final loader = MangaPageLoader(maxBytes: budget);

    await loader.prefetchPages([a, b, c]);
    expect(loader.peek(a), isNotNull);
    expect(loader.peek(b), isNotNull);
    expect(loader.peek(c), isNull);
    expect(loader.cachedBytes, lessThanOrEqualTo(budget));

    // Retrieving a prefetched page does not need to hit the file system.
    File(a.source).deleteSync();
    expect(await loader.load(a), [...testPngBytes, 1, 2, 3, 4]);
    await loader.dispose();
  });

  test('prefetch failures stay silent and Retry can recover', () async {
    final missing = MangaPage.image(source: '${temp.path}/missing.jpg');
    final loader = MangaPageLoader(maxBytes: 1024);

    await loader.prefetchPages([missing]);
    expect(loader.peek(missing), isNull);

    File(missing.source).writeAsBytesSync(testPngBytes);
    expect(await loader.load(missing), testPngBytes);
    expect(loader.peek(missing), testPngBytes);
    await loader.dispose();
  });

  test(
    'next chapter first page survives switch and clears on cancel',
    () async {
      final current = filePage('current.jpg', [1, 2]);
      final next = filePage('next.jpg', [3, 4, 5, 6]);
      final loader = MangaPageLoader(maxBytes: 1024);
      await loader.beginChapter([current]);
      expect(await loader.load(current), [...testPngBytes, 1, 2]);

      await loader.prefetchNextChapter(next);
      expect(loader.nextChapterCachedBytes, testPngBytes.length + 4);
      await loader.beginChapter([next]);
      expect(loader.peek(next), [...testPngBytes, 3, 4, 5, 6]);
      File(next.source).deleteSync();
      expect(await loader.load(next), [...testPngBytes, 3, 4, 5, 6]);

      // Clearing cancels buffered next-chapter bytes.
      final third = filePage('third.jpg', [9, 9, 9, 9]);
      await loader.prefetchNextChapter(third);
      loader.clear();
      expect(loader.nextChapterCachedBytes, 0);
      await loader.beginChapter([third]);
      expect(loader.peek(third), isNull);
      await loader.dispose();
    },
  );

  test('assembled pages fall back through alternative sources', () async {
    final fallback = filePage('fallback.jpg', [4, 4, 4]);
    final page = MangaPage.image(source: '${temp.path}/gone.jpg')
      ..alternatives = [MangaPageSource.from(source: fallback.source)];
    final loader = MangaPageLoader(maxBytes: 1024);
    expect(await loader.load(page), [...testPngBytes, 4, 4, 4]);
    expect(loader.peek(page), [...testPngBytes, 4, 4, 4]);
    await loader.dispose();
  });

  test('next chapter buffer stays inside total memory budget', () async {
    final current = filePage('one.jpg', [1, 1, 1, 1]);
    final next = filePage('two.jpg', [2, 2, 2, 2]);
    final budget = testPngBytes.length + 4;
    final loader = MangaPageLoader(maxBytes: budget);
    await loader.prefetchNextChapter(next);
    expect(loader.nextChapterCachedBytes, budget);
    await loader.load(current);
    expect(
      loader.cachedBytes + loader.nextChapterCachedBytes,
      lessThanOrEqualTo(budget),
    );
    await loader.dispose();
  });
}
