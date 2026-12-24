import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';

import 'manga_test_support.dart';

MangaChapter _chapter(
  String stableKey, {
  String? title,
  int pageCount = 2,
  String? source,
  bool isArchive = false,
  List<String> mergedSourceKeys = const [],
}) {
  return MangaChapter.from(
    title: title ?? stableKey,
    source: source ?? 'source/$stableKey',
    isArchive: isArchive,
    stableKey: stableKey,
    pages: [
      for (var i = 0; i < pageCount; i++)
        MangaPage.image(source: 'page/$stableKey/$i.jpg', size: 10 + i),
    ],
  )..mergedSourceKeys = [...mergedSourceKeys];
}

MangaChapter _archiveChapter(
  String stableKey, {
  required String source,
  String? title,
}) {
  return MangaChapter.from(
    title: title ?? stableKey,
    source: source,
    isArchive: true,
    stableKey: stableKey,
    pages: [
      MangaPage.archive(source: source, entry: 'Chapter/01.jpg', size: 10),
      MangaPage.archive(source: source, entry: 'Chapter/02.jpg', size: 11),
    ],
  )..contentHash = 'hash-$stableKey';
}

Manga _manga({
  required String root,
  required String sourceKey,
  required String title,
  required List<MangaChapter> chapters,
  String relativePath = 'Pack',
  DateTime? dateAdded,
  String? coverCachePath,
  String? coverSourceKey,
}) {
  final manga = Manga()
    ..sourceKey = sourceKey
    ..title = title
    ..rootPath = root
    ..relativePath = relativePath
    ..folderPath = '$root/$relativePath'
    ..chapters = chapters;
  if (dateAdded != null) manga.dateAdded = dateAdded;
  if (coverCachePath != null) manga.coverCachePath = coverCachePath;
  if (coverSourceKey != null) manga.coverSourceKey = coverSourceKey;
  return manga;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory databaseDirectory;
  late Isar isar;
  late MangaRepository repository;

  setUpAll(initializeIsarCoreForTests);

  setUp(() async {
    databaseDirectory = await Directory.systemTemp.createTemp(
      'hialyth_manga_regroup_',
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

  test('splitting a raw folder migrates progress, metadata, completion, dates and id only to the matching series', () async {
    final root = databaseDirectory.path;
    final oldKey = '$root::Pack';
    const aKey = 'folder:Pack/Series A/Ch1';
    const bKey = 'folder:Pack/Series B/Ch1';
    final added = DateTime(2020, 1, 2, 3, 4, 5);
    final old = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: oldKey,
        title: 'Pack',
        dateAdded: added,
        chapters: [_chapter(aKey, pageCount: 2), _chapter(bKey, pageCount: 3)],
      ),
    ])).single;
    final metadataUpdatedAt = DateTime(2024, 5, 6, 7, 8, 9);
    await repository.updateMetadata(
      old.id,
      description: 'Series B description',
      genres: const ['Action', 'Mystery'],
      alternativeTitles: const ['B Alt'],
      author: 'Author B',
      status: 'ongoing',
      year: 2021,
      metadataSource: 'shikimori',
      externalId: 'b-123',
      metadataCoverUrl: 'https://example.test/b.jpg',
      metadataCoverCachePath: '/cache/b.jpg',
      metadataUpdatedAt: metadataUpdatedAt,
    );
    await repository.completeManga(old.id);
    await repository.saveProgressByKey(old.id, bKey, 1);
    final storedOld = (await repository.getMangaById(old.id))!;
    final oldCompletedAt = storedOld.completedAt;
    final oldLastReadAt = storedOld.lastReadAt;

    final result = await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: '$oldKey::series:series a',
        title: 'Series A',
        dateAdded: DateTime(2025, 1, 1),
        chapters: [_chapter(aKey, pageCount: 2)],
      ),
      _manga(
        root: root,
        sourceKey: '$oldKey::series:series b',
        title: 'Series B',
        dateAdded: DateTime(2025, 1, 1),
        chapters: [_chapter(bKey, pageCount: 3)],
      ),
    ]);

    expect(result, hasLength(2));
    final seriesA = result.firstWhere((m) => m.title == 'Series A');
    final seriesB = result.firstWhere((m) => m.title == 'Series B');

    expect(seriesA.id, isNot(old.id));
    expect(seriesA.sourceKey, '$oldKey::series:series a');
    expect(seriesA.hasMetadata, isFalse);
    expect(seriesA.description, isNull);
    expect(seriesA.genres, isEmpty);
    expect(seriesA.metadataSource, isNull);
    expect(seriesA.externalId, isNull);
    expect(seriesA.completed, isFalse);
    expect(seriesA.completedAt, isNull);
    expect(seriesA.hasReadingProgress, isFalse);
    expect(seriesA.currentChapterKey, isEmpty);
    expect(seriesA.currentPage, 0);
    expect(seriesA.dateAdded, isNot(added));
    expect(seriesA.dateAdded, isNot(oldLastReadAt));

    expect(seriesB.id, old.id);
    expect(seriesB.sourceKey, '$oldKey::series:series b');
    expect(seriesB.description, 'Series B description');
    expect(seriesB.genres, ['Action', 'Mystery']);
    expect(seriesB.alternativeTitles, ['B Alt']);
    expect(seriesB.author, 'Author B');
    expect(seriesB.status, 'ongoing');
    expect(seriesB.year, 2021);
    expect(seriesB.metadataSource, 'shikimori');
    expect(seriesB.externalId, 'b-123');
    expect(seriesB.metadataCoverUrl, 'https://example.test/b.jpg');
    expect(seriesB.metadataCoverCachePath, '/cache/b.jpg');
    expect(seriesB.metadataUpdatedAt, metadataUpdatedAt);
    expect(seriesB.completed, isTrue);
    expect(seriesB.completedAt, oldCompletedAt);
    expect(seriesB.lastReadAt, oldLastReadAt);
    expect(seriesB.dateAdded, added);
    expect(seriesB.currentChapterKey, bKey);
    expect(seriesB.currentPage, 1);
    expect(seriesB.resolvedChapterIndex, 0);
    expect(seriesB.isProgressUnresolved, isFalse);
    expect(
      await repository.getProgress(seriesB.id),
      const MangaProgress(
        chapterKey: bKey,
        chapter: 0,
        page: 1,
        completed: true,
      ),
    );
    expect(await repository.getMangaBySourceKey(oldKey), isNull);
  });

  test('regrouping per-series keys keeps each series id, progress and metadata isolated', () async {
    final root = databaseDirectory.path;
    final oldKey = '$root::Pack';
    const aKey = 'folder:Pack/Original A/Ch1';
    const bKey = 'folder:Pack/Original B/Ch1';
    final seeded = await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: '$oldKey::series:series a',
        title: 'Series A',
        dateAdded: DateTime(2020, 2, 3),
        chapters: [_chapter(aKey, pageCount: 3)],
      ),
      _manga(
        root: root,
        sourceKey: '$oldKey::series:series b',
        title: 'Series B',
        dateAdded: DateTime(2020, 4, 5),
        chapters: [_chapter(bKey, pageCount: 2)],
      ),
    ]);
    final oldA = seeded.firstWhere((m) => m.title == 'Series A');
    final oldB = seeded.firstWhere((m) => m.title == 'Series B');
    await repository.updateMetadata(
      oldA.id,
      description: 'A description',
      genres: const ['A genre'],
      alternativeTitles: const ['A alt'],
      author: 'Author A',
      status: 'completed',
      year: 2001,
      metadataSource: 'shikimori',
      externalId: 'a-external',
      metadataCoverUrl: 'https://example.test/a.jpg',
      metadataCoverCachePath: '/cache/a.jpg',
      metadataUpdatedAt: DateTime(2023, 1, 1),
    );
    await repository.updateMetadata(
      oldB.id,
      description: 'B description',
      genres: const ['B genre'],
      alternativeTitles: const ['B alt'],
      author: 'Author B',
      status: 'ongoing',
      year: 2002,
      metadataSource: 'shikimori',
      externalId: 'b-external',
      metadataCoverUrl: 'https://example.test/b.jpg',
      metadataCoverCachePath: '/cache/b.jpg',
      metadataUpdatedAt: DateTime(2023, 2, 2),
    );
    await repository.saveProgressByKey(oldA.id, aKey, 2);
    await repository.completeManga(oldA.id);
    await repository.saveProgressByKey(oldB.id, bKey, 1);
    final completedA = (await repository.getMangaById(oldA.id))!;
    final oldACompletedAt = completedA.completedAt;
    final oldALastReadAt = completedA.lastReadAt;
    final oldBLastReadAt = (await repository.getMangaById(oldB.id))!.lastReadAt;

    final result = await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: '$oldKey::series:new group b',
        title: 'Group B',
        dateAdded: DateTime(2026, 1, 1),
        chapters: [_chapter(bKey, pageCount: 2)],
      ),
      _manga(
        root: root,
        sourceKey: '$oldKey::series:new group a',
        title: 'Group A',
        dateAdded: DateTime(2026, 1, 1),
        chapters: [_chapter(aKey, pageCount: 3)],
      ),
    ]);

    expect(result, hasLength(2));
    final groupA = result.firstWhere((m) => m.title == 'Group A');
    final groupB = result.firstWhere((m) => m.title == 'Group B');

    expect(groupA.id, oldA.id);
    expect(groupA.description, 'A description');
    expect(groupA.genres, ['A genre']);
    expect(groupA.metadataSource, 'shikimori');
    expect(groupA.externalId, 'a-external');
    expect(groupA.year, 2001);
    expect(groupA.completed, isTrue);
    expect(groupA.completedAt, oldACompletedAt);
    expect(groupA.lastReadAt, oldALastReadAt);
    expect(groupA.dateAdded, DateTime(2020, 2, 3));
    expect(groupA.currentChapterKey, aKey);
    expect(groupA.currentPage, 2);
    expect(groupA.isProgressUnresolved, isFalse);

    expect(groupB.id, oldB.id);
    expect(groupB.description, 'B description');
    expect(groupB.genres, ['B genre']);
    expect(groupB.metadataSource, 'shikimori');
    expect(groupB.externalId, 'b-external');
    expect(groupB.year, 2002);
    expect(groupB.completed, isFalse);
    expect(groupB.completedAt, isNull);
    expect(groupB.lastReadAt, oldBLastReadAt);
    expect(groupB.dateAdded, DateTime(2020, 4, 5));
    expect(groupB.currentChapterKey, bKey);
    expect(groupB.currentPage, 1);
    expect(groupB.isProgressUnresolved, isFalse);
    expect(
      await repository.getMangaBySourceKey('$oldKey::series:series a'),
      isNull,
    );
    expect(
      await repository.getMangaBySourceKey('$oldKey::series:series b'),
      isNull,
    );
  });

  test(
    'reverting several series to one raw key migrates only the matching series',
    () async {
      final root = databaseDirectory.path;
      final oldKey = '$root::Pack';
      const aKey = 'folder:Pack/Series A/Ch1';
      const bKey = 'folder:Pack/Series B/Ch1';
      final seeded = await repository.reconcileScan(root, [
        _manga(
          root: root,
          sourceKey: '$oldKey::series:series a',
          title: 'Series A',
          dateAdded: DateTime(2021, 3, 4),
          chapters: [_chapter(aKey, pageCount: 2)],
        ),
        _manga(
          root: root,
          sourceKey: '$oldKey::series:series b',
          title: 'Series B',
          dateAdded: DateTime(2021, 5, 6),
          chapters: [_chapter(bKey, pageCount: 2)],
        ),
      ]);
      final oldA = seeded.firstWhere((m) => m.title == 'Series A');
      final oldB = seeded.firstWhere((m) => m.title == 'Series B');
      await repository.updateMetadata(
        oldA.id,
        description: 'A description',
        genres: const ['A genre'],
        alternativeTitles: const ['A alt'],
        author: 'Author A',
        status: 'ongoing',
        year: 2010,
        metadataSource: 'shikimori',
        externalId: 'a-id',
        metadataCoverUrl: 'https://example.test/a.jpg',
        metadataCoverCachePath: '/cache/a.jpg',
        metadataUpdatedAt: DateTime(2023, 3, 3),
      );
      await repository.updateMetadata(
        oldB.id,
        description: 'B description',
        genres: const ['B genre'],
        alternativeTitles: const ['B alt'],
        author: 'Author B',
        status: 'ongoing',
        year: 2011,
        metadataSource: 'shikimori',
        externalId: 'b-id',
        metadataCoverUrl: 'https://example.test/b.jpg',
        metadataCoverCachePath: '/cache/b.jpg',
        metadataUpdatedAt: DateTime(2023, 4, 4),
      );
      await repository.saveProgressByKey(oldA.id, aKey, 1);
      await repository.completeManga(oldA.id);
      await repository.saveProgressByKey(oldB.id, bKey, 1);
      final storedA = (await repository.getMangaById(oldA.id))!;
      final oldACompletedAt = storedA.completedAt;
      final oldALastReadAt = storedA.lastReadAt;
      final oldBLastReadAt = (await repository.getMangaById(oldB.id))!
          .lastReadAt;

      final result = await repository.reconcileScan(root, [
        _manga(
          root: root,
          sourceKey: oldKey,
          title: 'Pack single',
          dateAdded: DateTime(2026, 2, 2),
          chapters: [_chapter(aKey, pageCount: 2)],
        ),
      ]);

      expect(result, hasLength(1));
      final merged = result.single;
      expect(merged.sourceKey, oldKey);
      expect(merged.id, oldA.id);
      expect(merged.description, 'A description');
      expect(merged.genres, ['A genre']);
      expect(merged.metadataSource, 'shikimori');
      expect(merged.externalId, 'a-id');
      expect(merged.year, 2010);
      expect(merged.completed, isTrue);
      expect(merged.completedAt, oldACompletedAt);
      expect(merged.lastReadAt, oldALastReadAt);
      expect(merged.dateAdded, DateTime(2021, 3, 4));
      expect(merged.currentChapterKey, aKey);
      expect(merged.currentPage, 1);
      expect(merged.isProgressUnresolved, isFalse);
      expect(
        await repository.getMangaBySourceKey('$oldKey::series:series b'),
        isNull,
      );
      expect(
        await repository.getMangaBySourceKey('$oldKey::series:series a'),
        isNull,
      );
      expect((await repository.getAllMangas()), hasLength(1));
      expect(await repository.getMangaById(oldB.id), isNull);
      expect(oldBLastReadAt, isNotNull);
    },
  );

  test('merged chapter aliases keep progress when the original disappears during regroup and rescan', () async {
    final root = databaseDirectory.path;
    final oldKey = '$root::Pack';
    const downloadKey = 'folder:Pack/Series A/download';
    const originalKey = 'folder:Pack/Series A/original';
    final seeded = await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: '$oldKey::series:series a',
        title: 'Series A',
        dateAdded: DateTime(2020, 6, 7),
        chapters: [
          _chapter(
            downloadKey,
            pageCount: 2,
            mergedSourceKeys: const [originalKey, downloadKey],
          ),
        ],
      ),
    ]);
    final old = seeded.single;
    await repository.updateMetadata(
      old.id,
      description: 'Download copy metadata',
      genres: const ['A genre'],
      alternativeTitles: const [],
      author: 'Author A',
      status: 'ongoing',
      year: 2020,
      metadataSource: 'shikimori',
      externalId: 'download-id',
      metadataCoverUrl: null,
      metadataCoverCachePath: null,
      metadataUpdatedAt: DateTime(2023, 5, 5),
    );
    final savedProgress = await repository.saveProgressByKey(
      old.id,
      originalKey,
      1,
    );
    expect(savedProgress?.chapterKey, originalKey);
    expect(savedProgress?.page, 1);

    final regrouped = await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: '$oldKey::series:renamed series a',
        title: 'Renamed A',
        dateAdded: DateTime(2026, 3, 3),
        chapters: [_chapter(downloadKey, pageCount: 2)],
      ),
    ]);
    final regroupedManga = regrouped.single;
    expect(regroupedManga.id, old.id);
    expect(regroupedManga.description, 'Download copy metadata');
    expect(regroupedManga.metadataSource, 'shikimori');
    expect(regroupedManga.currentChapterKey, downloadKey);
    expect(regroupedManga.currentPage, 1);
    expect(regroupedManga.resolvedChapterIndex, 0);
    expect(regroupedManga.isProgressUnresolved, isFalse);
    expect(
      await repository.getProgress(regroupedManga.id),
      const MangaProgress(chapterKey: downloadKey, chapter: 0, page: 1),
    );

    // Save via the old alias again, then rescan the same key without the
    // merged alias to verify rescan preservation after the alias disappears.
    await isar.writeTxn(() async {
      final current = await isar.mangas.get(regroupedManga.id);
      current!.currentChapterKey = originalKey;
      await isar.mangas.put(current);
    });
    final rescanned = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: '$oldKey::series:renamed series a',
        title: 'Renamed A',
        chapters: [_chapter(downloadKey, pageCount: 2)],
      ),
    ])).single;
    expect(rescanned.id, old.id);
    expect(rescanned.currentChapterKey, downloadKey);
    expect(rescanned.currentPage, 1);
    expect(rescanned.isProgressUnresolved, isFalse);
    expect(rescanned.description, 'Download copy metadata');
  });

  test('manual cover and explicit metadata survive scanner covers and ComicInfo, while ComicInfo can clear', () async {
    final root = databaseDirectory.path;
    final key = '$root::Series';
    final seeded = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: key,
        title: 'Series',
        chapters: [_chapter('folder:Series/Ch1', pageCount: 2)],
        coverCachePath: '/scanner/initial.jpg',
        coverSourceKey: 'image:/scanner/initial',
      ),
    ])).single;

    await repository.setManualCover(seeded.id, '/manual/cover.png');
    var stored = (await repository.getMangaById(seeded.id))!;
    expect(stored.coverCachePath, '/manual/cover.png');
    expect(stored.coverSourceKey, 'manual');

    await repository.updateMetadata(
      seeded.id,
      description: 'Explicit description',
      genres: const ['Explicit Genre'],
      alternativeTitles: const ['Explicit Alt'],
      author: 'Explicit Author',
      status: 'ongoing',
      year: 2005,
      metadataSource: 'shikimori',
      externalId: 'explicit-id',
      metadataCoverUrl: 'https://example.test/explicit.jpg',
      metadataCoverCachePath: '/cache/explicit.jpg',
      metadataUpdatedAt: DateTime(2024, 1, 2),
    );

    stored = (await repository.reconcileScan(root, [
      _manga(
          root: root,
          sourceKey: key,
          title: 'Series',
          chapters: [_chapter('folder:Series/Ch1', pageCount: 2)],
          coverCachePath: '/scanner/comic.jpg',
          coverSourceKey: 'image:/scanner/comic',
        )
        ..metadataSource = 'ComicInfo'
        ..externalId = key
        ..description = 'ComicInfo description'
        ..genres = ['Comic Genre']
        ..author = 'Comic Author'
        ..status = 'completed'
        ..year = 1999,
    ])).single;
    expect(stored.coverCachePath, '/manual/cover.png');
    expect(stored.coverSourceKey, 'manual');
    expect(stored.description, 'Explicit description');
    expect(stored.genres, ['Explicit Genre']);
    expect(stored.alternativeTitles, ['Explicit Alt']);
    expect(stored.author, 'Explicit Author');
    expect(stored.status, 'ongoing');
    expect(stored.year, 2005);
    expect(stored.metadataSource, 'shikimori');
    expect(stored.externalId, 'explicit-id');
    expect(stored.metadataCoverCachePath, '/cache/explicit.jpg');
    expect(stored.metadataUpdatedAt, DateTime(2024, 1, 2));

    // Explicit metadata also survives an incoming scan with no metadata.
    stored = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: key,
        title: 'Series',
        chapters: [_chapter('folder:Series/Ch1', pageCount: 2)],
        coverCachePath: '/scanner/missing.jpg',
        coverSourceKey: 'image:/scanner/missing',
      ),
    ])).single;
    expect(stored.description, 'Explicit description');
    expect(stored.metadataSource, 'shikimori');
    expect(stored.externalId, 'explicit-id');
    expect(stored.coverCachePath, '/manual/cover.png');
    expect(stored.coverSourceKey, 'manual');

    await repository.updateMetadata(
      seeded.id,
      description: 'ComicInfo stored',
      genres: const ['Comic Genre'],
      alternativeTitles: const [],
      author: 'Comic Author',
      status: 'completed',
      year: 1999,
      metadataSource: 'ComicInfo',
      externalId: key,
      metadataCoverUrl: null,
      metadataCoverCachePath: null,
      metadataUpdatedAt: DateTime(2024, 2, 2),
    );
    await repository.setManualCover(seeded.id, null);
    stored = (await repository.getMangaById(seeded.id))!;
    expect(stored.coverCachePath, isNull);
    expect(stored.coverSourceKey, isNull);

    stored = (await repository.reconcileScan(root, [
      _manga(
        root: root,
        sourceKey: key,
        title: 'Series',
        chapters: [_chapter('folder:Series/Ch1', pageCount: 2)],
        coverCachePath: '/scanner/cleared.jpg',
        coverSourceKey: 'image:/scanner/cleared',
      ),
    ])).single;
    expect(stored.description, isNull);
    expect(stored.genres, isEmpty);
    expect(stored.alternativeTitles, isEmpty);
    expect(stored.author, isEmpty);
    expect(stored.status, isNull);
    expect(stored.year, isNull);
    expect(stored.metadataSource, isNull);
    expect(stored.externalId, isNull);
    expect(stored.metadataCoverUrl, isNull);
    expect(stored.metadataCoverCachePath, isNull);
    expect(stored.metadataUpdatedAt, isNull);
    expect(stored.coverCachePath, '/scanner/cleared.jpg');
    expect(stored.coverSourceKey, 'image:/scanner/cleared');

    await repository.setManualCover(999999, '/missing.png');
  });

  test(
    'failed archive records stay protected across split and revert migrations',
    () async {
      final root = databaseDirectory.path;
      final oldKey = '$root::Pack';
      const aKey = 'folder:Pack/Series A/Ch1';
      const bKey = 'folder:Pack/Series B/Ch1';
      final failedArchive = '$root/Pack/Series B/Volume 1.rar';
      final oldRaw = (await repository.reconcileScan(root, [
        _manga(
          root: root,
          sourceKey: oldKey,
          title: 'Pack',
          dateAdded: DateTime(2020, 8, 9),
          chapters: [
            _chapter(aKey, pageCount: 2),
            _archiveChapter(bKey, source: failedArchive),
          ],
        ),
      ])).single;
      await repository.updateMetadata(
        oldRaw.id,
        description: 'Raw description',
        genres: const ['Raw genre'],
        alternativeTitles: const [],
        author: 'Raw Author',
        status: 'ongoing',
        year: 2008,
        metadataSource: 'shikimori',
        externalId: 'raw-id',
        metadataCoverUrl: null,
        metadataCoverCachePath: null,
        metadataUpdatedAt: DateTime(2023, 8, 8),
      );
      await repository.saveProgressByKey(oldRaw.id, aKey, 1);

      final split = await repository.reconcileScan(
        root,
        [
          _manga(
            root: root,
            sourceKey: '$oldKey::series:series a',
            title: 'Series A',
            chapters: [_chapter(aKey, pageCount: 2)],
          ),
        ],
        failedLocations: {failedArchive},
      );
      final seriesA = split.firstWhere(
        (m) => m.sourceKey == '$oldKey::series:series a',
      );
      expect(seriesA.id, oldRaw.id);
      expect(seriesA.description, 'Raw description');
      expect(seriesA.metadataSource, 'shikimori');
      expect(seriesA.currentChapterKey, aKey);
      expect(seriesA.currentPage, 1);
      expect(seriesA.isProgressUnresolved, isFalse);
      final preservedFailed = seriesA.chapters.firstWhere(
        (chapter) => chapter.stableKey == bKey,
      );
      expect(preservedFailed.source, failedArchive);
      expect(preservedFailed.contentHash, isEmpty);

      // A separate failed split record must remain when reverting the readable
      // series back to the raw key.
      final secondRoot = '${databaseDirectory.path}_second';
      final secondBase = '$secondRoot::Pack';
      const secondAKey = 'folder:Pack/Series A/Ch1';
      const secondBKey = 'folder:Pack/Series B/Ch1';
      final secondFailedArchive = '$secondRoot/Pack/Series B/Volume 1.rar';
      final secondSeeded = await repository.reconcileScan(secondRoot, [
        _manga(
          root: secondRoot,
          sourceKey: '$secondBase::series:series a',
          title: 'Series A',
          chapters: [_chapter(secondAKey, pageCount: 2)],
        ),
        _manga(
          root: secondRoot,
          sourceKey: '$secondBase::series:series b',
          title: 'Series B',
          chapters: [_archiveChapter(secondBKey, source: secondFailedArchive)],
        ),
      ]);
      final secondA = secondSeeded.firstWhere((m) => m.title == 'Series A');
      final secondB = secondSeeded.firstWhere((m) => m.title == 'Series B');
      await repository.updateMetadata(
        secondA.id,
        description: 'Second A',
        genres: const [],
        alternativeTitles: const [],
        author: 'Author A',
        status: 'ongoing',
        year: 2012,
        metadataSource: 'shikimori',
        externalId: 'second-a',
        metadataCoverUrl: null,
        metadataCoverCachePath: null,
        metadataUpdatedAt: DateTime(2023, 9, 9),
      );
      await repository.saveProgressByKey(secondA.id, secondAKey, 1);
      await repository.saveProgressByKey(secondB.id, secondBKey, 1);
      final failedBProgress = await repository.getProgress(secondB.id);

      final reverted = await repository.reconcileScan(
        secondRoot,
        [
          _manga(
            root: secondRoot,
            sourceKey: secondBase,
            title: 'Pack',
            chapters: [_chapter(secondAKey, pageCount: 2)],
          ),
        ],
        failedLocations: {secondFailedArchive},
      );
      final revertedRaw = reverted.firstWhere((m) => m.sourceKey == secondBase);
      final keptFailedB = reverted.firstWhere(
        (m) => m.sourceKey == '$secondBase::series:series b',
      );
      expect(revertedRaw.id, secondA.id);
      expect(revertedRaw.description, 'Second A');
      expect(revertedRaw.currentChapterKey, secondAKey);
      expect(revertedRaw.currentPage, 1);
      expect(keptFailedB.id, secondB.id);
      expect(keptFailedB.sourceKey, '$secondBase::series:series b');
      expect(await repository.getProgress(secondB.id), failedBProgress);
      expect(
        await repository.getMangaBySourceKey('$secondBase::series:series a'),
        isNull,
      );
    },
  );

  test(
    'exact same-key record takes precedence over another record alias',
    () async {
      final root = databaseDirectory.path;
      final key = '$root::Series';
      const chapterKey = 'folder:Series/Ch1';
      final seeded = await repository.reconcileScan(root, [
        _manga(
          root: root,
          sourceKey: key,
          title: 'Series',
          chapters: [_chapter(chapterKey, pageCount: 2)],
        ),
        _manga(
          root: root,
          sourceKey: '$root::Series Alias',
          title: 'Series Alias',
          chapters: [_chapter(chapterKey, pageCount: 2)],
        )..mergedSourceKeys = [key, '$root::Series Alias'],
      ]);
      final exact = seeded.firstWhere((m) => m.sourceKey == key);
      final alias = seeded.firstWhere(
        (m) => m.sourceKey == '$root::Series Alias',
      );
      await repository.updateMetadata(
        exact.id,
        description: 'Exact metadata',
        genres: const ['Exact'],
        alternativeTitles: const [],
        author: 'Exact Author',
        status: 'ongoing',
        year: 2020,
        metadataSource: 'shikimori',
        externalId: 'exact-id',
        metadataCoverUrl: null,
        metadataCoverCachePath: null,
        metadataUpdatedAt: DateTime(2024, 4, 4),
      );
      await repository.saveProgressByKey(exact.id, chapterKey, 1);
      await repository.updateMetadata(
        alias.id,
        description: 'Alias metadata',
        genres: const ['Alias'],
        alternativeTitles: const [],
        author: 'Alias Author',
        status: 'hiatus',
        year: 2021,
        metadataSource: 'shikimori',
        externalId: 'alias-id',
        metadataCoverUrl: null,
        metadataCoverCachePath: null,
        metadataUpdatedAt: DateTime(2024, 5, 5),
      );
      await repository.saveProgressByKey(alias.id, chapterKey, 0);

      final result = await repository.reconcileScan(root, [
        _manga(
          root: root,
          sourceKey: key,
          title: 'Series',
          chapters: [_chapter(chapterKey, pageCount: 2)],
        ),
      ]);
      final stored = result.single;
      expect(stored.id, exact.id);
      expect(stored.description, 'Exact metadata');
      expect(stored.genres, ['Exact']);
      expect(stored.metadataSource, 'shikimori');
      expect(stored.externalId, 'exact-id');
      expect(stored.currentChapterKey, chapterKey);
      expect(stored.currentPage, 1);
      expect(await repository.getMangaById(alias.id), isNull);
    },
  );

  test(
    'real Isar mangaLibraryProvider delivers updates written while paused',
    () async {
      final container = ProviderContainer(
        overrides: [mangaRepoProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      var latest = const AsyncValue<List<Manga>>.loading();
      final sub = container.listen(
        mangaLibraryProvider,
        (_, next) => latest = next,
        fireImmediately: true,
      );
      addTearDown(sub.close);

      await container.read(mangaLibraryProvider.future);
      expect(latest.value, isEmpty);

      sub.pause();
      await repository.reconcileScan('/library', [
        _manga(
          root: '/library',
          sourceKey: '/library::Paused Series',
          title: 'Paused Series',
          chapters: [_chapter('folder:Paused Series/Ch 1')],
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(latest.value, isEmpty);

      sub.resume();
      for (var i = 0; i < 30 && (latest.value?.isEmpty ?? true); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(latest.value?.map((m) => m.title), ['Paused Series']);
    },
  );
}
