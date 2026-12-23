import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_content_hash.dart';
import 'package:nekaido_pre/data/services/manga_fingerprints.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

Manga _manga({
  required String root,
  required String relativePath,
  required String title,
  required List<List<String>> chapters,
  int currentChapter = 0,
  int currentPage = 0,
  bool withKeys = true,
}) {
  return Manga()
    ..sourceKey = '$root::${relativePath.isEmpty ? '.' : relativePath}'
    ..title = title
    ..rootPath = root
    ..relativePath = relativePath
    ..folderPath = '$root/$relativePath'
    ..chapters = [
      for (var i = 0; i < chapters.length; i++)
        MangaChapter.from(
          title: 'Chapter ${i + 1}',
          source: '$root/$relativePath/$i',
          stableKey: withKeys ? 'chapter-${i + 1}' : '',
          pages: [
            for (final page in chapters[i]) MangaPage.image(source: page),
          ],
        ),
    ]
    ..currentChapter = currentChapter
    ..currentPage = currentPage;
}

void main() {
  late Directory databaseDirectory;
  late Isar isar;
  late MangaRepository repository;

  setUpAll(initializeIsarCoreForTests);

  setUp(() async {
    databaseDirectory = await Directory.systemTemp.createTemp(
      'hialyth_manga_repository_',
    );
    isar = await Isar.open(
      [MangaSchema],
      name: 'manga',
      directory: databaseDirectory.path,
      inspector: false,
    );
    repository = MangaRepository(isar);
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    await databaseDirectory.delete(recursive: true);
  });

  test('uses a dedicated manga Isar database file', () async {
    expect(isar.name, 'manga');
    expect(isar.path, endsWith('${Platform.pathSeparator}manga.isar'));
    expect(File(isar.path!).existsSync(), isTrue);
    expect(MangaSchema.properties.keys, isNot(contains('progressFraction')));
    expect(MangaSchema.properties.keys, isNot(contains('clampedPage')));
    expect(MangaSchema.properties.keys, isNot(contains('currentPageData')));
  });

  test('saves, restores and clamps reading progress atomically', () async {
    final root = databaseDirectory.path;
    final saved = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['p1.jpg', 'p2.jpg', 'p3.jpg'],
          ['p1.jpg', 'p2.jpg'],
        ],
      ),
    ])).single;

    final first = await repository.saveProgress(saved.id, 1, 1);
    expect(
      first,
      const MangaProgress(chapterKey: 'chapter-2', chapter: 1, page: 1),
    );
    var stored = await repository.getMangaById(saved.id);
    expect(stored!.currentChapter, 1);
    expect(stored.currentPage, 1);
    expect(stored.currentChapterKey, 'chapter-2');
    expect(stored.lastReadAt, isNotNull);
    expect(await repository.getProgress(saved.id), first);

    final clampedHigh = await repository.saveProgress(saved.id, 99, 99);
    expect(
      clampedHigh,
      const MangaProgress(chapterKey: 'chapter-2', chapter: 1, page: 1),
    );
    final clampedPage = await repository.saveProgress(saved.id, 0, 99);
    expect(
      clampedPage,
      const MangaProgress(chapterKey: 'chapter-1', chapter: 0, page: 2),
    );
    final clampedLow = await repository.saveProgress(saved.id, -4, -9);
    expect(
      clampedLow,
      const MangaProgress(chapterKey: 'chapter-1', chapter: 0, page: 0),
    );
    expect(await repository.saveProgress(999999, 0, 0), isNull);
  });

  test(
    'rescan preserves ids and progress while clamping to new pages',
    () async {
      final root = databaseDirectory.path;
      final first = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Keep',
          title: 'Keep',
          chapters: [
            ['a.jpg', 'b.jpg', 'c.jpg'],
            ['d.jpg', 'e.jpg'],
          ],
        ),
        _manga(
          root: root,
          relativePath: 'Stale',
          title: 'Stale',
          chapters: [
            ['x.jpg'],
          ],
        ),
      ])).firstWhere((manga) => manga.title == 'Keep');
      final originalAdded = first.dateAdded;
      await repository.saveProgress(first.id, 1, 1);
      final lastedBefore = (await repository.getMangaById(
        first.id,
      ))!.lastReadAt!;

      final rescanned = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Keep',
          title: 'Keep renamed',
          chapters: [
            ['a.jpg'],
          ],
        ),
      ])).single;

      expect(rescanned.id, first.id);
      expect(rescanned.title, 'Keep renamed');
      expect(rescanned.currentChapterKey, 'chapter-2');
      expect(rescanned.currentPage, 1);
      expect(rescanned.isProgressUnresolved, isTrue);
      expect(rescanned.dateAdded, originalAdded);
      expect(rescanned.lastReadAt, lastedBefore);
      expect(await repository.getMangaBySourceKey('$root::Stale'), isNull);
      expect((await repository.getAllMangas()).length, 1);
    },
  );

  test(
    'rescan preserves other roots and removeRoot only deletes its own',
    () async {
      final root = databaseDirectory.path;
      final other = '${databaseDirectory.path}_other';
      await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'A',
          title: 'A',
          chapters: [
            ['1.jpg'],
          ],
        ),
      ]);
      await repository.reconcileScan(other, [
        _manga(
          root: other,
          relativePath: 'B',
          title: 'B',
          chapters: [
            ['1.jpg'],
          ],
        ),
      ]);

      await repository.removeRoot(root);
      expect((await repository.getAllMangas()).map((m) => m.title), ['B']);
      await repository.removeRoot(other);
      expect(await repository.getAllMangas(), isEmpty);
    },
  );

  test('watchLibrary emits natural title order', () async {
    final root = databaseDirectory.path;
    await repository.reconcileScan(root, [
      _manga(
        root: root,
        relativePath: 'Vol 10',
        title: 'Vol 10',
        chapters: [
          ['1.jpg'],
        ],
      ),
      _manga(
        root: root,
        relativePath: 'Vol 2',
        title: 'Vol 2',
        chapters: [
          ['1.jpg'],
        ],
      ),
    ]);
    final titles = (await repository.watchLibrary().first)
        .map((manga) => manga.title)
        .toList();
    expect(titles, ['Vol 2', 'Vol 10']);
  });

  test(
    'adding a chapter before current keeps the saved stable chapter and page',
    () async {
      final root = databaseDirectory.path;
      final first = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Title',
          title: 'Title',
          chapters: [
            ['a.jpg'],
            ['b1.jpg', 'b2.jpg', 'b3.jpg'],
            ['c.jpg'],
          ],
        ),
      ])).single;
      await repository.saveProgressByKey(first.id, 'chapter-2', 1);

      final incoming = Manga()
        ..sourceKey = '$root::Title'
        ..title = 'Title'
        ..rootPath = root
        ..relativePath = 'Title'
        ..folderPath = '$root/Title'
        ..chapters = [
          MangaChapter.from(
            title: 'Chapter 1',
            source: '$root/Title/0',
            stableKey: 'chapter-1',
            pages: [MangaPage.image(source: 'a.jpg')],
          ),
          MangaChapter.from(
            title: 'Inserted',
            source: '$root/Title/new',
            stableKey: 'chapter-inserted',
            pages: [MangaPage.image(source: 'n.jpg')],
          ),
          MangaChapter.from(
            title: 'Chapter 2',
            source: '$root/Title/1',
            stableKey: 'chapter-2',
            pages: [
              MangaPage.image(source: 'b1.jpg'),
              MangaPage.image(source: 'b2.jpg'),
              MangaPage.image(source: 'b3.jpg'),
            ],
          ),
          MangaChapter.from(
            title: 'Chapter 3',
            source: '$root/Title/2',
            stableKey: 'chapter-3',
            pages: [MangaPage.image(source: 'c.jpg')],
          ),
        ];
      final rescanned = (await repository.reconcileScan(root, [
        incoming,
      ])).single;

      expect(rescanned.currentChapterKey, 'chapter-2');
      expect(rescanned.resolvedChapterIndex, 2);
      expect(rescanned.currentChapter, 2);
      expect(rescanned.currentPage, 1);
      expect(
        await repository.getProgress(rescanned.id),
        const MangaProgress(chapterKey: 'chapter-2', chapter: 2, page: 1),
      );
    },
  );

  test(
    'migrates legacy indexed progress using the saved chapter order',
    () async {
      final root = databaseDirectory.path;
      final old = _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['a.jpg'],
          ['b.jpg'],
          ['c.jpg'],
        ],
        currentChapter: 1,
        currentPage: 2,
        withKeys: false,
      )..lastReadAt = DateTime(2026, 1, 1);
      await isar.writeTxn(() => isar.mangas.put(old));

      final incoming = Manga()
        ..sourceKey = '$root::Title'
        ..title = 'Title'
        ..rootPath = root
        ..relativePath = 'Title'
        ..folderPath = '$root/Title'
        ..chapters = [
          MangaChapter.from(
            title: 'Chapter 1',
            source: '$root/Title/0',
            stableKey: 'folder:Title/Ch1',
            pages: [MangaPage.image(source: 'a.jpg')],
          ),
          MangaChapter.from(
            title: 'Inserted',
            source: '$root/Title/new',
            stableKey: 'folder:Title/Inserted',
            pages: [MangaPage.image(source: 'n.jpg')],
          ),
          MangaChapter.from(
            title: 'Chapter 2',
            source: '$root/Title/1',
            stableKey: 'folder:Title/Ch2',
            pages: [
              MangaPage.image(source: 'b.jpg'),
              MangaPage.image(source: 'b2.jpg'),
              MangaPage.image(source: 'b3.jpg'),
            ],
          ),
          MangaChapter.from(
            title: 'Chapter 3',
            source: '$root/Title/2',
            stableKey: 'folder:Title/Ch3',
            pages: [MangaPage.image(source: 'c.jpg')],
          ),
        ];
      final rescanned = (await repository.reconcileScan(root, [
        incoming,
      ])).single;

      expect(rescanned.currentChapterKey, 'folder:Title/Ch2');
      expect(rescanned.resolvedChapterIndex, 2);
      expect(rescanned.currentPage, 2);
      expect(rescanned.isProgressUnresolved, isFalse);
      expect(rescanned.lastReadAt, DateTime(2026, 1, 1));
    },
  );

  test(
    'keeps indexed progress unresolved when saved chapter order is absent',
    () async {
      final root = databaseDirectory.path;
      final old = Manga()
        ..sourceKey = '$root::Title'
        ..title = 'Title'
        ..rootPath = root
        ..relativePath = 'Title'
        ..folderPath = '$root/Title'
        ..chapters = []
        ..currentChapter = 1
        ..currentPage = 4
        ..lastReadAt = DateTime(2026, 1, 1);
      await isar.writeTxn(() => isar.mangas.put(old));

      final rescanned = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Title',
          title: 'Title',
          chapters: [
            ['a.jpg'],
            ['b.jpg'],
          ],
        ),
      ])).single;

      expect(rescanned.currentChapterKey, 'legacy:index:1');
      expect(rescanned.currentPage, 4);
      expect(rescanned.isProgressUnresolved, isTrue);
      final progress = await repository.getProgress(rescanned.id);
      expect(progress!.unresolved, isTrue);
      expect(progress.page, 4);
    },
  );

  test(
    'renamed current chapter stays unresolved and restores when it returns',
    () async {
      final root = databaseDirectory.path;
      final first = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Title',
          title: 'Title',
          chapters: [
            ['a.jpg'],
            ['b1.jpg', 'b2.jpg'],
            ['c.jpg'],
          ],
        ),
      ])).single;
      await repository.saveProgressByKey(first.id, 'chapter-2', 1);

      final renamed = _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['a.jpg'],
          ['renamed.jpg'],
          ['c.jpg'],
        ],
      );
      renamed.chapters[1].stableKey = 'folder:Title/Renamed';
      final afterRename = (await repository.reconcileScan(root, [
        renamed,
      ])).single;
      expect(afterRename.currentChapterKey, 'chapter-2');
      expect(afterRename.currentPage, 1);
      expect(afterRename.isProgressUnresolved, isTrue);

      final restored = _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['a.jpg'],
          ['b1.jpg', 'b2.jpg'],
          ['c.jpg'],
        ],
      );
      final afterRestore = (await repository.reconcileScan(root, [
        restored,
      ])).single;
      expect(afterRestore.currentChapterKey, 'chapter-2');
      expect(afterRestore.resolvedChapterIndex, 1);
      expect(afterRestore.currentPage, 1);
      expect(afterRestore.isProgressUnresolved, isFalse);
    },
  );

  test(
    'failed archive scan keeps the previous chapter, manga and progress',
    () async {
      final root = databaseDirectory.path;
      final first = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Title',
          title: 'Title',
          chapters: [
            ['a.jpg'],
            ['b.jpg'],
          ],
        ),
        _manga(
          root: root,
          relativePath: 'Only Archive',
          title: 'Only Archive',
          chapters: [
            ['x.jpg'],
          ],
        ),
      ])).firstWhere((manga) => manga.title == 'Title');
      final onlyArchive = (await repository.getAllMangas()).firstWhere(
        (manga) => manga.title == 'Only Archive',
      );
      await repository.saveProgressByKey(first.id, 'chapter-2', 0);
      await repository.saveProgressByKey(onlyArchive.id, 'chapter-1', 0);
      final failedArchive = first.chapters[1].source;
      final failedOnly = onlyArchive.chapters.single.source;

      final incoming = _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['a.jpg'],
        ],
      );
      final result = await repository.reconcileScan(
        root,
        [incoming],
        failedLocations: {failedArchive, failedOnly},
      );
      final kept = result.firstWhere((manga) => manga.title == 'Title');
      expect(kept.chapters.map((chapter) => chapter.stableKey), [
        'chapter-1',
        'chapter-2',
      ]);
      expect(kept.currentChapterKey, 'chapter-2');
      expect(kept.currentPage, 0);
      expect(kept.isProgressUnresolved, isFalse);
      expect(result.any((manga) => manga.title == 'Only Archive'), isTrue);
      expect((await repository.getAllMangas()).length, 2);
    },
  );

  test(
    'migrates flat archive progress to a detected chapter by page path',
    () async {
      final root = databaseDirectory.path;
      final archivePath = '$root/Pack/Volume 03.rar';
      final oldChapter = MangaChapter.from(
        title: 'Volume 03',
        source: archivePath,
        isArchive: true,
        stableKey: 'archive:Pack/Volume 03.rar',
        pages: [
          for (final entry in [
            'Volume 03/Chapter 022/01.jpg',
            'Volume 03/Chapter 022/02.jpg',
            'Volume 03/Chapter 023/01.jpg',
            'Volume 03/Chapter 023/02.jpg',
          ])
            MangaPage.archive(source: archivePath, entry: entry),
        ],
      );
      final old = Manga()
        ..sourceKey = '$root::Pack'
        ..title = 'Pack'
        ..rootPath = root
        ..relativePath = 'Pack'
        ..folderPath = '$root/Pack'
        ..chapters = [oldChapter]
        ..currentChapterKey = 'archive:Pack/Volume 03.rar'
        ..currentChapter = 0
        ..currentPage = 3
        ..lastReadAt = DateTime(2026, 1, 1);
      await isar.writeTxn(() => isar.mangas.put(old));

      final incoming = Manga()
        ..sourceKey = '$root::Pack'
        ..title = 'Pack'
        ..rootPath = root
        ..relativePath = 'Pack'
        ..folderPath = '$root/Pack'
        ..chapters = [
          MangaChapter.from(
            title: 'Chapter 022',
            source: archivePath,
            isArchive: true,
            stableKey: 'archive:Pack/Volume 03.rar#Volume 03/Chapter 022',
            pages: [
              MangaPage.archive(
                source: archivePath,
                entry: 'Volume 03/Chapter 022/01.jpg',
              ),
              MangaPage.archive(
                source: archivePath,
                entry: 'Volume 03/Chapter 022/02.jpg',
              ),
            ],
          ),
          MangaChapter.from(
            title: 'Chapter 023',
            source: archivePath,
            isArchive: true,
            stableKey: 'archive:Pack/Volume 03.rar#Volume 03/Chapter 023',
            pages: [
              MangaPage.archive(
                source: archivePath,
                entry: 'Volume 03/Chapter 023/01.jpg',
              ),
              MangaPage.archive(
                source: archivePath,
                entry: 'Volume 03/Chapter 023/02.jpg',
              ),
            ],
          ),
        ];
      final migrated = (await repository.reconcileScan(root, [
        incoming,
      ])).single;
      expect(
        migrated.currentChapterKey,
        'archive:Pack/Volume 03.rar#Volume 03/Chapter 023',
      );
      expect(migrated.resolvedChapterIndex, 1);
      expect(migrated.currentPage, 1);
      expect(migrated.isProgressUnresolved, isFalse);
    },
  );

  test(
    'keeps unresolved flat archive progress when saved page disappears',
    () async {
      final root = databaseDirectory.path;
      final archivePath = '$root/Pack/Volume 03.rar';
      final old = Manga()
        ..sourceKey = '$root::Pack'
        ..title = 'Pack'
        ..rootPath = root
        ..relativePath = 'Pack'
        ..folderPath = '$root/Pack'
        ..chapters = [
          MangaChapter.from(
            title: 'Volume 03',
            source: archivePath,
            isArchive: true,
            stableKey: 'archive:Pack/Volume 03.rar',
            pages: [
              MangaPage.archive(
                source: archivePath,
                entry: 'Volume 03/removed/07.jpg',
              ),
            ],
          ),
        ]
        ..currentChapterKey = 'archive:Pack/Volume 03.rar'
        ..currentPage = 0
        ..lastReadAt = DateTime(2026, 1, 1);
      await isar.writeTxn(() => isar.mangas.put(old));

      final incoming = Manga()
        ..sourceKey = '$root::Pack'
        ..title = 'Pack'
        ..rootPath = root
        ..relativePath = 'Pack'
        ..folderPath = '$root/Pack'
        ..chapters = [
          MangaChapter.from(
            title: 'Chapter 023',
            source: archivePath,
            isArchive: true,
            stableKey: 'archive:Pack/Volume 03.rar#Volume 03/Chapter 023',
            pages: [
              MangaPage.archive(
                source: archivePath,
                entry: 'Volume 03/Chapter 023/01.jpg',
              ),
            ],
          ),
        ];
      final kept = (await repository.reconcileScan(root, [incoming])).single;
      expect(kept.currentChapterKey, 'archive:Pack/Volume 03.rar');
      expect(kept.currentPage, 0);
      expect(kept.isProgressUnresolved, isTrue);
    },
  );

  test('completion persists across rescans and chapter reordering', () async {
    final root = databaseDirectory.path;
    final first = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['a.jpg'],
          ['b.jpg'],
        ],
      ),
    ])).single;
    await repository.saveProgressByKey(first.id, 'chapter-2', 0);
    final completed = await repository.completeManga(first.id);
    expect(completed!.completed, isTrue);
    final completedAt = (await repository.getMangaById(first.id))!.completedAt;
    expect(completedAt, isNotNull);

    final rescanned = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['new.jpg'],
          ['a.jpg'],
          ['b.jpg'],
        ],
      ),
    ])).single;
    expect(rescanned.completed, isTrue);
    expect(rescanned.completedAt, completedAt);
    expect(rescanned.currentChapterKey, 'chapter-2');
    expect(rescanned.currentPage, 0);
  });

  test(
    'renamed chapter progress migrates by fingerprint and page size',
    () async {
      final root = databaseDirectory.path;
      final files = Directory.systemTemp.createTempSync('hialyth_progress_fp_');
      addTearDown(() => files.deleteSync(recursive: true));
      final small = File('${files.path}/old-small.png')
        ..writeAsBytesSync([1, 2, 3, 4]);
      final large = File('${files.path}/old-large.png')
        ..writeAsBytesSync([5, 6, 7, 8, 9, 10, 11]);
      final newSmall = File('${files.path}/new-small.png')
        ..writeAsBytesSync([1, 2, 3, 4]);
      final newLarge = File('${files.path}/new-large.png')
        ..writeAsBytesSync([5, 6, 7, 8, 9, 10, 11]);

      final oldChapter = MangaChapter.from(
        title: 'Chapter 1',
        source: files.path,
        stableKey: 'old-key',
        pages: [
          MangaPage.image(source: small.path, size: 4),
          MangaPage.image(source: large.path, size: 7),
        ],
      );
      applyMangaChapterFingerprints(oldChapter);
      expect(oldChapter.sizeSignature, isNotNull);
      final oldManga = Manga()
        ..sourceKey = '$root::Title'
        ..title = 'Title'
        ..rootPath = root
        ..relativePath = 'Title'
        ..folderPath = '$root/Title'
        ..chapters = [oldChapter];
      final saved = (await repository.reconcileScan(root, [oldManga])).single;
      await repository.saveProgressByKey(saved.id, 'old-key', 1);

      final newChapter = MangaChapter.from(
        title: 'Renamed Chapter',
        source: files.path,
        stableKey: 'new-key',
        pages: [
          MangaPage.image(source: newSmall.path, size: 4),
          MangaPage.image(source: newLarge.path, size: 7),
        ],
      );
      applyMangaChapterFingerprints(newChapter);
      final incoming = Manga()
        ..sourceKey = '$root::Title'
        ..title = 'Title'
        ..rootPath = root
        ..relativePath = 'Title'
        ..folderPath = '$root/Title'
        ..chapters = [newChapter];

      var hashCalls = 0;
      final migrated = (await repository.reconcileScan(
        root,
        [incoming],
        hashChapter: (chapter) async {
          hashCalls++;
          return MangaContentHashService().hashChapter(chapter);
        },
      )).single;
      expect(hashCalls, 0);
      expect(migrated.currentChapterKey, 'new-key');
      expect(migrated.currentPage, 1);
      expect(migrated.isProgressUnresolved, isFalse);
      expect(migrated.chapters.single.stableKey, 'new-key');
    },
  );

  test(
    'legacy record with contentHash hashes unmatched new chapters once',
    () async {
      final root = databaseDirectory.path;
      final files = Directory.systemTemp.createTempSync(
        'hialyth_progress_legacy_',
      );
      addTearDown(() => files.deleteSync(recursive: true));
      final oldSmall = File('${files.path}/old-small.png')
        ..writeAsBytesSync([1, 2, 3, 4]);
      final oldLarge = File('${files.path}/old-large.png')
        ..writeAsBytesSync([5, 6, 7, 8, 9, 10, 11]);
      final newSmall = File('${files.path}/new-small.png')
        ..writeAsBytesSync([1, 2, 3, 4]);
      final newLarge = File('${files.path}/new-large.png')
        ..writeAsBytesSync([5, 6, 7, 8, 9, 10, 11]);

      final oldChapter = MangaChapter.from(
        title: 'Legacy Chapter',
        source: files.path,
        stableKey: 'old-key',
        pages: [
          MangaPage.image(source: oldSmall.path),
          MangaPage.image(source: oldLarge.path),
        ],
      );
      final oldHash = await MangaContentHashService().hashChapter(oldChapter);
      expect(oldHash, isNotNull);
      expect(oldChapter.pageCount, 2);
      final oldManga = Manga()
        ..sourceKey = '$root::Title'
        ..title = 'Title'
        ..rootPath = root
        ..relativePath = 'Title'
        ..folderPath = '$root/Title'
        ..chapters = [oldChapter];
      final saved = (await repository.reconcileScan(root, [oldManga])).single;
      await repository.saveProgressByKey(saved.id, 'old-key', 1);

      Manga incomingManga() {
        final chapter = MangaChapter.from(
          title: 'Renamed Legacy',
          source: files.path,
          stableKey: 'new-key',
          pages: [
            MangaPage.image(source: newSmall.path, size: 4),
            MangaPage.image(source: newLarge.path, size: 7),
          ],
        );
        applyMangaChapterFingerprints(chapter);
        return Manga()
          ..sourceKey = '$root::Title'
          ..title = 'Title'
          ..rootPath = root
          ..relativePath = 'Title'
          ..folderPath = '$root/Title'
          ..chapters = [chapter];
      }

      var hashCalls = 0;
      final migrated = (await repository.reconcileScan(
        root,
        [incomingManga()],
        hashChapter: (chapter) async {
          hashCalls++;
          return MangaContentHashService().hashChapter(chapter);
        },
      )).single;
      expect(hashCalls, 1);
      expect(migrated.currentChapterKey, 'new-key');
      expect(migrated.currentPage, 1);
      expect(migrated.isProgressUnresolved, isFalse);
      expect(migrated.chapters.single.contentHash, oldHash);
      expect(migrated.chapters.single.pages[1].contentHash, isNotEmpty);

      final again = (await repository.reconcileScan(
        root,
        [incomingManga()],
        hashChapter: (chapter) async {
          hashCalls++;
          return MangaContentHashService().hashChapter(chapter);
        },
      )).single;
      expect(hashCalls, 1);
      expect(again.currentChapterKey, 'new-key');
      expect(again.currentPage, 1);
    },
  );

  test('ambiguous fingerprint chapter match stays unresolved', () async {
    final root = databaseDirectory.path;
    final oldChapter = MangaChapter.from(
      title: 'Chapter 9',
      source: 'old-source',
      stableKey: 'old-key',
      pages: [MangaPage.image(source: 'old-page.png', size: 4)],
    );
    applyMangaChapterFingerprints(oldChapter);
    final oldManga = Manga()
      ..sourceKey = '$root::Title'
      ..title = 'Title'
      ..rootPath = root
      ..relativePath = 'Title'
      ..folderPath = '$root/Title'
      ..chapters = [oldChapter];
    final saved = (await repository.reconcileScan(root, [oldManga])).single;
    await repository.saveProgressByKey(saved.id, 'old-key', 0);

    final incoming = Manga()
      ..sourceKey = '$root::Title'
      ..title = 'Title'
      ..rootPath = root
      ..relativePath = 'Title'
      ..folderPath = '$root/Title'
      ..chapters = [
        for (final title in ['Chapter 1', 'Chapter 2'])
          () {
            final chapter = MangaChapter.from(
              title: title,
              source: 'new-source-$title',
              stableKey: 'new-$title',
              pages: [MangaPage.image(source: 'new-page-$title.png', size: 4)],
            );
            applyMangaChapterFingerprints(chapter);
            return chapter;
          }(),
      ];
    final migrated = (await repository.reconcileScan(root, [incoming])).single;
    expect(migrated.currentChapterKey, 'old-key');
    expect(migrated.isProgressUnresolved, isTrue);
  });

  test(
    'ambiguous page match on renamed chapter leaves progress unresolved',
    () async {
      final root = databaseDirectory.path;
      final oldChapter = MangaChapter.from(
        title: 'Chapter 1',
        source: 'old-source',
        stableKey: 'old-key',
        pages: [MangaPage.image(source: 'old-page.png', size: 4)],
      );
      applyMangaChapterFingerprints(oldChapter);
      final oldManga = Manga()
        ..sourceKey = '$root::Title'
        ..title = 'Title'
        ..rootPath = root
        ..relativePath = 'Title'
        ..folderPath = '$root/Title'
        ..chapters = [oldChapter];
      final saved = (await repository.reconcileScan(root, [oldManga])).single;
      await repository.saveProgressByKey(saved.id, 'old-key', 0);

      final newChapter = MangaChapter.from(
        title: 'Chapter 1',
        source: 'new-source',
        stableKey: 'new-key',
        pages: [
          MangaPage.image(source: 'new-page-1.png', size: 4),
          MangaPage.image(source: 'new-page-2.png', size: 4),
        ],
      );
      applyMangaChapterFingerprints(newChapter);
      final incoming = Manga()
        ..sourceKey = '$root::Title'
        ..title = 'Title'
        ..rootPath = root
        ..relativePath = 'Title'
        ..folderPath = '$root/Title'
        ..chapters = [newChapter];
      final migrated = (await repository.reconcileScan(root, [
        incoming,
      ])).single;
      expect(migrated.currentChapterKey, 'old-key');
      expect(migrated.isProgressUnresolved, isTrue);
    },
  );
}
