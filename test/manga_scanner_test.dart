import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/data/services/manga_source.dart';

import 'manga_test_support.dart';

File _write(String path, [List<int>? bytes]) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes ?? [1]);
  return file;
}

class _FakeSafSource implements MangaSourceAccess {
  _FakeSafSource({required this.tree, required this.files});

  final MangaDocumentTree tree;
  final Map<String, Uint8List> files;
  final List<String> reads = [];

  @override
  bool isLocalLocation(String location) => false;

  @override
  Future<MangaDocumentTree?> scanTree(String root) async => tree;

  @override
  Future<Uint8List> readBytes(
    String location, {
    required String cacheKey,
  }) async {
    reads.add(location);
    final bytes = files[location];
    if (bytes == null) {
      throw MangaSourceException('Missing $location');
    }
    return bytes;
  }

  @override
  Future<String> localPath(String location, {required String cacheKey}) async =>
      throw UnsupportedError('No local paths in fake SAF source');
}

void main() {
  late Directory temp;
  late Directory cacheDirectory;
  late MangaScanner scanner;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hialyth_manga_scanner_');
    cacheDirectory = await Directory.systemTemp.createTemp(
      'hialyth_manga_covers_',
    );
    scanner = MangaScanner(coverCache: MangaCoverCache(cacheDirectory));
  });

  tearDown(() async {
    await temp.delete(recursive: true);
    await cacheDirectory.delete(recursive: true);
  });

  test(
    'finds subfolder mangas, chapter folders, archives and covers',
    () async {
      final root = Directory('${temp.path}/library')..createSync();
      _write('${root.path}/Series 10/cover.JPG', [99]);
      _write('${root.path}/Series 10/Ch 2/02.jpg');
      _write('${root.path}/Series 10/Ch 2/10.PNG');
      _write('${root.path}/Series 10/Ch 2/notes.txt');
      _write('${root.path}/Series 10/Ch 10/1.webp');
      _write('${root.path}/Series 10/Ch 10/2.gif');
      _write(
        '${root.path}/Series 10/Ch 1.cbz',
        buildCbz({
          '10.jpg': [10],
          '2.jpg': [2],
          'sub/1.png': [1],
          'readme.txt': [0],
          '__MACOSX/._2.jpg': [0],
        }),
      );
      _write('${root.path}/Series 2/cover.png');
      _write('${root.path}/Series 2/page 2.bmp');
      _write('${root.path}/Series 2/page 10.jpeg');

      final result = await scanner.scan(root.path);
      expect(result.warnings, isEmpty);
      expect(result.mangas.map((m) => m.title), ['Series 2', 'Series 10']);

      final first = result.mangas.first;
      expect(first.chapters.single.title, 'Chapter');
      expect(first.chapters.single.stableKey, 'root-images:Series 2');
      expect(first.chapters.single.pages.map((p) => p.source.split('/').last), [
        'page 2.bmp',
        'page 10.jpeg',
      ]);
      expect(first.coverSourceKey, contains('cover.png'));
      expect(File(first.coverCachePath!).existsSync(), isTrue);

      final second = result.mangas[1];
      expect(second.chapters.map((c) => c.title), ['Ch 1', 'Ch 2', 'Ch 10']);
      final archive = second.chapters[0];
      expect(archive.isArchive, isTrue);
      expect(archive.stableKey, 'archive:Series 10/Ch 1.cbz');
      expect(second.chapters[1].stableKey, 'folder:Series 10/Ch 2');
      expect(archive.pages.map((p) => p.archiveEntry), [
        '2.jpg',
        '10.jpg',
        'sub/1.png',
      ]);
      expect(second.chapters[1].pages.map((p) => p.source.split('/').last), [
        '02.jpg',
        '10.PNG',
      ]);
      expect(second.coverSourceKey, contains('cover.JPG'));
      expect(File(second.coverCachePath!).readAsBytesSync(), [99]);
    },
  );

  test('root with images only becomes one manga with a cached cover', () async {
    final root = Directory('${temp.path}/One Shot')..createSync();
    _write('${root.path}/cover.jpg', [7]);
    _write('${root.path}/page 10.jpg', [10]);
    _write('${root.path}/page 2.jpg', [2]);

    final result = await scanner.scan(root.path);
    expect(result.mangas, hasLength(1));
    final manga = result.mangas.single;
    expect(manga.title, 'One Shot');
    expect(manga.relativePath, '');
    expect(manga.chapters, hasLength(1));
    expect(manga.chapters.single.pages.map((p) => p.source.split('/').last), [
      'page 2.jpg',
      'page 10.jpg',
    ]);
    expect(manga.coverCachePath, isNotNull);
    expect(File(manga.coverCachePath!).existsSync(), isTrue);
    expect(File(manga.coverCachePath!).readAsBytesSync(), [7]);

    final again = await scanner.scan(root.path);
    expect(again.mangas.single.coverCachePath, manga.coverCachePath);

    // Without cover.* the first page of the first chapter is cached.
    File('${root.path}/cover.jpg').deleteSync();
    final fallback = await scanner.scan(root.path);
    expect(File(fallback.mangas.single.coverCachePath!).readAsBytesSync(), [2]);
    expect(fallback.mangas.single.coverCachePath, isNot(manga.coverCachePath));
  });

  test('archives-only folder is one manga with archives as chapters', () async {
    final root = Directory('${temp.path}/Archives')..createSync();
    _write(
      '${root.path}/Vol 10.cbz',
      buildCbz({
        'page 1.jpg': [10],
      }),
    );
    _write(
      '${root.path}/Vol 2.cbr',
      buildRar4({
        'page 2.jpg': [2],
        'page 10.jpg': [20],
      }),
    );

    final result = await scanner.scan(root.path);
    expect(result.warnings, isEmpty);
    final manga = result.mangas.single;
    expect(manga.title, 'Archives');
    expect(manga.chapters.map((c) => c.title), ['Vol 2', 'Vol 10']);
    expect(manga.chapters.every((c) => c.isArchive), isTrue);
    expect(manga.chapters[0].pages.map((p) => p.archiveEntry), [
      'page 2.jpg',
      'page 10.jpg',
    ]);
    expect(File(manga.coverCachePath!).readAsBytesSync(), [2]);
  });

  test(
    'mixed manga folder includes root pages, folders and archives',
    () async {
      final root = Directory('${temp.path}/mixed')..createSync();
      final mangaDir = Directory('${root.path}/Mixed Title')..createSync();
      _write('${mangaDir.path}/001.jpg');
      _write('${mangaDir.path}/002.jpeg');
      _write('${mangaDir.path}/readme.md');
      _write('${mangaDir.path}/.DS_Store');
      _write('${mangaDir.path}/__MACOSX/._x.jpg');
      _write('${mangaDir.path}/Extra/01.png');
      _write('${mangaDir.path}/Extra/02.webp');
      _write(
        '${mangaDir.path}/Bonus.cbz',
        buildCbz({
          'a.jpg': [1],
          'b.bmp': [2],
        }),
      );
      _write('${mangaDir.path}/ignored.zip', [1, 2, 3]);

      final result = await scanner.scan(root.path);
      expect(result.mangas.single.title, 'Mixed Title');
      final chapters = result.mangas.single.chapters;
      expect(chapters.map((c) => c.title), ['Bonus', 'Chapter', 'Extra']);
      expect(chapters[0].isArchive, isTrue);
      expect(chapters[1].isArchive, isFalse);
      expect(chapters[1].pages, hasLength(2));
      expect(chapters[2].pages, hasLength(2));
    },
  );

  test('damaged archives are skipped with warnings and do not crash', () async {
    final folder = Directory('${temp.path}/Damaged')..createSync();
    final mangaDir = Directory('${folder.path}/Broken Manga')..createSync();
    _write('${mangaDir.path}/bad.cbr', [1, 2, 3, 4]);
    _write(
      '${mangaDir.path}/good.cbz',
      buildCbz({
        '1.jpg': [1],
      }),
    );
    _write('${mangaDir.path}/Ch 1/1.jpg');

    final result = await scanner.scan(folder.path);
    expect(result.mangas, hasLength(1));
    expect(result.mangas.single.chapters.map((c) => c.title), ['Ch 1', 'good']);
    expect(result.warnings, hasLength(1));
    expect(result.warnings.single, contains('bad.cbr'));
    expect(result.failures, hasLength(1));
    expect(result.failures.single.location, '${mangaDir.path}/bad.cbr');
    expect(result.failedLocations, contains('${mangaDir.path}/bad.cbr'));

    final onlyBad = Directory('${temp.path}/Only bad')..createSync();
    _write('${onlyBad.path}/bad.cbz', [1, 2, 3]);
    final emptyResult = await scanner.scan(onlyBad.path);
    expect(emptyResult.mangas, isEmpty);
    expect(emptyResult.warnings, hasLength(1));
  });

  test('missing, file and empty roots are handled explicitly', () async {
    await expectLater(
      scanner.scan('${temp.path}/does-not-exist'),
      throwsA(
        isA<MangaScanException>().having(
          (error) => error.message,
          'message',
          contains('unavailable'),
        ),
      ),
    );
    final file = _write('${temp.path}/not-a-folder');
    await expectLater(
      scanner.scan(file.path),
      throwsA(isA<MangaScanException>()),
    );
    final empty = Directory('${temp.path}/empty')..createSync();
    final result = await scanner.scan(empty.path);
    expect(result.mangas, isEmpty);
    expect(result.warnings, isEmpty);
  });

  test('SAF document tree uses the same structure rules', () async {
    const rootUri = 'content://provider/tree/primary%3ASafLibrary';
    const coverUri =
        'content://provider/tree/primary%3ASafLibrary/document/primary%3ASafLibrary%2FTitle%20A%2Fcover.png';
    const chapterUri =
        'content://provider/tree/primary%3ASafLibrary/document/primary%3ASafLibrary%2FTitle%20A%2FCh%202%2F2.jpg';
    const page10Uri =
        'content://provider/tree/primary%3ASafLibrary/document/primary%3ASafLibrary%2FTitle%20A%2FCh%202%2F10.jpg';
    const archiveUri =
        'content://provider/tree/primary%3ASafLibrary/document/primary%3ASafLibrary%2FTitle%20A%2FCh%201.cbz';
    final tree = MangaDocumentTree(
      name: 'SafLibrary',
      entries: const [
        MangaDocumentNode(
          relativePath: 'Title A',
          name: 'Title A',
          isDirectory: true,
          uri: rootUri,
        ),
        MangaDocumentNode(
          relativePath: 'Title A/cover.png',
          name: 'cover.png',
          isDirectory: false,
          uri: coverUri,
        ),
        MangaDocumentNode(
          relativePath: 'Title A/Ch 2',
          name: 'Ch 2',
          isDirectory: true,
          uri: rootUri,
        ),
        MangaDocumentNode(
          relativePath: 'Title A/Ch 2/10.jpg',
          name: '10.jpg',
          isDirectory: false,
          uri: page10Uri,
        ),
        MangaDocumentNode(
          relativePath: 'Title A/Ch 2/2.jpg',
          name: '2.jpg',
          isDirectory: false,
          uri: chapterUri,
        ),
        MangaDocumentNode(
          relativePath: 'Title A/Ch 1.cbz',
          name: 'Ch 1.cbz',
          isDirectory: false,
          uri: archiveUri,
        ),
      ],
    );
    final source = _FakeSafSource(
      tree: tree,
      files: {
        coverUri: Uint8List.fromList([8]),
        archiveUri: buildCbz({
          '01.jpg': [1],
        }),
      },
    );
    final safScanner = MangaScanner(
      coverCache: MangaCoverCache(cacheDirectory),
      sourceAccessFactory: (_) => source,
    );

    final result = await safScanner.scan(rootUri);
    expect(result.mangas, hasLength(1));
    final manga = result.mangas.single;
    expect(manga.title, 'Title A');
    expect(manga.chapters.map((c) => c.title), ['Ch 1', 'Ch 2']);
    expect(manga.chapters[0].isArchive, isTrue);
    expect(manga.chapters[1].pages.map((p) => p.source), [
      chapterUri,
      page10Uri,
    ]);
    expect(File(manga.coverCachePath!).readAsBytesSync(), [8]);
    expect(source.reads, contains(coverUri));
    expect(source.reads, contains(archiveUri));
    expect(MangaScanner.sourceKeyFor(rootUri, 'Title A'), '$rootUri::Title A');
  });
}
