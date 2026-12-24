import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_content_hash.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_duplicates.dart';
import 'package:nekaido_pre/data/services/manga_fingerprints.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

File _write(String path, List<int> bytes) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  return file;
}

({Directory root, Directory covers}) _tempDirs() {
  final root = Directory.systemTemp.createTempSync('hialyth_download_copies_');
  final covers = Directory.systemTemp.createTempSync(
    'hialyth_download_copies_cov_',
  );
  addTearDown(() {
    root.deleteSync(recursive: true);
    covers.deleteSync(recursive: true);
  });
  return (root: root, covers: covers);
}

MangaScanner _scanner(Directory covers) =>
    MangaScanner(coverCache: MangaCoverCache(covers), background: false);

MangaChapter _archiveChapter(String stableKey, {required List<int> pageSizes}) {
  final chapter = MangaChapter.from(
    title: stableKey,
    source: '/library/$stableKey',
    isArchive: true,
    stableKey: stableKey,
    pages: [
      for (var i = 0; i < pageSizes.length; i++)
        MangaPage.archive(
          source: '/library/$stableKey',
          entry: '${i + 1}.png',
          size: pageSizes[i],
          crc32: 100 + i,
        ),
    ],
  );
  applyMangaChapterFingerprints(chapter);
  return chapter;
}

Manga _mangaWithChapters(
  List<MangaChapter> chapters, {
  String sourceKey = 'root::Series',
}) {
  return Manga()
    ..sourceKey = sourceKey
    ..title = 'Series'
    ..rootPath = 'root'
    ..relativePath = 'Series'
    ..chapters = chapters;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pageA = buildPng(width: 2, height: 3);
  final pageB = buildPng(width: 4, height: 5);

  test(
    'collapses identical sibling download copies onto the original and pairs repeated pages by position',
    () async {
      final dirs = _tempDirs();
      final root = dirs.root.path;
      _write(
        '$root/Series/Ch 1.cbz',
        buildCbz({'1.png': pageA, '2.png': pageB, '3.png': pageA}),
      );
      _write(
        '$root/Series/Ch 1 (1).cbz',
        buildCbz({'a.png': pageA, 'b.png': pageB, 'c.png': pageA}),
      );
      _write(
        '$root/Series/Ch 1 (2).cbz',
        buildCbz({'d.png': pageA, 'e.png': pageB, 'f.png': pageA}),
      );

      final result = await _scanner(dirs.covers).scan(dirs.root.path);
      final manga = result.mangas.single;
      expect(manga.chapters, hasLength(1));
      final chapter = manga.chapters.single;
      expect(chapter.stableKey, 'archive:Series/Ch 1.cbz');
      expect(chapter.isAssembled, isTrue);
      expect(chapter.mergedSourceKeys, hasLength(3));
      expect(
        chapter.mergedSourceKeys,
        containsAll(<String>[
          'archive:Series/Ch 1.cbz',
          'archive:Series/Ch 1 (1).cbz',
          'archive:Series/Ch 1 (2).cbz',
        ]),
      );
      expect(chapter.pages, hasLength(3));
      expect(chapter.pages.map((page) => page.archiveEntry).toList(), [
        '1.png',
        '2.png',
        '3.png',
      ]);
      expect(
        chapter.pages[0].alternatives
            .map((source) => source.archiveEntry)
            .toList(),
        containsAll(<String>['a.png', 'd.png']),
      );
      expect(
        chapter.pages[1].alternatives
            .map((source) => source.archiveEntry)
            .toList(),
        containsAll(<String>['b.png', 'e.png']),
      );
      expect(
        chapter.pages[2].alternatives
            .map((source) => source.archiveEntry)
            .toList(),
        containsAll(<String>['c.png', 'f.png']),
      );
      expect(chapter.pages[0].alternatives, hasLength(2));
      expect(chapter.pages[1].alternatives, hasLength(2));
      expect(chapter.pages[2].alternatives, hasLength(2));
    },
  );

  test('keeps the original archive primary even when listed second', () async {
    final dirs = _tempDirs();
    final root = dirs.root.path;
    _write('$root/Series/Ch 1.cbz', buildCbz({'1.png': pageA, '2.png': pageB}));
    _write(
      '$root/Series/Ch 1 (1).cbz',
      buildCbz({'1.png': pageA, '2.png': pageB}),
    );
    final raw = await _scanner(dirs.covers).scan(
      root,
      options: const MangaScanOptions(collapseDownloadCopies: false),
    );
    final manga = raw.mangas.single;
    manga.chapters = manga.chapters.reversed.toList();
    final hasher = MangaContentHashService();
    final resolution = await resolveMangaDuplicatesAsync(
      [manga],
      const MangaScanOptions(),
      hashChapter: hasher.hashChapter,
    );
    final chapter = resolution.mangas.single.chapters.single;
    expect(chapter.stableKey, 'archive:Series/Ch 1.cbz');
    expect(
      chapter.mergedSourceKeys,
      containsAll(<String>[
        'archive:Series/Ch 1.cbz',
        'archive:Series/Ch 1 (1).cbz',
      ]),
    );
  });

  test(
    'does not collapse copy-named archives with different content',
    () async {
      final dirs = _tempDirs();
      final root = dirs.root.path;
      _write('$root/Series/Ch 1.cbz', buildCbz({'1.png': pageA}));
      _write('$root/Series/Ch 1 (1).cbz', buildCbz({'1.png': pageB}));

      final result = await _scanner(dirs.covers).scan(root);
      final manga = result.mangas.single;
      expect(manga.chapters, hasLength(2));
      expect(manga.chapters.any((chapter) => chapter.isAssembled), isFalse);
    },
  );

  test(
    'records fingerprint-compatible copy mismatches and respects them',
    () async {
      final original = _archiveChapter(
        'archive:Series/Ch 1.cbz',
        pageSizes: const [10, 20],
      );
      final copy = _archiveChapter(
        'archive:Series/Ch 1 (1).cbz',
        pageSizes: const [10, 20],
      );
      final manga = _mangaWithChapters([original, copy]);
      var hashCalls = 0;
      Future<String?> differentHash(MangaChapter chapter) async {
        hashCalls++;
        return chapter == original ? 'hash-original' : 'hash-copy';
      }

      final first = await resolveMangaDuplicatesAsync(
        [manga],
        const MangaScanOptions(),
        hashChapter: differentHash,
      );
      expect(hashCalls, 2);
      expect(first.mangas.single.chapters, hasLength(2));
      expect(
        first.mangas.single.chapters.any((chapter) => chapter.isAssembled),
        isFalse,
      );
      expect(
        first.newMismatches,
        contains(mangaChapterMismatchKey(original, copy)),
      );

      final refreshedOriginal = _archiveChapter(
        'archive:Series/Ch 1.cbz',
        pageSizes: const [10, 20],
      );
      final refreshedCopy = _archiveChapter(
        'archive:Series/Ch 1 (1).cbz',
        pageSizes: const [10, 20],
      );
      var repeatCalls = 0;
      final second = await resolveMangaDuplicatesAsync(
        [
          _mangaWithChapters([refreshedOriginal, refreshedCopy]),
        ],
        MangaScanOptions(hashMismatches: first.newMismatches),
        hashChapter: (chapter) async {
          repeatCalls++;
          return 'unexpected';
        },
      );
      expect(repeatCalls, 0);
      expect(second.mangas.single.chapters, hasLength(2));
      expect(second.newMismatches, isEmpty);
      expect(
        second.mangas.single.chapters.any(
          (chapter) => chapter.duplicateGroup.isNotEmpty,
        ),
        isFalse,
      );
    },
  );

  test('collapse disabled keeps normal duplicate candidate behavior', () async {
    final dirs = _tempDirs();
    final root = dirs.root.path;
    _write('$root/Series/Ch 1.cbz', buildCbz({'1.png': pageA}));
    _write('$root/Series/Ch 1 (1).cbz', buildCbz({'1.png': pageA}));

    final result = await _scanner(dirs.covers).scan(
      root,
      options: const MangaScanOptions(collapseDownloadCopies: false),
    );
    final manga = result.mangas.single;
    expect(manga.chapters, hasLength(2));
    for (final chapter in manga.chapters) {
      expect(chapter.isAssembled, isFalse);
      expect(chapter.isDuplicate, isTrue);
      expect(chapter.mergedSourceKeys, isEmpty);
    }
  });

  test(
    'collapses numbered copies when the original archive is absent',
    () async {
      final dirs = _tempDirs();
      final root = dirs.root.path;
      _write(
        '$root/Series/Ch 2 (1).cbz',
        buildCbz({'1.png': pageA, '2.png': pageB}),
      );
      _write(
        '$root/Series/Ch 2 (2).cbz',
        buildCbz({'3.png': pageA, '4.png': pageB}),
      );

      final result = await _scanner(dirs.covers).scan(root);
      final manga = result.mangas.single;
      expect(manga.chapters, hasLength(1));
      final chapter = manga.chapters.single;
      expect(chapter.stableKey, 'archive:Series/Ch 2 (1).cbz');
      expect(chapter.isAssembled, isTrue);
      expect(
        chapter.mergedSourceKeys,
        containsAll(<String>[
          'archive:Series/Ch 2 (1).cbz',
          'archive:Series/Ch 2 (2).cbz',
        ]),
      );
      expect(chapter.pages, hasLength(2));
      expect(chapter.pages[0].alternatives.single.archiveEntry, '3.png');
      expect(chapter.pages[1].alternatives.single.archiveEntry, '4.png');
    },
  );

  test(
    'falls back to duplicate candidates without reading unrelated archives',
    () async {
      final dirs = _tempDirs();
      final root = dirs.root.path;
      _write('$root/Series/Ch 1.cbz', buildCbz({'1.png': pageA}));
      _write('$root/Series/Ch 1 (1).cbz', buildCbz({'1.png': pageA}));
      _write('$root/Series/Other.cbz', buildCbz({'1.png': pageB}));

      final raw = await _scanner(dirs.covers).scan(
        root,
        options: const MangaScanOptions(collapseDownloadCopies: false),
      );
      final hashedKeys = <String>[];
      final resolution = await resolveMangaDuplicatesAsync(
        [raw.mangas.single],
        const MangaScanOptions(),
        hashChapter: (chapter) async {
          hashedKeys.add(chapter.stableKey);
          return null;
        },
      );
      expect(hashedKeys, hasLength(2));
      expect(
        hashedKeys,
        unorderedEquals(<String>[
          'archive:Series/Ch 1.cbz',
          'archive:Series/Ch 1 (1).cbz',
        ]),
      );
      final chapters = resolution.mangas.single.chapters;
      expect(chapters, hasLength(3));
      expect(chapters.any((chapter) => chapter.isAssembled), isFalse);
      final original = chapters.firstWhere(
        (chapter) => chapter.stableKey == 'archive:Series/Ch 1.cbz',
      );
      final copy = chapters.firstWhere(
        (chapter) => chapter.stableKey == 'archive:Series/Ch 1 (1).cbz',
      );
      expect(original.isDuplicate, isTrue);
      expect(copy.isDuplicate, isTrue);
      expect(original.duplicateKeys, contains(copy.stableKey));
      expect(copy.duplicateKeys, contains(original.stableKey));
    },
  );

  test('honors old raw folder scoped ignore keys for grouped titles', () async {
    Future<String?> failHash(MangaChapter chapter) async => null;
    final rawKey = 'root::Series';
    final groupedKey = '$rawKey::series:Series A';

    final titleIgnored = await resolveMangaDuplicatesAsync(
      [
        _mangaWithChapters([
          _archiveChapter('archive:Series/Ch 1.cbz', pageSizes: [10]),
        ], sourceKey: groupedKey),
      ],
      MangaScanOptions(ignoredTitleKeys: {mangaTitleIgnoreKey(rawKey)}),
      hashChapter: failHash,
    );
    expect(titleIgnored.mangas, isEmpty);

    final chapterIgnored = await resolveMangaDuplicatesAsync(
      [
        _mangaWithChapters([
          _archiveChapter('archive:Series/Ch 1.cbz', pageSizes: [10]),
          _archiveChapter('archive:Series/Ch 2.cbz', pageSizes: [20]),
        ], sourceKey: groupedKey),
      ],
      MangaScanOptions(
        ignoredChapterKeys: {
          mangaChapterIgnoreKey(rawKey, 'archive:Series/Ch 2.cbz'),
        },
      ),
      hashChapter: failHash,
    );
    expect(chapterIgnored.mangas.single.chapters, hasLength(1));
    expect(
      chapterIgnored.mangas.single.chapters.single.stableKey,
      'archive:Series/Ch 1.cbz',
    );
  });
}
