import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_archive_reader.dart';
import 'package:nekaido_pre/data/services/manga_libarchive.dart';
import 'package:nekaido_pre/data/services/manga_source.dart';

import 'manga_test_support.dart';

void main() {
  late Directory temp;
  late MangaArchiveRegistry registry;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hialyth_manga_archive_');
    registry = MangaArchiveRegistry(const LocalMangaSourceAccess());
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('CBZ lists images naturally and ignores metadata/non-images', () async {
    final path = '${temp.path}/chapter 1.cbz';
    final bytes = buildCbz({
      'page 10.png': [10],
      'page 2.jpg': [2],
      'notes.txt': [1],
      '__MACOSX/._page 2.jpg': [0],
      'nested/page 1.webp': [1],
      '.hidden.jpg': [0],
    });
    await File(path).writeAsBytes(bytes);

    final pages = await registry.listPages(path, cacheKey: 'cbz');
    expect(pages, ['nested/page 1.webp', 'page 2.jpg', 'page 10.png']);
    expect(
      await registry.readEntry(path, 'page 2.jpg', cacheKey: 'cbz'),
      Uint8List.fromList([2]),
    );
  });

  test(
    'CBR RAR4 lists pages and extracts entries through libarchive',
    () async {
      final path = '${temp.path}/chapter 1.cbr';
      final bytes = buildRar4({
        'page 10.jpg': [10],
        'page 2.png': [2],
        'text.txt': [9],
      });
      await File(path).writeAsBytes(bytes);

      final pages = await registry.listPages(path, cacheKey: 'cbr');
      expect(pages, ['page 2.png', 'page 10.jpg']);
      expect(
        await registry.readEntry(path, 'page 10.jpg', cacheKey: 'cbr'),
        Uint8List.fromList([10]),
      );
    },
  );

  test('RAR archives are read directly without renaming to CBR', () async {
    final path = '${temp.path}/Volume 03.rar';
    await File(path).writeAsBytes(
      buildRar4({
        'Volume 03/Chapter 022/02.png': [22],
        'Volume 03/Chapter 022/01.jpg': [21],
      }),
    );

    expect(await registry.listPages(path, cacheKey: 'rar'), [
      'Volume 03/Chapter 022/01.jpg',
      'Volume 03/Chapter 022/02.png',
    ]);
    expect(
      await registry.readEntry(
        path,
        'Volume 03/Chapter 022/02.png',
        cacheKey: 'rar',
      ),
      Uint8List.fromList([22]),
    );
  });

  test('libarchive decodes RAR5 entries', () {
    final fixture = File('test/fixtures/libarchive_rar5_compressed.rar');
    expect(fixture.existsSync(), isTrue);
    final native = LibArchive();
    final entries = native.listEntries(fixture.path);
    expect(entries.map((entry) => entry.name), contains('test.bin'));
    expect(entries.first.size, 1200);
    final bytes = native.readEntry(fixture.path, 'test.bin');
    expect(bytes.length, 1200);
  });

  test('damaged or unsupported archives report clear errors', () async {
    final damaged = File('${temp.path}/damaged.cbr')
      ..writeAsStringSync('not a rar archive');
    await expectLater(
      registry.listPages(damaged.path, cacheKey: 'bad'),
      throwsA(
        isA<MangaArchiveException>().having(
          (error) => error.message,
          'message',
          contains('RAR archive'),
        ),
      ),
    );

    final badCbz = File('${temp.path}/bad.cbz')..writeAsStringSync('not a zip');
    await expectLater(
      registry.listPages(badCbz.path, cacheKey: 'bad'),
      throwsA(
        isA<MangaArchiveException>().having(
          (error) => error.message,
          'message',
          contains('CBZ archive'),
        ),
      ),
    );

    final unknown = File('${temp.path}/chapter.zip')..writeAsStringSync('x');
    await expectLater(
      registry.listPages(unknown.path, cacheKey: 'bad'),
      throwsA(
        isA<MangaArchiveException>().having(
          (error) => error.message,
          'message',
          contains('Unsupported archive format'),
        ),
      ),
    );

    final missingEntry = File('${temp.path}/valid.cbz');
    await missingEntry.writeAsBytes(
      buildCbz({
        '1.jpg': [1],
      }),
    );
    await expectLater(
      registry.readEntry(missingEntry.path, '2.jpg', cacheKey: 'cbz'),
      throwsA(isA<MangaArchiveException>()),
    );
  });

  test('missing native libarchive fails with a readable exception', () {
    final native = LibArchive(library: DynamicLibrary.process());
    expect(
      () => native.listEntries('/tmp/none.rar'),
      throwsA(isA<MangaArchiveException>()),
    );
  });
}
