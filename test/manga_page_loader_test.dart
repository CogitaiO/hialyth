import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_archive_types.dart';
import 'package:nekaido_pre/data/services/manga_documents.dart';
import 'package:nekaido_pre/data/services/manga_page_loader.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hialyth_manga_loader_');
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  MangaPage filePage(String name, List<int> bytes) {
    final file = File('${temp.path}/$name');
    file.writeAsBytesSync([...testPngBytes, ...bytes]);
    return MangaPage.image(source: file.path);
  }

  test('bounded LRU keeps recent bytes and skips oversized pages', () async {
    final a = filePage('a.jpg', [1, 2, 3, 4]);
    final b = filePage('b.jpg', [5, 6, 7, 8]);
    final c = filePage('c.jpg', [9, 10, 11, 12]);
    final budget = 2 * (testPngBytes.length + 4);
    final loader = MangaPageLoader(
      maxBytes: budget,
      documents: const MangaDocuments(),
    );

    await loader.load(a);
    await loader.load(b);
    expect(loader.cachedEntries, 2);
    expect(loader.cachedBytes, budget);

    // Touch a so b becomes the least recently used entry.
    await loader.load(a);
    await loader.load(c);
    expect(loader.cachedEntries, 2);
    expect(loader.cachedBytes, budget);

    // a is still served from cache even after its source disappears.
    File(a.source).deleteSync();
    expect(await loader.load(a), [...testPngBytes, 1, 2, 3, 4]);

    final huge = filePage('huge.jpg', List.filled(budget, 1));
    expect(await loader.load(huge), hasLength(testPngBytes.length + budget));
    expect(loader.peek(huge), isNull);
    expect(loader.cachedBytes, lessThanOrEqualTo(budget));

    final generation = loader.generation;
    loader.clear();
    expect(loader.generation, generation + 1);
    expect(loader.cachedEntries, 0);
    expect(loader.cachedBytes, 0);

    await loader.dispose();
    await expectLater(loader.load(a), throwsA(isA<Exception>()));
  });

  test('stale in-flight results are not cached after clear', () async {
    final page = filePage('delayed.jpg', [1, 2, 3]);
    final loader = MangaPageLoader(maxBytes: 1024);
    final future = loader.load(page);
    loader.clear();
    expect(await future, [...testPngBytes, 1, 2, 3]);
    // Allow the completion callback to run after clear().
    await Future<void>.delayed(Duration.zero);
    expect(loader.cachedEntries, 0);
    expect(loader.cachedBytes, 0);
  });

  test('chapter changes pin and unpin SAF archive cache keys', () async {
    final calls = <MethodCall>[];
    const channel = MethodChannel('hialyth/android_documents');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    const archiveUri =
        'content://provider/tree/primary%3ALib/document/primary%3ALib%2FTitle%2FVol.cbz';
    final page = MangaPage.archive(source: archiveUri, entry: '1.jpg');
    final loader = MangaPageLoader(documents: const MangaDocuments());
    await loader.beginChapter([page]);

    final pinCalls = calls
        .where((call) => call.method == 'setCachePins')
        .toList();
    expect(pinCalls, isNotEmpty);
    expect((pinCalls.first.arguments as Map)['keys'], [
      mangaStableHash('archive:$archiveUri'),
    ]);
    expect(calls.any((call) => call.method == 'trimCache'), isTrue);

    await loader.dispose();
    final lastPin = calls.where((call) => call.method == 'setCachePins').last;
    expect((lastPin.arguments as Map)['keys'], isEmpty);
  });
}
