import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_archive_reader.dart';
import 'package:nekaido_pre/data/services/manga_content_hash.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_duplicates.dart';
import 'package:nekaido_pre/data/services/manga_fingerprints.dart';
import 'package:nekaido_pre/data/services/manga_index_models.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/manga_scan_metrics.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/data/services/manga_source.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

File _write(String path, List<int> bytes) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  return file;
}

class _FakeSafSource implements MangaSourceAccess {
  _FakeSafSource({
    required this.tree,
    required this.files,
    this.failingLocations = const {},
  });

  final MangaDocumentTree tree;
  final Map<String, Uint8List> files;
  final Set<String> failingLocations;

  @override
  bool isLocalLocation(String location) => false;

  @override
  Future<MangaDocumentTree?> scanTree(String root) async => tree;

  @override
  Future<Uint8List> readBytes(
    String location, {
    required String cacheKey,
  }) async {
    if (failingLocations.contains(location)) {
      throw MangaSourceException('Unreadable $location');
    }
    final bytes = files[location];
    if (bytes == null) throw MangaSourceException('Missing $location');
    return bytes;
  }

  @override
  Future<String> localPath(String location, {required String cacheKey}) async =>
      throw UnsupportedError('No local path for $location');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'archive metadata lists sizes and CBZ CRC32 without extraction',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_fp_archive_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final registry = MangaArchiveRegistry(const LocalMangaSourceAccess());
      final png = buildPng(width: 2, height: 3);
      final jpg = [1, 2, 3, 4, 5];
      final cbz = File('${temp.path}/book.cbz')
        ..writeAsBytesSync(buildCbz({'01.png': png, '02.jpg': jpg}));
      final cbzEntries = await registry.listEntries(cbz.path, cacheKey: 'cbz');
      expect(cbzEntries.map((entry) => entry.name), ['01.png', '02.jpg']);
      expect(cbzEntries[0].size, png.length);
      expect(cbzEntries[1].size, jpg.length);
      expect(cbzEntries[0].crc32, getCrc32(png) & 0xffffffff);
      expect(cbzEntries[1].crc32, getCrc32(jpg) & 0xffffffff);

      final rar = File('${temp.path}/book.cbr')
        ..writeAsBytesSync(buildRar4({'01.png': png, '02.jpg': jpg}));
      final rarEntries = await registry.listEntries(rar.path, cacheKey: 'cbr');
      expect(rarEntries.map((entry) => entry.name), ['01.png', '02.jpg']);
      expect(rarEntries[0].size, png.length);
      expect(rarEntries[1].size, jpg.length);
      expect(rarEntries.every((entry) => entry.crc32 == null), isTrue);
    },
  );

  test('fingerprints require page sizes and CRC32 for fastHash', () {
    final pages = [
      MangaPage.archive(source: 'a', entry: '1', size: 10, crc32: 7),
      MangaPage.archive(source: 'a', entry: '2', size: 20, crc32: 8),
    ];
    expect(mangaChapterSizeSignature(pages), isNotNull);
    expect(mangaChapterFastHash(pages), isNotNull);

    final mixed = [
      MangaPage.archive(source: 'a', entry: '1', size: 10, crc32: 7),
      MangaPage.archive(source: 'b', entry: '2', size: 20),
    ];
    expect(mangaChapterSizeSignature(mixed), isNotNull);
    expect(mangaChapterFastHash(mixed), isNull);

    final unknown = [
      MangaPage.image(source: '1'),
      MangaPage.image(source: '2', size: 20),
    ];
    expect(mangaChapterSizeSignature(unknown), isNull);
    expect(mangaChapterFastHash(unknown), isNull);

    final reversed = [pages[1], pages[0]];
    expect(
      mangaChapterSizeSignature(reversed),
      isNot(mangaChapterSizeSignature(pages)),
    );

    expect(mangaArchiveSourceStamp(size: 100, lastModified: 0), isNull);
    expect(mangaArchiveSourceStamp(size: 100, lastModified: 200), isNotNull);
    expect(
      mangaFolderSourceStamp([
        (path: '1.jpg', size: 10, lastModified: 0),
        (path: '2.jpg', size: 20, lastModified: 10),
      ]),
      isNull,
    );
    expect(
      mangaFolderSourceStamp([
        (path: '1.jpg', size: 10, lastModified: 100),
        (path: '2.jpg', size: 20, lastModified: 100),
      ]),
      isNotNull,
    );
  });

  test(
    'mixed CBZ and CBR chapters are fingerprint candidates and merge lazily',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_fp_mixed_');
      final covers = Directory.systemTemp.createTempSync('hialyth_fp_cov_');
      addTearDown(() {
        temp.deleteSync(recursive: true);
        covers.deleteSync(recursive: true);
      });
      final page = buildPng(width: 2, height: 2);
      _write('${temp.path}/Series/Vol 1.cbz', buildCbz({'01.png': page}));
      _write('${temp.path}/Series/Vol 2.cbr', buildRar4({'01.png': page}));
      final scanner = MangaScanner(
        coverCache: MangaCoverCache(covers),
        background: false,
      );
      MangaScanMetrics? metrics;
      final first = await measureMangaScan(
        () => scanner.scan(temp.path),
        onComplete: (value) => metrics = value,
      );
      expect(metrics!.calls(MangaScanStage.hash), 0);
      final manga = first.mangas.single;
      expect(manga.chapters, hasLength(2));
      final cbz = manga.chapters.firstWhere(
        (chapter) => chapter.stableKey.contains('.cbz'),
      );
      final cbr = manga.chapters.firstWhere(
        (chapter) => chapter.stableKey.contains('.cbr'),
      );
      expect(cbz.sizeSignature, isNotNull);
      expect(cbz.fastHash, isNotNull);
      expect(cbz.pages.every((page) => page.crc32 != null), isTrue);
      expect(cbr.sizeSignature, cbz.sizeSignature);
      expect(cbr.fastHash, isNull);
      expect(cbr.pages.every((page) => page.size != null), isTrue);
      expect(cbr.pages.every((page) => page.crc32 == null), isTrue);
      expect(cbz.contentHash, isEmpty);
      expect(cbr.contentHash, isEmpty);
      expect(cbz.pages.every((page) => page.contentHash.isEmpty), isTrue);
      expect(cbz.isDuplicate, isTrue);
      expect(cbr.isDuplicate, isTrue);

      final merged = await scanner.scan(
        temp.path,
        options: const MangaScanOptions(autoMerge: true),
      );
      expect(merged.mangas.single.chapters, hasLength(1));
      final assembled = merged.mangas.single.chapters.single;
      expect(assembled.isAssembled, isTrue);
      expect(assembled.contentHash, isNotEmpty);
      expect(assembled.mergedSourceKeys, hasLength(2));
    },
  );

  test(
    'CBZ pair with equal sizes and different CRC is not a duplicate',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_fp_crc_');
      final covers = Directory.systemTemp.createTempSync('hialyth_fp_crc_cov_');
      addTearDown(() {
        temp.deleteSync(recursive: true);
        covers.deleteSync(recursive: true);
      });
      _write(
        '${temp.path}/Series/A.cbz',
        buildCbz({
          '01.jpg': [1, 2, 3, 4],
        }),
      );
      _write(
        '${temp.path}/Series/B.cbz',
        buildCbz({
          '01.jpg': [4, 3, 2, 1],
        }),
      );
      final scanner = MangaScanner(
        coverCache: MangaCoverCache(covers),
        background: false,
      );
      MangaScanMetrics? metrics;
      final result = await measureMangaScan(
        () => scanner.scan(
          temp.path,
          options: const MangaScanOptions(autoMerge: true),
        ),
        onComplete: (value) => metrics = value,
      );
      expect(metrics!.calls(MangaScanStage.hash), 0);
      final chapters = result.mangas.single.chapters;
      expect(chapters, hasLength(2));
      expect(chapters.every((chapter) => chapter.isDuplicate), isFalse);
      expect(chapters.every((chapter) => chapter.contentHash.isEmpty), isTrue);
    },
  );

  test('mixed false match is rejected by full hash and remembered', () async {
    final temp = Directory.systemTemp.createTempSync('hialyth_fp_mismatch_');
    final covers = Directory.systemTemp.createTempSync('hialyth_fp_mm_cov_');
    addTearDown(() {
      temp.deleteSync(recursive: true);
      covers.deleteSync(recursive: true);
    });
    _write(
      '${temp.path}/Series/A.cbz',
      buildCbz({
        '01.jpg': [1, 2, 3, 4],
      }),
    );
    _write(
      '${temp.path}/Series/B.cbr',
      buildRar4({
        '01.jpg': [4, 3, 2, 1],
      }),
    );
    final scanner = MangaScanner(
      coverCache: MangaCoverCache(covers),
      background: false,
    );
    MangaScanMetrics? firstMetrics;
    final first = await measureMangaScan(
      () => scanner.scan(
        temp.path,
        options: const MangaScanOptions(autoMerge: true),
      ),
      onComplete: (value) => firstMetrics = value,
    );
    debugPrint(
      'M0 first scan (cold, no known mismatches): '
      '${firstMetrics!.formatSummary()}',
    );
    expect(firstMetrics!.calls(MangaScanStage.hash), greaterThan(0));
    expect(first.mangas.single.chapters, hasLength(2));
    expect(
      first.mangas.single.chapters.every((chapter) => chapter.isDuplicate),
      isFalse,
    );
    expect(first.hashMismatches, hasLength(1));

    MangaScanMetrics? secondMetrics;
    final second = await measureMangaScan(
      () => scanner.scan(
        temp.path,
        options: MangaScanOptions(
          autoMerge: true,
          hashMismatches: first.hashMismatches,
        ),
      ),
      onComplete: (value) => secondMetrics = value,
    );
    debugPrint(
      'M0 repeat scan (warm input: hashMismatches from first scan): '
      '${secondMetrics!.formatSummary()}',
    );
    expect(secondMetrics!.calls(MangaScanStage.hash), 0);
    expect(second.mangas.single.chapters, hasLength(2));
    expect(second.hashMismatches, isEmpty);
  });

  test('read error fallback does not confirm a merge', () async {
    const root = 'content://provider/tree/library';
    const ch1 = 'content://provider/document/ch1';
    const ch2 = 'content://provider/document/ch2';
    final source = _FakeSafSource(
      tree: const MangaDocumentTree(
        name: 'Library',
        entries: [
          MangaDocumentNode(
            relativePath: 'Title/Ch 1/01.png',
            name: '01.png',
            isDirectory: false,
            uri: ch1,
            size: 10,
          ),
          MangaDocumentNode(
            relativePath: 'Title/Ch 2/01.png',
            name: '01.png',
            isDirectory: false,
            uri: ch2,
            size: 10,
          ),
        ],
      ),
      files: {
        ch1: Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
        ch2: Uint8List.fromList([10, 9, 8, 7, 6, 5, 4, 3, 2, 1]),
      },
      failingLocations: {ch2},
    );
    final covers = Directory.systemTemp.createTempSync('hialyth_fp_read_');
    addTearDown(() => covers.deleteSync(recursive: true));
    final scanner = MangaScanner(
      coverCache: MangaCoverCache(covers),
      background: false,
      sourceAccessFactory: (_) => source,
    );
    final result = await scanner.scan(
      root,
      options: const MangaScanOptions(autoMerge: true),
    );
    final chapters = result.mangas.single.chapters;
    expect(chapters, hasLength(2));
    expect(chapters.every((chapter) => chapter.isAssembled), isFalse);
    expect(result.hashMismatches, isEmpty);
    expect(chapters.any((chapter) => chapter.isDuplicate), isTrue);
  });

  test(
    'cache skips unchanged archive listing and reuses contentHash',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_fp_cache_');
      final covers = Directory.systemTemp.createTempSync(
        'hialyth_fp_cache_cov_',
      );
      addTearDown(() {
        temp.deleteSync(recursive: true);
        covers.deleteSync(recursive: true);
      });
      final archiveFile = _write(
        '${temp.path}/Series/Vol 1.cbz',
        buildCbz({'01.png': buildPng(width: 2, height: 2)}),
      );
      final scanner = MangaScanner(
        coverCache: MangaCoverCache(covers),
        background: false,
      );
      MangaScanMetrics? firstMetrics;
      final first = await measureMangaScan(
        () => scanner.scan(temp.path),
        onComplete: (value) => firstMetrics = value,
      );
      expect(firstMetrics!.calls(MangaScanStage.listPages), 1);
      final firstChapter = first.mangas.single.chapters.single;
      expect(firstChapter.sourceStamp, isNotNull);
      expect(firstChapter.sizeSignature, isNotNull);
      expect(firstChapter.fastHash, isNotNull);

      final hasher = MangaContentHashService();
      final computed = await hasher.hashChapter(firstChapter);
      expect(computed, isNotNull);
      expect(firstChapter.contentHash, isNotEmpty);
      expect(
        firstChapter.pages.every((page) => page.contentHash.isNotEmpty),
        isTrue,
      );

      MangaScanMetrics? cachedMetrics;
      final second = await measureMangaScan(
        () => scanner.scan(temp.path, cachedLibrary: first.mangas),
        onComplete: (value) => cachedMetrics = value,
      );
      expect(cachedMetrics!.calls(MangaScanStage.listPages), 0);
      expect(cachedMetrics!.calls(MangaScanStage.hash), 0);
      final cachedChapter = second.mangas.single.chapters.single;
      expect(cachedChapter.contentHash, firstChapter.contentHash);
      expect(
        second.mangas.single.chapters.single.pages.every(
          (page) => page.contentHash.isNotEmpty,
        ),
        isTrue,
      );

      archiveFile.writeAsBytesSync(
        buildCbz({'01.png': buildPng(width: 3, height: 3)}),
      );
      archiveFile.setLastModifiedSync(DateTime(2026, 1, 2, 3, 4, 5));
      MangaScanMetrics? invalidatedMetrics;
      final third = await measureMangaScan(
        () => scanner.scan(temp.path, cachedLibrary: first.mangas),
        onComplete: (value) => invalidatedMetrics = value,
      );
      expect(invalidatedMetrics!.calls(MangaScanStage.listPages), 1);
      expect(invalidatedMetrics!.calls(MangaScanStage.hash), 0);
      final fresh = third.mangas.single.chapters.single;
      expect(fresh.sourceStamp, isNot(firstChapter.sourceStamp));
      expect(fresh.contentHash, isEmpty);
      expect(fresh.pages.every((page) => page.contentHash.isEmpty), isTrue);
    },
  );

  test(
    'cache invalidates folders by composite stamp and clears contentHash',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_fp_folder_');
      final covers = Directory.systemTemp.createTempSync(
        'hialyth_fp_folder_cov_',
      );
      addTearDown(() {
        temp.deleteSync(recursive: true);
        covers.deleteSync(recursive: true);
      });
      final page = _write(
        '${temp.path}/Series/Ch 1/01.png',
        buildPng(width: 2, height: 2),
      );
      final scanner = MangaScanner(
        coverCache: MangaCoverCache(covers),
        background: false,
      );
      final first = await scanner.scan(temp.path);
      final chapter = first.mangas.single.chapters.single;
      expect(chapter.sourceStamp, isNotNull);
      await MangaContentHashService().hashChapter(chapter);
      expect(chapter.contentHash, isNotEmpty);

      final second = await scanner.scan(temp.path, cachedLibrary: first.mangas);
      expect(
        second.mangas.single.chapters.single.contentHash,
        chapter.contentHash,
      );

      page.writeAsBytesSync(buildPng(width: 4, height: 4));
      page.setLastModifiedSync(DateTime(2026, 2, 3, 4, 5, 6));
      final third = await scanner.scan(temp.path, cachedLibrary: first.mangas);
      final invalidated = third.mangas.single.chapters.single;
      expect(invalidated.sourceStamp, isNot(chapter.sourceStamp));
      expect(invalidated.contentHash, isEmpty);
      expect(
        invalidated.pages.every((page) => page.contentHash.isEmpty),
        isTrue,
      );
    },
  );

  test(
    'cache miss for lastModified <= 0 and records without signatures',
    () async {
      const root = 'content://provider/tree/library';
      const archiveUri = 'content://provider/document/Vol%201.cbz';
      final cbzBytes = buildCbz({'01.png': buildPng(width: 2, height: 2)});
      final covers = Directory.systemTemp.createTempSync('hialyth_fp_saf_');
      addTearDown(() => covers.deleteSync(recursive: true));

      Manga cachedManga(String? sourceStamp, String? sizeSignature) {
        final chapter =
            MangaChapter.from(
                title: 'Vol 1',
                source: archiveUri,
                isArchive: true,
                stableKey: 'archive:Title/Vol 1.cbz',
                pages: [
                  MangaPage.archive(
                    source: archiveUri,
                    entry: '01.png',
                    size: 10,
                  ),
                ],
              )
              ..sourceStamp = sourceStamp
              ..sizeSignature = sizeSignature
              ..contentHash = 'stale-hash';
        return Manga()
          ..sourceKey = MangaScanner.sourceKeyFor(root, 'Title')
          ..title = 'Title'
          ..rootPath = root
          ..relativePath = 'Title'
          ..chapters = [chapter];
      }

      for (final lastModified in [0, 123456]) {
        final source = _FakeSafSource(
          tree: MangaDocumentTree(
            name: 'Library',
            entries: [
              MangaDocumentNode(
                relativePath: 'Title/Vol 1.cbz',
                name: 'Vol 1.cbz',
                isDirectory: false,
                uri: archiveUri,
                size: cbzBytes.length,
                lastModified: lastModified,
              ),
            ],
          ),
          files: {archiveUri: cbzBytes},
        );
        final scanner = MangaScanner(
          coverCache: MangaCoverCache(covers),
          background: false,
          sourceAccessFactory: (_) => source,
        );
        final stamp = mangaArchiveSourceStamp(
          size: cbzBytes.length,
          lastModified: lastModified,
        );
        final cached = cachedManga(
          stamp ?? 'v1:archive:broken:stamp',
          lastModified == 0 ? 'signature' : null,
        );
        MangaScanMetrics? metrics;
        final result = await measureMangaScan(
          () => scanner.scan(root, cachedLibrary: [cached]),
          onComplete: (value) => metrics = value,
        );
        expect(metrics!.calls(MangaScanStage.listPages), 1);
        final chapter = result.mangas.single.chapters.single;
        expect(chapter.contentHash, isEmpty);
        expect(chapter.sourceStamp, stamp);
      }
    },
  );

  test(
    'legacy contentHash chapter decision migrates to fingerprint key',
    () async {
      final temp = Directory.systemTemp.createTempSync('hialyth_fp_legacy_');
      final covers = Directory.systemTemp.createTempSync(
        'hialyth_fp_legacy_cov_',
      );
      addTearDown(() {
        temp.deleteSync(recursive: true);
        covers.deleteSync(recursive: true);
      });
      final page = buildPng(width: 2, height: 2);
      _write('${temp.path}/Series/A.cbz', buildCbz({'01.png': page}));
      _write('${temp.path}/Series/B.cbz', buildCbz({'01.png': page}));
      final scanner = MangaScanner(
        coverCache: MangaCoverCache(covers),
        background: false,
      );
      final first = await scanner.scan(temp.path);
      final oldHash = await MangaContentHashService().hashChapter(
        first.mangas.single.chapters.first,
      );
      expect(oldHash, isNotNull);
      final oldKey = 'chapter:$oldHash';
      final result = await scanner.scan(
        temp.path,
        options: MangaScanOptions(mergedGroups: {oldKey}),
      );
      expect(result.mangas.single.chapters, hasLength(1));
      expect(result.mangas.single.chapters.single.isAssembled, isTrue);
      final newKey = result.decisionMigrations[oldKey];
      expect(newKey, isNotNull);
      expect(newKey, startsWith('chapter:fp:'));

      SharedPreferences.setMockInitialValues({});
      final preferences = MangaPreferences(
        await SharedPreferences.getInstance(),
      );
      await preferences.writeMergeDecisions([
        MangaMergeDecision(
          groupKey: oldKey,
          kind: 'chapter',
          createdAt: DateTime(2026, 1, 1),
        ),
      ]);
      await preferences.migrateMergeDecisions(result.decisionMigrations);
      final decisions = preferences.readMergeDecisions();
      expect(decisions, hasLength(1));
      expect(decisions.single.groupKey, newKey);
      expect(decisions.single.kind, 'chapter');
      expect(decisions.single.createdAt, DateTime(2026, 1, 1));
    },
  );

  test('legacy contentHash title decision migrates and merges', () async {
    final rootA = Directory.systemTemp.createTempSync('hialyth_fp_title_a_');
    final rootB = Directory.systemTemp.createTempSync('hialyth_fp_title_b_');
    final covers = Directory.systemTemp.createTempSync('hialyth_fp_title_cov_');
    addTearDown(() {
      rootA.deleteSync(recursive: true);
      rootB.deleteSync(recursive: true);
      covers.deleteSync(recursive: true);
    });
    final page = buildPng(width: 2, height: 2);
    _write('${rootA.path}/Title A/Ch 1/01.png', page);
    _write('${rootB.path}/Title B/Ch 1/01.png', page);
    final scanner = MangaScanner(
      coverCache: MangaCoverCache(covers),
      background: false,
    );
    final first = (await scanner.scan(rootA.path)).mangas.single;
    final second = (await scanner.scan(rootB.path)).mangas.single;
    final hasher = MangaContentHashService();
    final hashA = await hasher.hashChapter(first.chapters.single);
    final hashB = await hasher.hashChapter(second.chapters.single);
    expect(hashA, hashB);
    final oldKey = 'title:${mangaStableHash(hashA!)}';
    final resolution = await resolveMangaDuplicatesAsync(
      [first, second],
      MangaScanOptions(mergedGroups: {oldKey}),
      hashChapter: hasher.hashChapter,
    );
    expect(resolution.mangas, hasLength(1));
    expect(resolution.mangas.single.isAssembledTitle, isTrue);
    final newKey = resolution.decisionMigrations[oldKey];
    expect(newKey, isNotNull);
    expect(newKey, startsWith('title:fp:'));
  });
}
