import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_duplicates.dart';
import 'package:nekaido_pre/data/services/manga_fingerprints.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _RejectProgressRemovalPreferences extends MangaPreferences {
  _RejectProgressRemovalPreferences(super.prefs);

  @override
  Future<bool> removeProgress(int mangaId) async {
    // SharedPreferences drops its cached entry before reporting rejection.
    await prefs.remove(progressKey(mangaId));
    return false;
  }
}

class _FlakyPrunePreferences extends MangaPreferences {
  _FlakyPrunePreferences(super.prefs);

  bool failNextPrune = false;

  @override
  Future<bool> pruneProgress(Set<int> liveIds) async {
    if (failNextPrune) {
      failNextPrune = false;
      return false;
    }
    return super.pruneProgress(liveIds);
  }
}

class _FailingMergeRepository extends MangaRepository {
  _FailingMergeRepository(super.db);

  bool failNextMergeTitles = false;

  @override
  Future<Manga?> mergeTitles(Id primaryId, Id duplicateId) async {
    if (failNextMergeTitles) {
      failNextMergeTitles = false;
      throw StateError('mergeTitles failed');
    }
    return super.mergeTitles(primaryId, duplicateId);
  }
}

class _Harness {
  _Harness._({
    required this.coverDir,
    required this.repository,
    required this.prefs,
    required this.preferences,
    required this.controller,
  });

  final Directory coverDir;
  final MangaRepository repository;
  final SharedPreferences prefs;
  final MangaPreferences preferences;
  final MangaScanController controller;

  static Future<_Harness> create({
    MangaPreferences Function(SharedPreferences prefs)? preferencesBuilder,
    MangaRepository Function(Isar isar)? repositoryBuilder,
  }) async {
    await initializeIsarCoreForTests();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final coverDir = Directory.systemTemp.createTempSync('hialyth_merge_cov_');
    final dbDir = Directory.systemTemp.createTempSync('hialyth_merge_db_');
    final isar = await Isar.open(
      [MangaSchema],
      name: 'manga',
      directory: dbDir.path,
      inspector: false,
    );
    final repository = repositoryBuilder?.call(isar) ?? MangaRepository(isar);
    final preferences =
        preferencesBuilder?.call(prefs) ?? MangaPreferences(prefs);
    final controller = MangaScanController(
      repository: repository,
      scanner: MangaScanner(
        coverCache: MangaCoverCache(coverDir),
        background: false,
      ),
      folders: MangaFoldersNotifier(preferences),
      preferences: preferences,
      coverDirectory: coverDir,
    );
    addTearDown(() async {
      controller.dispose();
      await isar.close(deleteFromDisk: true);
      dbDir.deleteSync(recursive: true);
      coverDir.deleteSync(recursive: true);
    });
    return _Harness._(
      coverDir: coverDir,
      repository: repository,
      prefs: prefs,
      preferences: preferences,
      controller: controller,
    );
  }
}

File _writeFile(String path, List<int> bytes) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  return file;
}

Directory _writeLibraryRoot(List<int> pageBytes) {
  final root = Directory.systemTemp.createTempSync('hialyth_merge_root_');
  addTearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  _writeFile('${root.path}/Series/Volume 01/Chapter 01/01.png', pageBytes);
  _writeFile('${root.path}/Series/Volume 01/Chapter 01/02.png', pageBytes);
  return root;
}

Manga _mangaSpec({
  required String root,
  required String relative,
  required String title,
  String? coverCachePath,
  String? coverSourceKey,
  String? metadataCoverCachePath,
  String duplicateGroup = '',
}) {
  final chapter = MangaChapter.from(
    title: 'Chapter 1',
    source: '$root/$relative/Chapter 1',
    stableKey: 'folder:$relative/Chapter 1',
    pages: [
      MangaPage.image(source: '$root/$relative/Chapter 1/01.png', size: 10),
    ],
  )..contentHash = 'shared-chapter-hash';
  applyMangaChapterFingerprints(chapter);
  return Manga()
    ..sourceKey = '$root::$relative'
    ..title = title
    ..rootPath = root
    ..relativePath = relative
    ..coverCachePath = coverCachePath
    ..coverSourceKey = coverSourceKey
    ..metadataCoverCachePath = metadataCoverCachePath
    ..duplicateGroup = duplicateGroup
    ..chapters = [chapter];
}

Future<(Manga, Manga)> _seedTitlePair(
  _Harness harness, {
  required Manga primary,
  required Manga duplicate,
}) async {
  final first = (await harness.repository.reconcileScan(primary.rootPath, [
    primary,
  ])).single;
  final second = (await harness.repository.reconcileScan(duplicate.rootPath, [
    duplicate,
  ])).single;
  return (first, second);
}

Future<void> _setMetadataCover(
  MangaRepository repository,
  int mangaId,
  String coverPath,
) async {
  await repository.updateMetadata(
    mangaId,
    description: 'Description',
    genres: const ['Action'],
    alternativeTitles: const [],
    author: 'Author',
    status: 'ongoing',
    year: 2020,
    metadataSource: 'shikimori',
    externalId: '42',
    metadataCoverUrl: 'https://example.test/42.jpg',
    metadataCoverCachePath: coverPath,
    metadataUpdatedAt: DateTime(2026, 1, 1),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('mergeTitleInto transfers a manual cover only to a coverless title', () {
    final duplicate = Manga()
      ..sourceKey = '/duplicate::Series'
      ..title = 'Series'
      ..coverCachePath = '/covers/manual.png'
      ..coverSourceKey = 'manual:right'
      ..chapters = [];

    final coverless = Manga()
      ..sourceKey = '/primary::Series'
      ..title = 'Series'
      ..coverCachePath = '   '
      ..coverSourceKey = null
      ..chapters = [];
    mergeTitleInto(coverless, duplicate);
    expect(coverless.coverCachePath, '/covers/manual.png');
    expect(coverless.coverSourceKey, 'manual:right');

    final existing = Manga()
      ..sourceKey = '/primary::Series'
      ..title = 'Series'
      ..coverCachePath = '/covers/primary.png'
      ..coverSourceKey = 'manual:left'
      ..chapters = [];
    mergeTitleInto(existing, duplicate);
    expect(existing.coverCachePath, '/covers/primary.png');
    expect(existing.coverSourceKey, 'manual:left');
  });

  test('manual title merge keeps shared metadata covers and deletes only '
      'unreferenced duplicate files inside the cover directory', () async {
    final harness = await _Harness.create();
    final primaryCover = File('${harness.coverDir.path}/primary.png')
      ..writeAsStringSync('primary');
    final sharedMetadataCover = File(
      '${harness.coverDir.path}/shared-metadata.png',
    )..writeAsStringSync('shared');
    final duplicateOnlyCover = File(
      '${harness.coverDir.path}/duplicate-only.png',
    )..writeAsStringSync('duplicate');

    final (primary, duplicate) = await _seedTitlePair(
      harness,
      primary: _mangaSpec(
        root: '/library_primary',
        relative: 'Series',
        title: 'Series',
        coverCachePath: primaryCover.path,
        metadataCoverCachePath: sharedMetadataCover.path,
        duplicateGroup: 'title:fp:shared-covers',
      ),
      duplicate: _mangaSpec(
        root: '/library_duplicate',
        relative: 'Series Copy',
        title: 'Series',
        coverCachePath: duplicateOnlyCover.path,
        metadataCoverCachePath: sharedMetadataCover.path,
        duplicateGroup: 'title:fp:shared-covers',
      ),
    );

    final outcome = await harness.controller.mergeDuplicateTitles(
      primary,
      duplicate,
    );
    expect(outcome, isA<Applied<void>>());

    final merged = await harness.repository.getMangaById(primary.id);
    expect(merged, isNotNull);
    expect(merged!.coverCachePath, primaryCover.path);
    expect(merged.metadataCoverCachePath, sharedMetadataCover.path);
    expect(primaryCover.existsSync(), isTrue);
    expect(sharedMetadataCover.existsSync(), isTrue);
    expect(duplicateOnlyCover.existsSync(), isFalse);
  });

  test(
    'manual title merge never touches cover files outside the cover directory',
    () async {
      final harness = await _Harness.create();
      final keptCover = File('${harness.coverDir.path}/kept.png')
        ..writeAsStringSync('kept');
      final duplicateOnlyMetadata = File(
        '${harness.coverDir.path}/duplicate-metadata.png',
      )..writeAsStringSync('duplicate metadata');
      final outsideDir = Directory.systemTemp.createTempSync(
        'hialyth_merge_outside_',
      );
      addTearDown(() {
        if (outsideDir.existsSync()) outsideDir.deleteSync(recursive: true);
      });
      final outsideCover = File('${outsideDir.path}/outside.png')
        ..writeAsStringSync('outside');

      final (primary, duplicate) = await _seedTitlePair(
        harness,
        primary: _mangaSpec(
          root: '/library_outside_primary',
          relative: 'Series',
          title: 'Series',
          coverCachePath: keptCover.path,
          duplicateGroup: 'title:fp:outside-cover',
        ),
        duplicate: _mangaSpec(
          root: '/library_outside_duplicate',
          relative: 'Series Copy',
          title: 'Series',
          coverCachePath: outsideCover.path,
          metadataCoverCachePath: duplicateOnlyMetadata.path,
          duplicateGroup: 'title:fp:outside-cover',
        ),
      );

      final outcome = await harness.controller.mergeDuplicateTitles(
        primary,
        duplicate,
      );
      expect(outcome, isA<Applied<void>>());
      expect(keptCover.existsSync(), isTrue);
      expect(duplicateOnlyMetadata.existsSync(), isFalse);
      expect(outsideCover.existsSync(), isTrue);
    },
  );

  test('manual merge transfers the duplicate manual cover into a coverless primary', () async {
    final harness = await _Harness.create();
    final manualCover = File('${harness.coverDir.path}/manual-cover.png')
      ..writeAsStringSync('manual');

    final (primary, duplicate) = await _seedTitlePair(
      harness,
      primary: _mangaSpec(
        root: '/library_manual_primary',
        relative: 'Series',
        title: 'Series',
        duplicateGroup: 'title:fp:manual-cover',
      ),
      duplicate: _mangaSpec(
        root: '/library_manual_duplicate',
        relative: 'Series Copy',
        title: 'Series',
        coverCachePath: manualCover.path,
        coverSourceKey: 'manual:right',
        duplicateGroup: 'title:fp:manual-cover',
      ),
    );
    expect(primary.coverCachePath, isNull);

    final outcome = await harness.controller.mergeDuplicateTitles(
      primary,
      duplicate,
    );
    expect(outcome, isA<Applied<void>>());

    final merged = await harness.repository.getMangaById(primary.id);
    expect(merged, isNotNull);
    expect(merged!.coverCachePath, manualCover.path);
    expect(merged.coverSourceKey, 'manual:right');
    expect(manualCover.existsSync(), isTrue);
  });

  test(
    'manual merge aborts without merging when progress removal is rejected',
    () async {
      final harness = await _Harness.create(
        preferencesBuilder: _RejectProgressRemovalPreferences.new,
      );
      final (primary, duplicate) = await _seedTitlePair(
        harness,
        primary: _mangaSpec(
          root: '/library_reject_primary',
          relative: 'Series',
          title: 'Series',
          duplicateGroup: 'title:fp:reject-progress',
        ),
        duplicate: _mangaSpec(
          root: '/library_reject_duplicate',
          relative: 'Series Copy',
          title: 'Series',
          duplicateGroup: 'title:fp:reject-progress',
        ),
      );
      await harness.preferences.writeProgress(
        duplicate.id,
        const MangaProgress(chapter: 0, page: 2),
      );

      final outcome = await harness.controller.mergeDuplicateTitles(
        primary,
        duplicate,
      );

      expect(outcome, isA<OperationFailure>());
      expect((outcome as OperationFailure).reason, FailureReason.writeRejected);
      expect(outcome, isNot(isA<Partial<void>>()));
      expect(await harness.repository.getMangaById(primary.id), isNotNull);
      expect(await harness.repository.getMangaById(duplicate.id), isNotNull);
      expect(
        (await harness.repository.getMangaById(primary.id))!.mergedSourceKeys,
        isEmpty,
      );
      expect(
        harness.preferences.readProgress(duplicate.id),
        const MangaProgress(chapter: 0, page: 2),
      );
      expect(harness.prefs.getString('manga_progress_${duplicate.id}'), '0:2');
      expect(harness.preferences.mergedGroupKeys(), isEmpty);
    },
  );

  test(
    'manual merge restores progress and decision when the database merge fails',
    () async {
      final harness = await _Harness.create(
        repositoryBuilder: _FailingMergeRepository.new,
      );
      final repository = harness.repository as _FailingMergeRepository;
      final (primary, duplicate) = await _seedTitlePair(
        harness,
        primary: _mangaSpec(
          root: '/library_rollback_primary',
          relative: 'Series',
          title: 'Series',
          duplicateGroup: 'title:fp:rollback-merge',
        ),
        duplicate: _mangaSpec(
          root: '/library_rollback_duplicate',
          relative: 'Series Copy',
          title: 'Series',
          duplicateGroup: 'title:fp:rollback-merge',
        ),
      );
      await harness.preferences.writeProgress(
        duplicate.id,
        const MangaProgress(chapter: 0, page: 3),
      );
      repository.failNextMergeTitles = true;

      final outcome = await harness.controller.mergeDuplicateTitles(
        primary,
        duplicate,
      );

      expect(outcome, isA<OperationFailure>());
      expect(await repository.getMangaById(primary.id), isNotNull);
      expect(await repository.getMangaById(duplicate.id), isNotNull);
      expect(
        harness.preferences.readProgress(duplicate.id),
        const MangaProgress(chapter: 0, page: 3),
      );
      expect(harness.prefs.getString('manga_progress_${duplicate.id}'), '0:3');
      expect(harness.preferences.mergedGroupKeys(), isEmpty);

      await harness.preferences.removeProgress(duplicate.id);
      repository.failNextMergeTitles = true;
      final retryOutcome = await harness.controller.mergeDuplicateTitles(
        primary,
        duplicate,
      );
      expect(retryOutcome, isA<OperationFailure>());
      expect(await repository.getMangaById(duplicate.id), isNotNull);
      expect(harness.preferences.readProgress(duplicate.id), isNull);
      expect(
        harness.prefs.containsKey('manga_progress_${duplicate.id}'),
        isFalse,
      );
      expect(harness.preferences.mergedGroupKeys(), isEmpty);
    },
  );

  test(
    'auto title merge removes unreferenced duplicate covers and stale progress',
    () async {
      final harness = await _Harness.create();
      final pageBytes = buildPng(width: 2, height: 3);
      final rootA = _writeLibraryRoot(pageBytes);
      final rootB = _writeLibraryRoot(pageBytes);

      expect(await harness.controller.addFolder(rootA.path), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(await harness.controller.addFolder(rootB.path), isTrue);

      final seeded = await harness.repository.getAllMangas();
      expect(seeded, hasLength(2));
      final primary = seeded.firstWhere(
        (manga) => manga.sourceKey.startsWith(rootA.path),
      );
      final duplicate = seeded.firstWhere(
        (manga) => manga.sourceKey.startsWith(rootB.path),
      );

      final sharedMetadataCover = File(
        '${harness.coverDir.path}/shared-metadata-auto.png',
      )..writeAsStringSync('shared metadata');
      final duplicateManualCover = File(
        '${harness.coverDir.path}/duplicate-manual-auto.png',
      )..writeAsStringSync('duplicate manual');
      await _setMetadataCover(
        harness.repository,
        primary.id,
        sharedMetadataCover.path,
      );
      await _setMetadataCover(
        harness.repository,
        duplicate.id,
        sharedMetadataCover.path,
      );
      await harness.repository.setManualCover(
        duplicate.id,
        duplicateManualCover.path,
        focus: MangaCoverFocus.right,
      );
      await harness.preferences.writeProgress(
        primary.id,
        const MangaProgress(chapter: 0, page: 1),
      );
      await harness.prefs.setString(
        'manga_progress_${duplicate.id}',
        '{broken',
      );
      await harness.prefs.setString('manga_progress_999999', '1:2');
      await harness.preferences.writeAutoMerge(true);

      // Rescan the other root: auto-merge deletes a record outside this root.
      await harness.controller.rescanRoot(rootA.path);

      expect(harness.controller.state.error, isNull);
      final surviving = await harness.repository.getAllMangas();
      expect(surviving, hasLength(1));
      final merged = surviving.single;
      expect(merged.id, primary.id);
      expect(merged.metadataCoverCachePath, sharedMetadataCover.path);
      expect(merged.coverCachePath, isNot(duplicateManualCover.path));
      expect(await harness.repository.getMangaById(duplicate.id), isNull);

      expect(sharedMetadataCover.existsSync(), isTrue);
      expect(duplicateManualCover.existsSync(), isFalse);
      expect(harness.prefs.getString('manga_progress_${duplicate.id}'), isNull);
      expect(
        harness.prefs.getString(
          'manga_quarantine_manga_progress_${duplicate.id}',
        ),
        '{broken',
      );
      expect(harness.prefs.getString('manga_progress_999999'), isNull);
      expect(
        harness.preferences.readProgress(primary.id),
        const MangaProgress(chapter: 0, page: 1),
      );
    },
  );

  test(
    'removing a title keeps a shared metadata cover referenced by a survivor',
    () async {
      final harness = await _Harness.create();
      final (primary, duplicate) = await _seedTitlePair(
        harness,
        primary: _mangaSpec(
          root: '/library_remove_primary',
          relative: 'Series',
          title: 'Series',
          duplicateGroup: 'title:fp:remove',
        ),
        duplicate: _mangaSpec(
          root: '/library_remove_duplicate',
          relative: 'Series Copy',
          title: 'Series',
          duplicateGroup: 'title:fp:remove',
        ),
      );
      final sharedCover = File('${harness.coverDir.path}/shared-remove.png')
        ..writeAsStringSync('shared metadata');
      await _setMetadataCover(harness.repository, primary.id, sharedCover.path);
      await _setMetadataCover(
        harness.repository,
        duplicate.id,
        sharedCover.path,
      );

      final outcome = await harness.controller.removeMangaFromLibrary(
        duplicate,
      );

      expect(outcome, isA<Applied<void>>());
      expect(await harness.repository.getMangaById(duplicate.id), isNull);
      final survivor = (await harness.repository.getMangaById(primary.id))!;
      expect(survivor.metadataCoverCachePath, sharedCover.path);
      expect(sharedCover.existsSync(), isTrue);
    },
  );

  test(
    'auto merge progress sweep failure surfaces writeRejected and retry prunes',
    () async {
      final harness = await _Harness.create(
        preferencesBuilder: _FlakyPrunePreferences.new,
      );
      final preferences = harness.preferences as _FlakyPrunePreferences;
      final root = _writeLibraryRoot(buildPng(width: 2, height: 3));

      expect(await harness.controller.addFolder(root.path), isTrue);
      expect(harness.controller.state.error, isNull);
      await harness.prefs.setString('manga_progress_999999', '1:2');
      preferences.failNextPrune = true;

      await harness.controller.rescanRoot(root.path);

      expect(harness.controller.state.error, isNotNull);
      expect(
        harness.controller.state.failureReasons,
        contains(FailureReason.writeRejected),
      );
      expect(harness.prefs.getString('manga_progress_999999'), '1:2');

      await harness.controller.retryFailed();

      expect(harness.controller.state.error, isNull);
      expect(harness.prefs.getString('manga_progress_999999'), isNull);
    },
  );
}
