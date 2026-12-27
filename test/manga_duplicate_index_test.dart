import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_duplicates.dart';
import 'package:nekaido_pre/data/services/manga_fingerprints.dart';
import 'package:nekaido_pre/data/services/manga_index_models.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

File _write(String path, List<int> bytes) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  return file;
}

Directory _duplicateRoot({required List<int> pageA, required List<int> pageB}) {
  final root = Directory.systemTemp.createTempSync('hialyth_manga_dup_');
  // One series contains both an archive and an extracted volume with the same
  // chapter content - the Vagabond Volume 03 duplication scenario.
  _write(
    '${root.path}/Series/Volume 03.cbz',
    buildCbz({
      'Volume 03/Chapter 022/01.png': pageA,
      'Volume 03/Chapter 022/02.png': pageB,
    }),
  );
  _write('${root.path}/Series/Volume 03/Chapter 022/01.png', pageA);
  _write('${root.path}/Series/Volume 03/Chapter 022/02.png', pageB);
  return root;
}

Future<MangaScanController> _controller(
  Directory root,
  Directory coverDirectory, {
  MemoryMangaRepository? repository,
  MangaPreferences Function(SharedPreferences prefs)? preferencesBuilder,
}) async {
  SharedPreferences.setMockInitialValues({
    'manga_folders': [MangaRepository.normalizeRoot(root.path)],
  });
  final prefs = await SharedPreferences.getInstance();
  final resolvedPreferences =
      preferencesBuilder?.call(prefs) ?? MangaPreferences(prefs);
  final folders = MangaFoldersNotifier(resolvedPreferences);
  return MangaScanController(
    repository: repository ?? MemoryMangaRepository(),
    scanner: MangaScanner(
      coverCache: MangaCoverCache(coverDirectory),
      background: false,
    ),
    folders: folders,
    preferences: resolvedPreferences,
    coverDirectory: coverDirectory,
  );
}

class _FailingMergeRepository extends MemoryMangaRepository {
  bool failNextMergeChapters = false;

  @override
  Future<Manga?> mergeChapters(
    Id mangaId,
    String groupKey, {
    String contentHash = '',
  }) async {
    if (failNextMergeChapters) {
      failNextMergeChapters = false;
      throw StateError('mergeChapters failed');
    }
    return super.mergeChapters(mangaId, groupKey, contentHash: contentHash);
  }
}

class _RejectDecisionPreferences extends MangaPreferences {
  _RejectDecisionPreferences(super.prefs);

  @override
  Future<bool> addMergeDecision(MangaMergeDecision decision) async => false;
}

class _FailingCompensationPreferences extends MangaPreferences {
  _FailingCompensationPreferences(super.prefs);

  @override
  Future<bool> removeMergeDecision(String groupKey) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final pageA = buildPng(width: 2, height: 3);
  final pageB = buildPng(width: 4, height: 5);

  test(
    'scanner links fingerprint duplicates without reading page contents',
    () async {
      final root = _duplicateRoot(pageA: pageA, pageB: pageB);
      final cover = Directory.systemTemp.createTempSync('hialyth_cov_');
      addTearDown(() {
        root.deleteSync(recursive: true);
        cover.deleteSync(recursive: true);
      });
      final scanner = MangaScanner(
        coverCache: MangaCoverCache(cover),
        background: false,
      );
      final result = await scanner.scan(root.path);
      final manga = result.mangas.single;
      expect(manga.chapters, hasLength(2));
      for (final chapter in manga.chapters) {
        expect(chapter.contentHash, isEmpty);
        expect(chapter.sizeSignature, isNotEmpty);
        expect(chapter.isDuplicate, isTrue);
        expect(chapter.mergedSourceKeys, isEmpty);
        expect(chapter.duplicateGroup, startsWith('chapter:'));
        expect(
          chapter.duplicateKeys,
          contains(
            manga.chapters
                .firstWhere((item) => !identical(item, chapter))
                .stableKey,
          ),
        );
        expect(chapter.pages.every((page) => page.contentHash.isEmpty), isTrue);
        expect(chapter.pages.every((page) => page.size != null), isTrue);
      }
      expect(manga.chapters[0].sizeSignature, manga.chapters[1].sizeSignature);
      expect(manga.chapters[0].contentHash, manga.chapters[1].contentHash);
      expect(manga.isDuplicate, isFalse);
    },
  );

  test('auto-merge assembles matching archive and folder sources', () async {
    final root = _duplicateRoot(pageA: pageA, pageB: pageB);
    final cover = Directory.systemTemp.createTempSync('hialyth_cov_');
    addTearDown(() {
      root.deleteSync(recursive: true);
      cover.deleteSync(recursive: true);
    });
    final scanner = MangaScanner(
      coverCache: MangaCoverCache(cover),
      background: false,
    );
    final result = await scanner.scan(
      root.path,
      options: const MangaScanOptions(autoMerge: true),
    );
    final manga = result.mangas.single;
    expect(manga.chapters, hasLength(1));
    final chapter = manga.chapters.single;
    expect(chapter.isDuplicate, isFalse);
    expect(chapter.isAssembled, isTrue);
    expect(chapter.mergedSourceKeys, hasLength(2));
    expect(chapter.pages, hasLength(2));
    expect(chapter.pages.every((page) => page.alternatives.isNotEmpty), isTrue);
    expect({
      chapter.pages.first.source,
      chapter.pages.first.alternatives.first.source,
    }, hasLength(2));
  });

  test('repository preserves progress when duplicate chapters merge', () async {
    await initializeIsarCoreForTests();
    final dbDir = Directory.systemTemp.createTempSync('hialyth_dup_db_');
    final cover = Directory.systemTemp.createTempSync('hialyth_dup_cov_');
    final root = _duplicateRoot(pageA: pageA, pageB: pageB);
    final isar = await Isar.open(
      [MangaSchema],
      name: 'manga',
      directory: dbDir.path,
      inspector: false,
    );
    addTearDown(() async {
      await isar.close(deleteFromDisk: true);
      dbDir.deleteSync(recursive: true);
      cover.deleteSync(recursive: true);
      root.deleteSync(recursive: true);
    });
    final repository = MangaRepository(isar);
    final scanner = MangaScanner(
      coverCache: MangaCoverCache(cover),
      background: false,
    );
    final raw = await scanner.scan(root.path);
    final saved = (await repository.reconcileScan(
      root.path,
      raw.mangas,
    )).single;
    final archiveChapter = saved.chapters.firstWhere(
      (chapter) => chapter.isArchive,
    );
    await repository.saveProgressByKey(saved.id, archiveChapter.stableKey, 1);

    final merged = await scanner.scan(
      root.path,
      options: const MangaScanOptions(autoMerge: true),
    );
    final after = (await repository.reconcileScan(
      root.path,
      merged.mangas,
    )).single;
    expect(after.chapters, hasLength(1));
    expect(after.currentChapterKey, archiveChapter.stableKey);
    expect(after.resolvedChapterIndex, 0);
    expect(after.currentPage, 1);
    expect(after.isProgressUnresolved, isFalse);
    expect(
      after.chapters.single.mergedSourceKeys,
      contains(archiveChapter.stableKey),
    );
  });

  test('controller hint, per-case merge, hide and restore persist', () async {
    final root = _duplicateRoot(pageA: pageA, pageB: pageB);
    final cover = Directory.systemTemp.createTempSync('hialyth_dup_ui_');
    addTearDown(() {
      root.deleteSync(recursive: true);
      cover.deleteSync(recursive: true);
    });
    final repository = MemoryMangaRepository();
    final controller = await _controller(root, cover, repository: repository);
    addTearDown(controller.dispose);

    await controller.addFolder(root.path);
    expect(controller.state.duplicateHintVisible, isTrue);
    expect(repository.mangasForTest, hasLength(1));
    final manga = repository.mangasForTest.single;
    expect(manga.chapters, hasLength(2));
    final duplicate = manga.chapters.first;
    expect(duplicate.isDuplicate, isTrue);

    await controller.mergeDuplicateChapters(
      manga,
      duplicate.duplicateGroup,
      contentHash: duplicate.contentHash,
    );
    final merged = repository.mangasForTest.single;
    expect(merged.chapters, hasLength(1));
    expect(merged.chapters.single.isAssembled, isTrue);
    final prefs = await SharedPreferences.getInstance();
    final preferences = MangaPreferences(prefs);
    expect(preferences.mergedGroupKeys(), contains(duplicate.duplicateGroup));

    // A rescan honors the per-case merge decision.
    await controller.rescanRoot(root.path);
    expect(repository.mangasForTest.single.chapters, hasLength(1));

    await controller.dismissDuplicateHint();
    expect(controller.state.duplicateHintVisible, isFalse);
    expect(preferences.readDuplicateHintSeen(), isTrue);

    // Removing the title deletes record, cache cover and progress but keeps
    // files on disk; restoring it reindexes the saved root.
    final before = repository.mangasForTest.single;
    final coverPath = before.coverCachePath;
    expect(coverPath, isNotNull);
    expect(File(coverPath!).existsSync(), isTrue);
    await repository.saveProgressByKey(
      before.id,
      before.chapters.single.stableKey,
      0,
    );
    await preferences.writeProgress(
      before.id,
      const MangaProgress(chapter: 0, page: 1),
    );
    await controller.removeMangaFromLibrary(before);
    expect(repository.mangasForTest, isEmpty);
    expect(File(coverPath).existsSync(), isFalse);
    expect(preferences.readIgnoredEntries(), hasLength(1));
    expect(preferences.readIgnoredEntries().single.isTitle, isTrue);
    expect(prefs.getString('manga_progress_${before.id}'), isNull);
    expect(File('${root.path}/Series/Volume 03.cbz').existsSync(), isTrue);

    final entry = preferences.readIgnoredEntries().single;
    await controller.restoreIgnoredEntry(entry);
    expect(preferences.readIgnoredEntries(), isEmpty);
    expect(repository.mangasForTest, hasLength(1));
  });

  test(
    'duplicate titles from two saved roots link, merge and persist',
    () async {
      final root = Directory.systemTemp.createTempSync('hialyth_title_dup_');
      final oldRoot = Directory.systemTemp.createTempSync('hialyth_old_root_');
      final cover = Directory.systemTemp.createTempSync('hialyth_title_cov_');
      addTearDown(() {
        root.deleteSync(recursive: true);
        oldRoot.deleteSync(recursive: true);
        cover.deleteSync(recursive: true);
      });
      _write('${root.path}/Vagabond/Volume 03/Chapter 022/01.png', pageA);
      _write('${root.path}/Vagabond/Volume 03/Chapter 022/02.png', pageB);
      _write('${oldRoot.path}/Volume 03/Chapter 022/01.png', pageA);
      _write('${oldRoot.path}/Volume 03/Chapter 022/02.png', pageB);
      final repository = MemoryMangaRepository();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final preferences = MangaPreferences(prefs);
      final controller = MangaScanController(
        repository: repository,
        scanner: MangaScanner(
          coverCache: MangaCoverCache(cover),
          background: false,
        ),
        folders: MangaFoldersNotifier(preferences),
        preferences: preferences,
      );
      addTearDown(controller.dispose);

      await controller.addFolder(root.path);
      await controller.addFolder(oldRoot.path);
      expect(repository.mangasForTest, hasLength(2));
      for (final manga in repository.mangasForTest) {
        expect(manga.isDuplicate, isTrue);
        expect(manga.duplicateSourceKeys, hasLength(1));
        expect(manga.duplicateGroup, startsWith('title:'));
      }
      final primary = repository.mangasForTest.firstWhere(
        (manga) => manga.title == 'Vagabond',
      );
      final duplicate = repository.mangasForTest.firstWhere(
        (manga) => manga.sourceKey != primary.sourceKey,
      );
      await repository.saveProgressByKey(
        duplicate.id,
        duplicate.chapters.first.stableKey,
        1,
      );

      await controller.mergeDuplicateTitles(primary, duplicate);
      final merged = repository.mangasForTest.single;
      expect(merged.title, 'Vagabond');
      expect(merged.isAssembledTitle, isTrue);
      expect(merged.mergedSourceKeys, contains(duplicate.sourceKey));
      expect(merged.isDuplicate, isFalse);
      expect(merged.resolvedChapterIndex, isNotNull);
      expect(merged.currentPage, 1);

      // Rescanning the old root keeps the merged title and merge decision.
      await controller.rescanRoot(oldRoot.path);
      expect(repository.mangasForTest.single.title, 'Vagabond');
      expect(repository.mangasForTest.single.isAssembledTitle, isTrue);
      expect(preferences.mergedGroupKeys(), isNotEmpty);
    },
  );

  test(
    'failed chapter merge compensates the persisted merge decision',
    () async {
      final root = _duplicateRoot(pageA: pageA, pageB: pageB);
      final cover = Directory.systemTemp.createTempSync('hialyth_dup_fail_');
      addTearDown(() {
        root.deleteSync(recursive: true);
        cover.deleteSync(recursive: true);
      });
      final repository = _FailingMergeRepository();
      final controller = await _controller(root, cover, repository: repository);
      addTearDown(controller.dispose);
      await controller.addFolder(root.path);
      final manga = repository.mangasForTest.single;
      final chapter = manga.chapters.first;
      final preferences = MangaPreferences(
        await SharedPreferences.getInstance(),
      );
      repository.failNextMergeChapters = true;

      final outcome = await controller.mergeDuplicateChapters(
        manga,
        chapter.duplicateGroup,
        contentHash: chapter.contentHash,
      );

      expect(outcome, isA<OperationFailure>());
      expect(preferences.mergedGroupKeys(), isEmpty);
      expect(repository.mangasForTest.single.chapters, hasLength(2));
      expect(controller.state.error, isNull);
    },
  );

  test('failed decision write prevents chapter merge and failed compensation is reported', () async {
    final root = _duplicateRoot(pageA: pageA, pageB: pageB);
    final cover = Directory.systemTemp.createTempSync('hialyth_dup_policy_');
    addTearDown(() {
      root.deleteSync(recursive: true);
      cover.deleteSync(recursive: true);
    });
    final rejectingRepo = MemoryMangaRepository();
    final rejectController = await _controller(
      root,
      cover,
      repository: rejectingRepo,
      preferencesBuilder: _RejectDecisionPreferences.new,
    );
    addTearDown(rejectController.dispose);
    await rejectController.addFolder(root.path);
    final rejectingManga = rejectingRepo.mangasForTest.single;
    final rejectingChapter = rejectingManga.chapters.first;
    final rejected = await rejectController.mergeDuplicateChapters(
      rejectingManga,
      rejectingChapter.duplicateGroup,
      contentHash: rejectingChapter.contentHash,
    );
    expect(rejected, isA<OperationFailure>());
    expect(rejectingRepo.mangasForTest.single.chapters, hasLength(2));

    final root2 = _duplicateRoot(pageA: pageA, pageB: pageB);
    final cover2 = Directory.systemTemp.createTempSync('hialyth_dup_comp_');
    addTearDown(() {
      root2.deleteSync(recursive: true);
      cover2.deleteSync(recursive: true);
    });
    var compensation = _FailingCompensationPreferences(
      await SharedPreferences.getInstance(),
    );
    final repository = _FailingMergeRepository();
    final controller = await _controller(
      root2,
      cover2,
      repository: repository,
      preferencesBuilder: (prefs) {
        compensation = _FailingCompensationPreferences(prefs);
        return compensation;
      },
    );
    addTearDown(controller.dispose);
    await controller.addFolder(root2.path);
    final manga = repository.mangasForTest.single;
    final chapter = manga.chapters.first;
    repository.failNextMergeChapters = true;
    final outcome = await controller.mergeDuplicateChapters(
      manga,
      chapter.duplicateGroup,
      contentHash: chapter.contentHash,
    );
    expect(outcome, isA<OperationFailure>());
    expect((outcome as OperationFailure).stage, 'rollbackMergeDecision');
    expect(compensation.mergedGroupKeys(), contains(chapter.duplicateGroup));
  });

  test(
    'hiding one duplicate copy keeps progress on the remaining copy',
    () async {
      final root = _duplicateRoot(pageA: pageA, pageB: pageB);
      final cover = Directory.systemTemp.createTempSync('hialyth_dup_hide_');
      addTearDown(() {
        root.deleteSync(recursive: true);
        cover.deleteSync(recursive: true);
      });
      final repository = MemoryMangaRepository();
      final controller = await _controller(root, cover, repository: repository);
      addTearDown(controller.dispose);
      await controller.addFolder(root.path);
      final manga = repository.mangasForTest.single;
      final removed = manga.chapters.first;
      final remaining = manga.chapters.last;
      await repository.saveProgressByKey(manga.id, removed.stableKey, 1);

      await controller.removeChapterFromLibrary(manga, removed);
      final after = repository.mangasForTest.single;
      expect(after.chapters, hasLength(1));
      expect(after.chapters.single.stableKey, remaining.stableKey);
      expect(after.currentChapterKey, remaining.stableKey);
      expect(after.currentPage, 1);
      final preferences = MangaPreferences(
        await SharedPreferences.getInstance(),
      );
      expect(preferences.readIgnoredEntries(), hasLength(1));
      expect(
        preferences.readIgnoredEntries().single.kind,
        MangaIgnoreKind.chapter,
      );

      await controller.rescanRoot(root.path);
      expect(repository.mangasForTest.single.chapters, hasLength(1));

      final entry = preferences.readIgnoredEntries().single;
      await controller.restoreIgnoredEntry(entry);
      expect(repository.mangasForTest.single.chapters, hasLength(2));
    },
  );

  test('MS04: reader progress during paused duplicate resolution', () async {
    await initializeIsarCoreForTests();
    final dbDir = Directory.systemTemp.createTempSync('hialyth_dup_race_db_');
    final isar = await Isar.open(
      [MangaSchema],
      name: 'manga',
      directory: dbDir.path,
      inspector: false,
    );
    addTearDown(() async {
      await isar.close(deleteFromDisk: true);
      dbDir.deleteSync(recursive: true);
    });
    final repository = MangaRepository(isar);
    const root = 'content://provider/tree/primary%3ASeries';
    final pageBytes = buildPng(width: 2, height: 3);
    final incoming = Manga()
      ..sourceKey = '$root::Series'
      ..title = 'Series'
      ..rootPath = root
      ..relativePath = 'Series'
      ..folderPath = '$root/Series'
      ..chapters = [
        MangaChapter.from(
          title: 'Chapter 1',
          source: '$root/Series/chapter-1',
          stableKey: 'chapter-a',
          pages: [
            MangaPage.image(
              source: 'content://provider/document/chapter-a-1',
              size: 10,
            ),
            MangaPage.image(
              source: 'content://provider/document/chapter-a-2',
              size: 20,
            ),
          ],
        ),
        MangaChapter.from(
          title: 'Chapter 2',
          source: '$root/Series/chapter-2',
          stableKey: 'chapter-b',
          pages: [
            MangaPage.image(
              source: 'content://provider/document/chapter-b-1',
              size: 10,
            ),
            MangaPage.image(
              source: 'content://provider/document/chapter-b-2',
              size: 20,
            ),
          ],
        ),
      ];
    for (final chapter in incoming.chapters) {
      applyMangaChapterFingerprints(chapter);
    }
    final seeded = (await repository.reconcileScan(root, [incoming])).single;
    await repository.saveProgressByKey(seeded.id, 'chapter-a', 0);

    // The duplicate-index pass snapshots stored records before awaiting full
    // content hashes on content:// pages. Hold that read to pause the pass
    // deterministically after the snapshot.
    final hashStarted = Completer<void>();
    final releaseHash = Completer<void>();
    const channel = MethodChannel('hialyth/android_documents');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'readBytes') {
        throw StateError('Unexpected method ${call.method}');
      }
      if (!hashStarted.isCompleted) {
        hashStarted.complete();
        await releaseHash.future;
      }
      return pageBytes;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    final resolution = repository.resolveLibraryDuplicates(
      const MangaScanOptions(autoMerge: true),
    );
    await hashStarted.future;

    try {
      final newer = await repository.saveProgressByKey(
        seeded.id,
        'chapter-a',
        1,
      );
      expect(newer?.page, 1);
      expect((await repository.getProgress(seeded.id))?.page, 1);
    } finally {
      releaseHash.complete();
    }
    final resolved = await resolution;
    expect(resolved.single.chapters, hasLength(1));

    final stored = await repository.getMangaById(seeded.id);
    expect(stored, isNotNull);
    expect(stored!.chapters, hasLength(1));
    expect(
      stored.chapters.single.mergedSourceKeys,
      containsAll(<String>['chapter-a', 'chapter-b']),
    );
    final progress = await repository.getProgress(seeded.id);

    // While the duplicate-index pass was paused after its snapshot, the real
    // repository committed page 1 for chapter-a. Resuming recomputes against
    // a fresh snapshot, preserves that newer progress through the chapter
    // merge, and never commits the stale chapter list.
    expect(
      progress,
      const MangaProgress(chapterKey: 'chapter-a', chapter: 0, page: 1),
      reason: 'MS04: newer reader progress must survive resume',
    );
  });
}
