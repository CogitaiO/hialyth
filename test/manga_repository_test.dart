import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/domain/manga.dart';

import 'manga_test_support.dart';

Manga _manga({
  required String root,
  required String relativePath,
  required String title,
  required List<List<String>> chapters,
  int currentChapter = 0,
  int currentPage = 0,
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
    expect(first, const MangaProgress(chapter: 1, page: 1));
    var stored = await repository.getMangaById(saved.id);
    expect(stored!.currentChapter, 1);
    expect(stored.currentPage, 1);
    expect(stored.lastReadAt, isNotNull);
    expect(await repository.getProgress(saved.id), first);

    final clampedHigh = await repository.saveProgress(saved.id, 99, 99);
    expect(clampedHigh, const MangaProgress(chapter: 1, page: 1));
    final clampedPage = await repository.saveProgress(saved.id, 0, 99);
    expect(clampedPage, const MangaProgress(chapter: 0, page: 2));
    final clampedLow = await repository.saveProgress(saved.id, -4, -9);
    expect(clampedLow, const MangaProgress(chapter: 0, page: 0));
    expect(await repository.saveProgress(999999, 0, 0), isNull);
  });

  test('rescan preserves ids and progress while clamping to new pages', () async {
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
    final lastedBefore = (await repository.getMangaById(first.id))!.lastReadAt!;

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
    expect(rescanned.currentChapter, 0);
    expect(rescanned.currentPage, 0);
    expect(rescanned.dateAdded, originalAdded);
    expect(rescanned.lastReadAt, lastedBefore);
    expect(await repository.getMangaBySourceKey('$root::Stale'), isNull);
    expect((await repository.getAllMangas()).length, 1);
  });

  test('rescan preserves other roots and removeRoot only deletes its own',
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
  });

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
}
