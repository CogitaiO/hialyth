import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_content_hash.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_duplicates.dart';
import 'package:nekaido_pre/data/services/manga_fingerprints.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/domain/media_status.dart';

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
  TestWidgetsFlutterBinding.ensureInitialized();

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

  test(
    'reading status and collections survive refresh, rescan and reopen',
    () async {
      final root = databaseDirectory.path;
      Manga scan() => _manga(
        root: root,
        relativePath: 'Book',
        title: 'Book',
        chapters: [
          ['a', 'b', 'c'],
        ],
      );
      final original = (await repository.reconcileScan(root, [scan()])).single;
      final id = original.id;
      expect(original.libraryStatus, MediaStatus.planned);
      final bookmark = await repository.saveProgress(id, 0, 1);
      final started = (await repository.getMangaById(id))!;
      expect(started.readingStatus, isNull);
      expect(started.libraryStatus, MediaStatus.active);
      await repository.updateReadingStatus(id, MediaStatus.completed);
      expect((await repository.getMangaById(id))!.completed, isTrue);
      await repository.updateReadingStatus(id, MediaStatus.dropped);
      expect(await repository.addToCollection(id, '  Shared '), isTrue);
      expect(await repository.addToCollection(id, 'Shared'), isTrue);
      expect(await repository.addToCollection(id, '  '), isFalse);
      await repository.updateMetadata(
        id,
        expected: started,
        description: 'Story',
        genres: [],
        alternativeTitles: [],
        author: '',
        status: 'Ongoing',
        year: null,
        metadataSource: 'sample',
        externalId: '4',
        metadataCoverUrl: null,
        metadataCoverCachePath: null,
        metadataUpdatedAt: DateTime.now(),
      );
      await repository.reconcileScan(root, [scan()]);
      await isar.close();
      isar = await Isar.open(
        [MangaSchema],
        name: 'manga',
        directory: root,
        inspector: false,
      );
      repository = MangaRepository(isar);
      final restored = (await repository.getMangaById(id))!;
      expect(restored.customCollections, ['Shared']);
      expect(restored.libraryStatus, MediaStatus.dropped);
      expect(restored.completed, isFalse);
      expect(restored.completedAt, isNull);
      expect(restored.status, 'Ongoing');
      expect(restored.lastReadAt, started.lastReadAt);
      expect(await repository.getProgress(id), bookmark);
      await repository.completeManga(id);
      expect(
        (await repository.getMangaById(id))!.libraryStatus,
        MediaStatus.completed,
      );
      expect(await repository.addToCollection(id + 1, 'Shared'), isFalse);
      expect(
        await repository.updateReadingStatus(id + 1, MediaStatus.planned),
        isFalse,
      );
    },
  );

  test(
    'merging titles retains the primary status and the union of memberships',
    () {
      final first = Manga()
        ..coverCachePath = 'primary.cover'
        ..coverSourceKey = 'manual:left'
        ..readingStatus = MediaStatus.dropped
        ..customCollections = ['Shared', 'Books'];
      final second = Manga()
        ..coverCachePath = 'chosen.cover'
        ..coverSourceKey = 'manual:right'
        ..readingStatus = MediaStatus.completed
        ..completed = true
        ..customCollections = ['Shared', 'Finished'];
      mergeTitleInto(first, second);
      expect(first.customCollections, ['Shared', 'Books', 'Finished']);
      expect(first.libraryStatus, MediaStatus.dropped);
      expect(first.completed, isFalse);
      expect(first.coverCachePath, 'primary.cover');
      expect(first.coverSourceKey, 'manual:left');
    },
  );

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
      final lastedBefore = (await repository.getMangaById(first.id))!
          .lastReadAt!;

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
    'unchanged duplicate resolution skips writes and library emissions',
    () async {
      final root = databaseDirectory.path;
      final seeded = await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Alpha',
          title: 'Alpha',
          chapters: [
            ['a1.jpg', 'a2.jpg'],
            ['b1.jpg'],
          ],
        ),
        _manga(
          root: root,
          relativePath: 'Beta',
          title: 'Beta',
          chapters: [
            ['x1.jpg'],
          ],
        ),
      ]);
      expect(seeded, hasLength(2));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final events = <List<Manga>>[];
      final subscription = repository.watchLibrary().skip(1).listen(events.add);
      addTearDown(subscription.cancel);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(events, isEmpty);

      final resolved = await repository.resolveLibraryDuplicates(
        const MangaScanOptions(),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(resolved.map((manga) => manga.title), ['Alpha', 'Beta']);
      expect(events, isEmpty);
      expect((await repository.getAllMangas()).map((manga) => manga.title), [
        'Alpha',
        'Beta',
      ]);
    },
  );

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
    'two missing scans keep an unresolved chapter and restore it after reopen',
    () async {
      final root = databaseDirectory.path;
      Manga fullScan() => _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['a1.jpg'],
          ['b1.jpg', 'b2.jpg', 'b3.jpg'],
          ['c1.jpg'],
        ],
      );
      Manga missingScan() {
        final manga = fullScan();
        manga.chapters.removeAt(1);
        return manga;
      }

      final seeded = (await repository.reconcileScan(root, [
        fullScan(),
      ])).single;
      await repository.saveProgressByKey(seeded.id, 'chapter-2', 2);

      final firstMissing = (await repository.reconcileScan(root, [
        missingScan(),
      ])).single;
      expect(firstMissing.currentChapterKey, 'chapter-2');
      expect(firstMissing.currentPage, 2);
      expect(firstMissing.isProgressUnresolved, isTrue);

      final secondMissing = (await repository.reconcileScan(root, [
        missingScan(),
      ])).single;
      expect(secondMissing.id, seeded.id);
      expect(secondMissing.currentChapterKey, 'chapter-2');
      expect(secondMissing.currentPage, 2);
      expect(secondMissing.isProgressUnresolved, isTrue);
      expect(
        MangaRepository.progressFor(secondMissing),
        const MangaProgress(
          chapterKey: 'chapter-2',
          chapter: 1,
          page: 2,
          unresolved: true,
        ),
      );

      await isar.close();
      isar = await Isar.open(
        [MangaSchema],
        name: 'manga',
        directory: databaseDirectory.path,
        inspector: false,
      );
      repository = MangaRepository(isar);
      final reopened = (await repository.getMangaById(seeded.id))!;
      expect(reopened.currentChapterKey, 'chapter-2');
      expect(reopened.currentPage, 2);
      expect(reopened.isProgressUnresolved, isTrue);

      final restored = (await repository.reconcileScan(root, [
        fullScan(),
      ])).single;
      expect(restored.currentChapterKey, 'chapter-2');
      expect(restored.resolvedChapterIndex, 1);
      expect(restored.currentPage, 2);
      expect(restored.isProgressUnresolved, isFalse);
    },
  );

  test(
    'removing the current chapter preserves page until an equivalent returns',
    () async {
      final root = databaseDirectory.path;
      Manga scan({required bool withMiddle}) => _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['a1.jpg'],
          if (withMiddle) ['b1.jpg', 'b2.jpg', 'b3.jpg'],
          ['c1.jpg'],
        ],
      );
      // Keep the original chapter keys when the middle chapter is absent.
      final full = scan(withMiddle: true);
      final seeded = (await repository.reconcileScan(root, [full])).single;
      await repository.saveProgressByKey(seeded.id, 'chapter-2', 2);

      final removed = (await repository.removeChapter(seeded.id, 'chapter-2'))!;
      expect(removed.chapters.map((c) => c.stableKey), [
        'chapter-1',
        'chapter-3',
      ]);
      expect(removed.currentChapterKey, 'chapter-2');
      expect(removed.currentPage, 2);
      expect(removed.isProgressUnresolved, isTrue);
      expect(
        MangaRepository.progressFor(removed),
        const MangaProgress(
          chapterKey: 'chapter-2',
          chapter: 1,
          page: 2,
          unresolved: true,
        ),
      );

      final restored = (await repository.reconcileScan(root, [
        scan(withMiddle: true),
      ])).single;
      expect(restored.currentChapterKey, 'chapter-2');
      expect(restored.resolvedChapterIndex, 1);
      expect(restored.currentPage, 2);
      expect(restored.isProgressUnresolved, isFalse);

      // Removing the last remaining current chapter also keeps its raw page.
      final singleRoot = '${databaseDirectory.path}/single';
      final single = (await repository.reconcileScan(singleRoot, [
        _manga(
          root: singleRoot,
          relativePath: 'Solo',
          title: 'Solo',
          chapters: [
            ['p1.jpg', 'p2.jpg', 'p3.jpg'],
          ],
        ),
      ])).single;
      await repository.saveProgressByKey(single.id, 'chapter-1', 2);
      final empty = (await repository.removeChapter(single.id, 'chapter-1'))!;
      expect(empty.chapters, isEmpty);
      expect(empty.currentChapterKey, 'chapter-1');
      expect(empty.currentPage, 2);
      expect(empty.isProgressUnresolved, isTrue);
      final soloRestored = (await repository.reconcileScan(singleRoot, [
        _manga(
          root: singleRoot,
          relativePath: 'Solo',
          title: 'Solo',
          chapters: [
            ['p1.jpg', 'p2.jpg', 'p3.jpg'],
          ],
        ),
      ])).single;
      expect(soloRestored.currentChapterKey, 'chapter-1');
      expect(soloRestored.currentPage, 2);
      expect(soloRestored.isProgressUnresolved, isFalse);
    },
  );

  test(
    'removing a chapter does not re-attribute a keyless bookmark elsewhere',
    () async {
      final root = databaseDirectory.path;
      final seeded = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Legacy',
          title: 'Legacy',
          withKeys: false,
          chapters: [
            ['a1.jpg', 'a2.jpg', 'a3.jpg'],
            ['b1.jpg', 'b2.jpg', 'b3.jpg'],
            ['c1.jpg', 'c2.jpg', 'c3.jpg'],
          ],
        ),
      ])).single;
      final keys = seeded.chapters.map((chapter) => chapter.stableKey).toList();
      await isar.writeTxn(() async {
        final current = (await isar.mangas.get(seeded.id))!;
        current
          ..currentChapterKey = ''
          ..currentChapter = 0
          ..currentPage = 2
          ..lastReadAt = DateTime(2026, 1, 1);
        await isar.mangas.put(current);
      });

      final removedOther = (await repository.removeChapter(
        seeded.id,
        keys[1],
      ))!;
      expect(removedOther.currentChapterKey, isEmpty);
      expect(removedOther.currentChapter, 0);
      expect(removedOther.currentPage, 2);

      await isar.writeTxn(() async {
        final current = (await isar.mangas.get(seeded.id))!;
        current
          ..currentChapterKey = ''
          ..currentChapter = 1
          ..currentPage = 2;
        await isar.mangas.put(current);
      });
      final removedEarlier = (await repository.removeChapter(
        seeded.id,
        keys[0],
      ))!;
      expect(removedEarlier.currentChapterKey, isEmpty);
      expect(removedEarlier.currentChapter, 0);
      expect(removedEarlier.currentPage, 2);

      await isar.writeTxn(() async {
        final current = (await isar.mangas.get(seeded.id))!;
        current
          ..currentChapterKey = ''
          ..currentChapter = 0
          ..currentPage = 2;
        await isar.mangas.put(current);
      });
      final removedCurrent = (await repository.removeChapter(
        seeded.id,
        keys[2],
      ))!;
      expect(removedCurrent.currentChapterKey, keys[2]);
      expect(removedCurrent.currentPage, 2);
    },
  );

  test(
    'removing a different chapter keeps an unresolved key and raw page',
    () async {
      final root = databaseDirectory.path;
      final seeded = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Title',
          title: 'Title',
          chapters: [
            ['a1.jpg'],
            ['b1.jpg', 'b2.jpg', 'b3.jpg'],
            ['c1.jpg'],
          ],
        ),
      ])).single;
      await repository.saveProgressByKey(seeded.id, 'chapter-2', 2);

      final withoutCurrent = (await repository.removeChapter(
        seeded.id,
        'chapter-2',
      ))!;
      expect(withoutCurrent.currentChapterKey, 'chapter-2');
      expect(withoutCurrent.currentPage, 2);
      expect(withoutCurrent.isProgressUnresolved, isTrue);

      final removedOther = (await repository.removeChapter(
        seeded.id,
        'chapter-3',
      ))!;
      expect(removedOther.chapters.map((chapter) => chapter.stableKey), [
        'chapter-1',
      ]);
      expect(removedOther.currentChapterKey, 'chapter-2');
      expect(removedOther.currentPage, 2);
      expect(removedOther.isProgressUnresolved, isTrue);
      expect(
        MangaRepository.progressFor(removedOther),
        const MangaProgress(
          chapterKey: 'chapter-2',
          chapter: 0,
          page: 2,
          unresolved: true,
        ),
      );
      expect((await repository.getMangaById(seeded.id))!.currentPage, 2);
    },
  );

  test(
    'empty archive replacement preserves manga identity and saved progress',
    () async {
      final root = Directory('${databaseDirectory.path}/library')..createSync();
      final archive = File('${root.path}/Series/Volume 01.cbz')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(
          buildCbz({
            '001.jpg': [1],
            '002.jpg': [2],
          }),
        );
      final covers = Directory('${databaseDirectory.path}/covers');
      final scanner = MangaScanner(
        coverCache: MangaCoverCache(covers),
        background: false,
      );
      final firstScan = await scanner.scan(root.path);
      final seeded = (await repository.reconcileScan(
        root.path,
        firstScan.mangas,
        failedLocations: firstScan.failedLocations,
      )).single;
      final chapterKey = firstScan.mangas.single.chapters.first.stableKey;
      await repository.saveProgressByKey(seeded.id, chapterKey, 1);

      archive.writeAsBytesSync(
        buildCbz({
          'notes.txt': [1, 2, 3],
        }),
      );
      final damagedScan = await scanner.scan(root.path);
      expect(damagedScan.failedLocations, contains(archive.path));
      final kept = (await repository.reconcileScan(
        root.path,
        damagedScan.mangas,
        failedLocations: damagedScan.failedLocations,
      )).single;
      expect(kept.id, seeded.id);
      expect(kept.currentChapterKey, chapterKey);
      expect(kept.currentPage, 1);

      archive.writeAsBytesSync(
        buildCbz({
          '001.jpg': [1],
          '002.jpg': [2],
        }),
      );
      final restoredScan = await scanner.scan(root.path);
      final restored = (await repository.reconcileScan(
        root.path,
        restoredScan.mangas,
        failedLocations: restoredScan.failedLocations,
      )).single;
      expect(restored.id, seeded.id);
      expect(restored.currentChapterKey, chapterKey);
      expect(restored.currentPage, 1);
    },
  );

  test('two failed scans around reopen preserve identity, progress, cover and metadata', () async {
    final root = Directory('${databaseDirectory.path}/library')..createSync();
    final archive = File('${root.path}/Series/Volume 01.cbz')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(
        buildCbz({
          '001.jpg': [1],
          '002.jpg': [2],
        }),
      );
    final covers = Directory('${databaseDirectory.path}/covers');
    final scanner = MangaScanner(
      coverCache: MangaCoverCache(covers),
      background: false,
    );
    final firstScan = await scanner.scan(root.path);
    final seeded = (await repository.reconcileScan(
      root.path,
      firstScan.mangas,
      failedLocations: firstScan.failedLocations,
    )).single;
    final chapterKey = seeded.chapters.single.stableKey;
    await repository.saveProgressByKey(seeded.id, chapterKey, 1);
    final manualCover = File('${databaseDirectory.path}/manual-cover.png')
      ..writeAsBytesSync([9]);
    await repository.setManualCover(
      seeded.id,
      manualCover.path,
      focus: MangaCoverFocus.right,
    );
    final metadataUpdatedAt = DateTime(2026, 2, 3, 4, 5, 6);
    await repository.updateMetadata(
      seeded.id,
      description: 'Preserved synopsis',
      genres: const ['Action', 'Adventure'],
      alternativeTitles: const ['Alt Title'],
      author: 'Preserved Author',
      status: 'ongoing',
      year: 2025,
      metadataSource: 'shikimori',
      externalId: '12345',
      metadataCoverUrl: 'https://example.test/cover.jpg',
      metadataCoverCachePath: '${databaseDirectory.path}/metadata.jpg',
      metadataUpdatedAt: metadataUpdatedAt,
    );

    Future<Manga> failedScan() async {
      archive.writeAsBytesSync(
        buildCbz({
          'notes.txt': [1, 2, 3],
        }),
      );
      final scan = await scanner.scan(root.path);
      expect(scan.mangas, isEmpty);
      expect(scan.failedLocations, contains(archive.path));
      expect(scan.warnings.single, contains('Volume 01.cbz'));
      return (await repository.reconcileScan(
        root.path,
        scan.mangas,
        failedLocations: scan.failedLocations,
      )).single;
    }

    void expectPreserved(Manga manga) {
      expect(manga.id, seeded.id);
      expect(manga.currentChapterKey, chapterKey);
      expect(manga.currentPage, 1);
      expect(manga.coverSourceKey, 'manual:right');
      expect(manga.coverCachePath, manualCover.path);
      expect(manga.description, 'Preserved synopsis');
      expect(manga.genres, ['Action', 'Adventure']);
      expect(manga.alternativeTitles, ['Alt Title']);
      expect(manga.author, 'Preserved Author');
      expect(manga.status, 'ongoing');
      expect(manga.year, 2025);
      expect(manga.metadataSource, 'shikimori');
      expect(manga.externalId, '12345');
      expect(manga.metadataCoverUrl, 'https://example.test/cover.jpg');
      expect(
        manga.metadataCoverCachePath,
        '${databaseDirectory.path}/metadata.jpg',
      );
      expect(manga.metadataUpdatedAt, metadataUpdatedAt);
    }

    expectPreserved(await failedScan());

    await isar.close();
    isar = await Isar.open(
      [MangaSchema],
      name: 'manga',
      directory: databaseDirectory.path,
      inspector: false,
    );
    repository = MangaRepository(isar);

    expectPreserved(await failedScan());
    expect((await repository.getAllMangas()).single.id, seeded.id);

    archive.writeAsBytesSync(
      buildCbz({
        '001.jpg': [1],
        '002.jpg': [2],
      }),
    );
    final repairedScan = await scanner.scan(root.path);
    expect(repairedScan.failedLocations, isEmpty);
    final restored = (await repository.reconcileScan(
      root.path,
      repairedScan.mangas,
      failedLocations: repairedScan.failedLocations,
    )).single;
    expectPreserved(restored);
    expect(restored.resolvedChapterIndex, 0);
    expect(restored.isProgressUnresolved, isFalse);
  });

  test('repeated empty archive scans warn and keep the record until the file is removed', () async {
    final root = Directory('${databaseDirectory.path}/library')..createSync();
    final archive = File('${root.path}/Series/Volume 01.cbz')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(
        buildCbz({
          '001.jpg': [1],
          '002.jpg': [2],
        }),
      );
    final scanner = MangaScanner(
      coverCache: MangaCoverCache(
        Directory('${databaseDirectory.path}/covers'),
      ),
      background: false,
    );
    final firstScan = await scanner.scan(root.path);
    final seeded = (await repository.reconcileScan(
      root.path,
      firstScan.mangas,
      failedLocations: firstScan.failedLocations,
    )).single;
    final chapterKey = seeded.chapters.single.stableKey;
    await repository.saveProgressByKey(seeded.id, chapterKey, 1);

    archive.writeAsBytesSync(
      buildCbz({
        'notes.txt': [1, 2, 3],
      }),
    );
    for (var pass = 0; pass < 2; pass++) {
      final scan = await scanner.scan(root.path);
      expect(scan.mangas, isEmpty);
      expect(scan.failedLocations, contains(archive.path));
      expect(scan.warnings.single, contains('Volume 01.cbz'));
      final kept = (await repository.reconcileScan(
        root.path,
        scan.mangas,
        failedLocations: scan.failedLocations,
      )).single;
      expect(kept.id, seeded.id);
      expect(kept.currentChapterKey, chapterKey);
      expect(kept.currentPage, 1);
    }

    archive.deleteSync();
    final removedScan = await scanner.scan(root.path);
    expect(removedScan.mangas, isEmpty);
    expect(removedScan.failedLocations, isEmpty);
    expect(removedScan.warnings, isEmpty);
    final afterRemoval = await repository.reconcileScan(
      root.path,
      removedScan.mangas,
      failedLocations: removedScan.failedLocations,
    );
    expect(afterRemoval, isEmpty);
    expect(await repository.getMangaById(seeded.id), isNull);
  });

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

  test('saveManga preserves fresh progress, metadata and completion', () async {
    final root = databaseDirectory.path;
    final saved = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        relativePath: 'Title',
        title: 'Title',
        chapters: [
          ['a.jpg', 'b.jpg'],
          ['c.jpg'],
        ],
      ),
    ])).single;
    final stale = (await repository.getMangaById(saved.id))!;
    stale.chapters[0]
      ..contentHash = 'manual-hash'
      ..pages[0].contentHash = 'manual-page-hash';

    await repository.saveProgressByKey(saved.id, 'chapter-2', 0);
    await repository.completeManga(saved.id);
    final completedAt = (await repository.getMangaById(saved.id))!.completedAt;
    final metadataUpdatedAt = DateTime(2026, 3, 4, 5, 6, 7);
    await repository.updateMetadata(
      saved.id,
      description: 'Fresh description',
      genres: const ['Fresh Genre'],
      alternativeTitles: const ['Fresh Alt'],
      author: 'Fresh Author',
      status: 'ongoing',
      year: 2026,
      metadataSource: 'fresh-source',
      externalId: 'fresh-id',
      metadataCoverUrl: 'https://example.test/cover.jpg',
      metadataCoverCachePath: '/cache/fresh.jpg',
      metadataUpdatedAt: metadataUpdatedAt,
    );

    await repository.saveManga(stale);

    final stored = (await repository.getMangaById(saved.id))!;
    expect(stored.currentChapterKey, 'chapter-2');
    expect(stored.currentPage, 0);
    expect(stored.completed, isTrue);
    expect(stored.completedAt, completedAt);
    expect(stored.description, 'Fresh description');
    expect(stored.genres, ['Fresh Genre']);
    expect(stored.alternativeTitles, ['Fresh Alt']);
    expect(stored.author, 'Fresh Author');
    expect(stored.status, 'ongoing');
    expect(stored.year, 2026);
    expect(stored.metadataSource, 'fresh-source');
    expect(stored.externalId, 'fresh-id');
    expect(stored.metadataCoverUrl, 'https://example.test/cover.jpg');
    expect(stored.metadataCoverCachePath, '/cache/fresh.jpg');
    expect(stored.metadataUpdatedAt, metadataUpdatedAt);
    expect(stored.chapters[0].contentHash, 'manual-hash');
    expect(stored.chapters[0].pages[0].contentHash, 'manual-page-hash');
  });

  test('saveManga does not resurrect a deleted record', () async {
    final root = databaseDirectory.path;
    final saved = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        relativePath: 'Deleted',
        title: 'Deleted',
        chapters: [
          ['a.jpg'],
        ],
      ),
    ])).single;
    final stale = (await repository.getMangaById(saved.id))!;
    stale.chapters.single.contentHash = 'manual-hash';

    await repository.deleteManga(saved.id);
    await repository.saveManga(stale);

    expect(await repository.getMangaById(saved.id), isNull);
    expect(await repository.getAllMangas(), isEmpty);
  });

  test('saveManga does not revert a concurrent chapter merge', () async {
    final root = databaseDirectory.path;
    final incoming = _manga(
      root: root,
      relativePath: 'Merged',
      title: 'Merged',
      chapters: [
        ['a.jpg'],
        ['b.jpg'],
      ],
    );
    for (final chapter in incoming.chapters) {
      chapter
        ..duplicateGroup = 'chapter:merge-hash'
        ..contentHash = 'merge-hash';
    }
    final saved = (await repository.reconcileScan(root, [incoming])).single;
    final stale = (await repository.getMangaById(saved.id))!;
    stale.chapters.first.pages.first.contentHash = 'manual-page-hash';

    final merged = await repository.mergeChapters(
      saved.id,
      'chapter:merge-hash',
      contentHash: 'merge-hash',
    );
    expect(merged!.chapters, hasLength(1));
    await repository.saveManga(stale);

    final stored = (await repository.getMangaById(saved.id))!;
    expect(stored.chapters, hasLength(1));
    expect(
      stored.chapters.single.mergedSourceKeys,
      containsAll(['chapter-1', 'chapter-2']),
    );
    expect(stored.chapters.single.pages.first.contentHash, 'manual-page-hash');
  });

  test('saveManga skips hashes when sourceStamp changed', () async {
    final root = databaseDirectory.path;
    Manga incoming(String stamp) {
      final chapter = MangaChapter.from(
        title: 'Chapter 1',
        source: '$root/Series/ch-1',
        stableKey: 'chapter-1',
        pages: [
          MangaPage.image(source: 'page-1.png', size: 10),
          MangaPage.image(source: 'page-2.png', size: 20),
        ],
      )..sourceStamp = stamp;
      applyMangaChapterFingerprints(chapter);
      return Manga()
        ..sourceKey = '$root::Series'
        ..title = 'Series'
        ..rootPath = root
        ..relativePath = 'Series'
        ..folderPath = '$root/Series'
        ..chapters = [chapter];
    }

    final saved = (await repository.reconcileScan(root, [
      incoming('stamp-1'),
    ])).single;
    final stale = (await repository.getMangaById(saved.id))!;
    stale.chapters.single
      ..contentHash = 'stale-hash'
      ..pages[0].contentHash = 'stale-page-1'
      ..pages[1].contentHash = 'stale-page-2';

    await repository.reconcileScan(root, [incoming('stamp-2')]);
    await repository.saveManga(stale);

    final stored = (await repository.getMangaById(saved.id))!;
    expect(stored.chapters.single.sourceStamp, 'stamp-2');
    expect(stored.chapters.single.contentHash, isEmpty);
    expect(
      stored.chapters.single.pages.every((page) => page.contentHash.isEmpty),
      isTrue,
    );
  });

  test(
    'duplicate resolution rebases on concurrent metadata and progress',
    () async {
      const root = 'content://provider/tree/metadata-race';
      final seeded = (await repository.reconcileScan(root, [
        _contentDuplicateManga(root),
      ])).single;
      await repository.saveProgressByKey(seeded.id, 'chapter-a', 0);

      final gate = _gateDocumentReads();
      final resolution = repository.resolveLibraryDuplicates(
        const MangaScanOptions(autoMerge: true),
      );
      await gate.started.future;

      final metadataUpdatedAt = DateTime(2026, 3, 4, 5, 6, 7);
      try {
        await repository.updateMetadata(
          seeded.id,
          description: 'Fresh description',
          genres: const ['Fresh Genre'],
          alternativeTitles: const ['Fresh Alt'],
          author: 'Fresh Author',
          status: 'ongoing',
          year: 2026,
          metadataSource: 'fresh-source',
          externalId: 'fresh-id',
          metadataCoverUrl: 'https://example.test/cover.jpg',
          metadataCoverCachePath: '/cache/fresh.jpg',
          metadataUpdatedAt: metadataUpdatedAt,
        );
        final newer = await repository.saveProgressByKey(
          seeded.id,
          'chapter-a',
          1,
        );
        expect(newer?.page, 1);
        await repository.completeManga(seeded.id);
      } finally {
        gate.release.complete();
      }

      final resolved = await resolution;
      expect(resolved, hasLength(1));
      expect(resolved.single.chapters, hasLength(1));
      final stored = await repository.getMangaById(seeded.id);
      expect(stored, isNotNull);
      expect(stored!.description, 'Fresh description');
      expect(stored.genres, ['Fresh Genre']);
      expect(stored.alternativeTitles, ['Fresh Alt']);
      expect(stored.author, 'Fresh Author');
      expect(stored.status, 'ongoing');
      expect(stored.year, 2026);
      expect(stored.metadataSource, 'fresh-source');
      expect(stored.externalId, 'fresh-id');
      expect(stored.metadataCoverUrl, 'https://example.test/cover.jpg');
      expect(stored.metadataCoverCachePath, '/cache/fresh.jpg');
      expect(stored.metadataUpdatedAt, metadataUpdatedAt);
      expect(stored.completed, isTrue);
      expect(stored.completedAt, isNotNull);
      expect(
        await repository.getProgress(seeded.id),
        const MangaProgress(
          chapterKey: 'chapter-a',
          chapter: 0,
          page: 1,
          completed: true,
        ),
      );
      expect(
        stored.chapters.single.mergedSourceKeys,
        containsAll(['chapter-a', 'chapter-b']),
      );
    },
  );

  test(
    'duplicate resolution keeps a record added after its snapshot',
    () async {
      const root = 'content://provider/tree/new-record-race';
      final seeded = (await repository.reconcileScan(root, [
        _contentDuplicateManga(root),
      ])).single;

      final gate = _gateDocumentReads();
      final resolution = repository.resolveLibraryDuplicates(
        const MangaScanOptions(autoMerge: true),
      );
      await gate.started.future;

      final otherRoot =
          '${databaseDirectory.path}${Platform.pathSeparator}other';
      late final Manga added;
      try {
        added = (await repository.reconcileScan(otherRoot, [
          _manga(
            root: otherRoot,
            relativePath: 'Added',
            title: 'Added',
            chapters: [
              ['new.jpg'],
            ],
          ),
        ])).single;
      } finally {
        gate.release.complete();
      }

      final resolved = await resolution;
      expect(
        resolved.map((manga) => manga.id),
        containsAll([seeded.id, added.id]),
      );
      expect(await repository.getMangaById(added.id), isNotNull);
      expect(
        (await repository.getAllMangas()).map((manga) => manga.id),
        containsAll([seeded.id, added.id]),
      );
      final resolvedSeed = resolved.firstWhere(
        (manga) => manga.id == seeded.id,
      );
      expect(resolvedSeed.chapters, hasLength(1));
    },
  );

  test('duplicate resolution does not resurrect a deleted record', () async {
    const root = 'content://provider/tree/delete-race';
    final seeded = (await repository.reconcileScan(root, [
      _contentDuplicateManga(root),
    ])).single;

    final gate = _gateDocumentReads();
    final resolution = repository.resolveLibraryDuplicates(
      const MangaScanOptions(autoMerge: true),
    );
    await gate.started.future;
    try {
      await repository.deleteManga(seeded.id);
      expect(await repository.getMangaById(seeded.id), isNull);
    } finally {
      gate.release.complete();
    }

    final resolved = await resolution;
    expect(resolved, isEmpty);
    expect(await repository.getMangaById(seeded.id), isNull);
    expect(await repository.getAllMangas(), isEmpty);
  });

  test('merged chapter progress resolves through mergedSourceKeys and split rescan', () async {
    final root = databaseDirectory.path;
    Manga splitChapters() {
      final manga = _manga(
        root: root,
        relativePath: 'Merged',
        title: 'Merged',
        chapters: [
          ['a1.jpg', 'a2.jpg'],
          ['b1.jpg', 'b2.jpg'],
        ],
      );
      for (final chapter in manga.chapters) {
        chapter
          ..duplicateGroup = 'chapter:merge-hash'
          ..contentHash = 'merge-hash';
      }
      return manga;
    }

    final seeded = (await repository.reconcileScan(root, [
      splitChapters(),
    ])).single;
    await repository.saveProgressByKey(seeded.id, 'chapter-2', 1);
    final merged = (await repository.mergeChapters(
      seeded.id,
      'chapter:merge-hash',
      contentHash: 'merge-hash',
    ))!;
    expect(merged.chapters, hasLength(1));
    final primary = merged.chapters.single;
    expect(primary.stableKey, 'chapter-1');
    expect(primary.mergedSourceKeys, containsAll(['chapter-1', 'chapter-2']));
    expect(
      await repository.getProgress(seeded.id),
      const MangaProgress(chapterKey: 'chapter-2', chapter: 0, page: 1),
    );

    final rescanned = (await repository.reconcileScan(root, [
      splitChapters(),
    ])).single;
    expect(rescanned.id, seeded.id);
    expect(rescanned.chapters.map((chapter) => chapter.stableKey), [
      'chapter-1',
      'chapter-2',
    ]);
    expect(rescanned.currentChapterKey, 'chapter-2');
    expect(rescanned.resolvedChapterIndex, 1);
    expect(rescanned.currentPage, 1);
    expect(rescanned.isProgressUnresolved, isFalse);
  });

  test(
    'progress on the pre-collision key resolves via alias after suffixing',
    () async {
      final root = databaseDirectory.path;
      final oldChapter = MangaChapter.from(
        title: 'Chapter 2',
        source: '$root/Title/1',
        stableKey: 'chapter-2',
        pages: [
          MangaPage.image(source: '$root/Title/1/b1.jpg', size: 4),
          MangaPage.image(source: '$root/Title/1/b2.jpg', size: 7),
        ],
      );
      applyMangaChapterFingerprints(oldChapter);
      final oldManga = Manga()
        ..sourceKey = '$root::Title'
        ..title = 'Title'
        ..rootPath = root
        ..relativePath = 'Title'
        ..folderPath = '$root/Title'
        ..chapters = [oldChapter];
      final seeded = (await repository.reconcileScan(root, [oldManga])).single;
      await repository.saveProgressByKey(seeded.id, 'chapter-2', 1);

      Manga collidingScan() {
        final other = MangaChapter.from(
          title: 'New Chapter',
          source: '$root/Title/new',
          stableKey: 'dup',
          pages: [MangaPage.image(source: '$root/Title/new/1.jpg', size: 9)],
        );
        applyMangaChapterFingerprints(other);
        final original = MangaChapter.from(
          title: 'Chapter 2',
          source: '$root/Title/1',
          stableKey: 'dup',
          pages: [
            MangaPage.image(source: '$root/Title/1/b1.jpg', size: 4),
            MangaPage.image(source: '$root/Title/1/b2.jpg', size: 7),
          ],
        );
        applyMangaChapterFingerprints(original);
        return Manga()
          ..sourceKey = '$root::Title'
          ..title = 'Title'
          ..rootPath = root
          ..relativePath = 'Title'
          ..folderPath = '$root/Title'
          ..chapters = [other, original];
      }

      final rescanned = (await repository.reconcileScan(root, [
        collidingScan(),
      ])).single;
      expect(rescanned.chapters.map((chapter) => chapter.stableKey), [
        'dup',
        'dup#1',
      ]);
      expect(rescanned.chapters[1].mergedSourceKeys, contains('chapter-2'));
      expect(rescanned.currentChapterKey, 'dup#1');
      expect(rescanned.resolvedChapterIndex, 1);
      expect(rescanned.currentPage, 1);
      expect(rescanned.isProgressUnresolved, isFalse);
      expect(rescanned.chapterIndexByKey('chapter-2'), 1);
      expect(
        await repository.getProgress(seeded.id),
        const MangaProgress(chapterKey: 'dup#1', chapter: 1, page: 1),
      );

      final savedByAlias = await repository.saveProgressByKey(
        seeded.id,
        'chapter-2',
        1,
      );
      expect(
        savedByAlias,
        const MangaProgress(chapterKey: 'chapter-2', chapter: 1, page: 1),
      );
      final afterAliasSave = (await repository.reconcileScan(root, [
        collidingScan(),
      ])).single;
      expect(
        afterAliasSave.chapters[1].mergedSourceKeys,
        contains('chapter-2'),
      );
      expect(afterAliasSave.currentChapterKey, 'dup#1');
      expect(afterAliasSave.resolvedChapterIndex, 1);
      expect(afterAliasSave.currentPage, 1);
    },
  );

  test(
    'resolved chapter key clamps a page beyond the shrunk page list',
    () async {
      final root = databaseDirectory.path;
      final seeded = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Title',
          title: 'Title',
          chapters: [
            ['a.jpg'],
            ['b1.jpg', 'b2.jpg', 'b3.jpg'],
          ],
        ),
      ])).single;
      await repository.saveProgressByKey(seeded.id, 'chapter-2', 2);

      final rescanned = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          relativePath: 'Title',
          title: 'Title',
          chapters: [
            ['a.jpg'],
            ['b1.jpg'],
          ],
        ),
      ])).single;
      expect(rescanned.currentChapterKey, 'chapter-2');
      expect(rescanned.resolvedChapterIndex, 1);
      expect(rescanned.currentPage, 0);
      expect(rescanned.isProgressUnresolved, isFalse);
      expect(
        await repository.getProgress(seeded.id),
        const MangaProgress(chapterKey: 'chapter-2', chapter: 1, page: 0),
      );
    },
  );

  test(
    'stale zero-chapter record is retained when its folder scan fails',
    () async {
      final root = databaseDirectory.path;
      final folderPath = '$root/Missing Folder';
      final stale = Manga()
        ..sourceKey = '$root::Missing Folder'
        ..title = 'Missing Folder'
        ..rootPath = root
        ..relativePath = 'Missing Folder'
        ..folderPath = folderPath
        ..currentChapterKey = 'chapter-1'
        ..currentPage = 2
        ..lastReadAt = DateTime(2026, 1, 1);
      await isar.writeTxn(() => isar.mangas.put(stale));

      final retained = await repository.reconcileScan(
        root,
        const [],
        failedLocations: {folderPath},
      );
      expect(retained, hasLength(1));
      expect(retained.single.sourceKey, stale.sourceKey);
      expect(retained.single.chapters, isEmpty);
      expect(retained.single.currentChapterKey, 'chapter-1');
      expect(retained.single.currentPage, 2);
      expect(await repository.getMangaById(stale.id), isNotNull);

      final removed = await repository.reconcileScan(root, const []);
      expect(removed, isEmpty);
      expect(await repository.getMangaById(stale.id), isNull);
    },
  );

  test('persists manga progress, chapters and metadata across actual Isar close and disk reopen', () async {
    final root = databaseDirectory.path;
    final seeded = (await repository.reconcileScan(root, [
      _manga(
          root: root,
          relativePath: 'Series',
          title: 'Persisted Manga',
          chapters: [
            ['p1.jpg', 'p2.jpg'],
            ['p3.jpg', 'p4.jpg', 'p5.jpg'],
          ],
        )
        ..chapters[1].mergedSourceKeys = ['chapter-2', 'chapter-2-alt']
        ..mergedSourceKeys = ['$root::Series', '$root::SeriesAlt'],
    ])).single;
    await repository.saveProgressByKey(seeded.id, 'chapter-2', 2);
    await repository.setManualCover(
      seeded.id,
      '$root/manual_cover.png',
      focus: MangaCoverFocus.right,
    );
    await repository.updateMetadata(
      seeded.id,
      description: 'Clean synopsis',
      genres: const ['Drama', 'Mystery'],
      alternativeTitles: const ['Alt Title'],
      author: 'Author Name',
      status: 'ongoing',
      year: 2024,
      metadataSource: 'shikimori',
      externalId: '42',
      metadataCoverUrl: 'https://example.test/m.jpg',
      metadataCoverCachePath: '$root/meta.jpg',
      metadataUpdatedAt: DateTime(2026, 12, 26),
    );
    await repository.completeManga(seeded.id);

    // Close without deleting disk files and reopen in a fresh Isar instance.
    await isar.close();
    isar = await Isar.open(
      [MangaSchema],
      name: 'manga',
      directory: databaseDirectory.path,
      inspector: false,
    );
    repository = MangaRepository(isar);

    final reopened = await repository.getMangaById(seeded.id);
    expect(reopened, isNotNull);
    expect(reopened!.title, 'Persisted Manga');
    expect(reopened.currentChapterKey, 'chapter-2');
    expect(reopened.currentChapter, 1);
    expect(reopened.currentPage, 2);
    expect(reopened.completed, isTrue);
    expect(reopened.completedAt, isNotNull);
    expect(reopened.coverCachePath, '$root/manual_cover.png');
    expect(reopened.coverSourceKey, 'manual:right');
    expect(reopened.description, 'Clean synopsis');
    expect(reopened.genres, ['Drama', 'Mystery']);
    expect(reopened.mergedSourceKeys, ['$root::Series', '$root::SeriesAlt']);
    expect(reopened.chapters[1].mergedSourceKeys, [
      'chapter-2',
      'chapter-2-alt',
    ]);
    expect(
      await repository.getProgress(seeded.id),
      const MangaProgress(
        chapterKey: 'chapter-2',
        chapter: 1,
        page: 2,
        completed: true,
      ),
    );

    // Rescanning after reopen preserves progress, manual cover and explicit metadata.
    final rescanned = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        relativePath: 'Series',
        title: 'Persisted Manga',
        chapters: [
          ['p1.jpg', 'p2.jpg'],
          ['p3.jpg', 'p4.jpg', 'p5.jpg'],
        ],
      ),
    ])).single;
    expect(rescanned.currentChapterKey, 'chapter-2');
    expect(rescanned.currentPage, 2);
    expect(rescanned.completed, isTrue);
    expect(rescanned.coverCachePath, '$root/manual_cover.png');
    expect(rescanned.description, 'Clean synopsis');
  });
}

Manga _contentDuplicateManga(String root) {
  MangaChapter chapter(String key, int ordinal) {
    final item = MangaChapter.from(
      title: 'Chapter ${ordinal + 1}',
      source: '$root/Series/$key',
      stableKey: key,
      pages: [
        MangaPage.image(source: 'content://provider/document/$key-1', size: 10),
        MangaPage.image(source: 'content://provider/document/$key-2', size: 20),
      ],
    );
    applyMangaChapterFingerprints(item);
    return item;
  }

  return Manga()
    ..sourceKey = '$root::Series'
    ..title = 'Series'
    ..rootPath = root
    ..relativePath = 'Series'
    ..folderPath = '$root/Series'
    ..chapters = [chapter('chapter-a', 0), chapter('chapter-b', 1)];
}

({Completer<void> started, Completer<void> release}) _gateDocumentReads() {
  final started = Completer<void>();
  final release = Completer<void>();
  final pageBytes = buildPng(width: 2, height: 3);
  const channel = MethodChannel('hialyth/android_documents');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method != 'readBytes') {
      throw StateError('Unexpected method ${call.method}');
    }
    if (!started.isCompleted) {
      started.complete();
      await release.future;
    }
    return pageBytes;
  });
  addTearDown(() {
    if (!release.isCompleted) release.complete();
    messenger.setMockMethodCallHandler(channel, null);
  });
  return (started: started, release: release);
}
