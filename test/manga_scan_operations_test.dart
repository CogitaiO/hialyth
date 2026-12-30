import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/direct_storage.dart';
import 'package:nekaido_pre/data/services/manga_content_hash.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_duplicates.dart';
import 'package:nekaido_pre/data/services/manga_index_models.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/data/services/manga_source.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _ScanGate {
  final started = Completer<void>();
  final release = Completer<void>();
}

class _GatedMangaSource implements MangaSourceAccess {
  final List<String> scanRoots = [];
  final List<_ScanGate> _gates = [];
  int _scanIndex = 0;

  _ScanGate gateNextScan() {
    final gate = _ScanGate();
    _gates.add(gate);
    return gate;
  }

  @override
  bool isLocalLocation(String location) => false;

  bool failNextTree = false;

  @override
  Future<MangaDocumentTree?> scanTree(String root) async {
    scanRoots.add(root);
    final index = _scanIndex++;
    if (index < _gates.length) {
      final gate = _gates[index];
      if (!gate.started.isCompleted) gate.started.complete();
      await gate.release.future;
    }
    if (failNextTree) {
      failNextTree = false;
      throw const MangaScanException('Folder access revoked');
    }
    return const MangaDocumentTree(name: 'Library', entries: []);
  }

  @override
  Future<Uint8List> readBytes(String location, {required String cacheKey}) =>
      throw UnsupportedError('No file reads in gated source');

  @override
  Future<String> localPath(String location, {required String cacheKey}) =>
      throw UnsupportedError('No local paths in gated source');
}

class _RecordingMangaRepository extends MemoryMangaRepository {
  int reconcileCalls = 0;
  int resolveCalls = 0;
  int resolveFailuresRemaining = 0;
  int removeRootCalls = 0;
  bool failNextDeleteManga = false;
  bool failNextRemoveRoot = false;
  bool failNextMergeTitles = false;
  final List<String> removedRoots = [];
  Completer<void>? reconcileGate;
  Completer<void>? reconcileStarted;

  @override
  Future<void> deleteManga(int id) async {
    if (failNextDeleteManga) {
      failNextDeleteManga = false;
      throw StateError('deleteManga failed');
    }
    return super.deleteManga(id);
  }

  @override
  Future<List<Manga>> reconcileScan(
    String root,
    List<Manga> scanned, {
    Set<String> failedLocations = const {},
    MangaChapterHasher? hashChapter,
  }) async {
    reconcileCalls++;
    if (reconcileStarted != null && !reconcileStarted!.isCompleted) {
      reconcileStarted!.complete();
    }
    if (reconcileGate != null) await reconcileGate!.future;
    return super.reconcileScan(
      root,
      scanned,
      failedLocations: failedLocations,
      hashChapter: hashChapter,
    );
  }

  @override
  Future<List<Manga>> resolveLibraryDuplicates(
    MangaScanOptions options, {
    Set<String> knownMismatches = const {},
    Set<String>? discoveredMismatches,
    Map<String, String>? decisionMigrations,
  }) async {
    resolveCalls++;
    if (resolveFailuresRemaining > 0) {
      resolveFailuresRemaining--;
      throw const MangaScanException('manga duplicate resolution failed');
    }
    return super.resolveLibraryDuplicates(
      options,
      knownMismatches: knownMismatches,
      discoveredMismatches: discoveredMismatches,
      decisionMigrations: decisionMigrations,
    );
  }

  @override
  Future<void> removeRoot(String root) {
    removeRootCalls++;
    removedRoots.add(MangaRepository.normalizeRoot(root));
    if (failNextRemoveRoot) {
      failNextRemoveRoot = false;
      throw StateError('removeRoot failed');
    }
    return super.removeRoot(root);
  }

  @override
  Future<Manga?> mergeTitles(Id primaryId, Id duplicateId) async {
    if (failNextMergeTitles) {
      failNextMergeTitles = false;
      throw StateError('mergeTitles failed');
    }
    return super.mergeTitles(primaryId, duplicateId);
  }
}

class _FailingFolderPreferences extends MangaPreferences {
  _FailingFolderPreferences(super.prefs);

  int writeFolderCalls = 0;

  @override
  Future<bool> writeFolders(List<String> folders) async {
    writeFolderCalls++;
    return false;
  }
}

class _CountingPreferences extends MangaPreferences {
  _CountingPreferences(super.prefs);

  int writeFolderCalls = 0;

  @override
  Future<bool> writeFolders(List<String> folders) async {
    writeFolderCalls++;
    return super.writeFolders(folders);
  }
}

class _ScanHarness {
  _ScanHarness._({
    required this.preferences,
    required this.folders,
    required this.repository,
    required this.source,
    required this.covers,
  });

  static Future<_ScanHarness> create({
    List<String> folders = const [],
    MangaPreferences? preferences,
    _RecordingMangaRepository? repository,
  }) async {
    final resolvedPreferences =
        preferences ?? await _preferencesWithFolders(folders);
    return _ScanHarness._(
      preferences: resolvedPreferences,
      folders: MangaFoldersNotifier(resolvedPreferences),
      repository: repository ?? _RecordingMangaRepository(),
      source: _GatedMangaSource(),
      covers: _createCovers(),
    );
  }

  final MangaPreferences preferences;
  final MangaFoldersNotifier folders;
  final _RecordingMangaRepository repository;
  final _GatedMangaSource source;
  final Directory covers;
  final List<MangaScanController> _controllers = [];
  final Set<MangaScanController> _disposed = {};

  MangaScanController controller({
    DirectStorage directStorage = const DirectStorage(),
  }) {
    final controller = MangaScanController(
      directStorage: directStorage,
      repository: repository,
      scanner: MangaScanner(
        coverCache: MangaCoverCache(covers),
        sourceAccessFactory: (_) => source,
        background: false,
      ),
      folders: folders,
      preferences: preferences,
      coverDirectory: covers,
    );
    _controllers.add(controller);
    return controller;
  }

  void disposeController(MangaScanController controller) {
    if (_disposed.add(controller)) controller.dispose();
  }

  void dispose() {
    for (final controller in _controllers) {
      disposeController(controller);
    }
  }
}

Directory _createCovers() {
  final directory = Directory.systemTemp.createTempSync('hialyth_scan_ops_');
  addTearDown(() => directory.deleteSync(recursive: true));
  return directory;
}

Future<MangaPreferences> _preferencesWithFolders(List<String> folders) async {
  SharedPreferences.setMockInitialValues({
    'manga_folders': [
      for (final folder in folders) MangaRepository.normalizeRoot(folder),
    ],
  });
  return MangaPreferences(await SharedPreferences.getInstance());
}

Future<_CountingPreferences> _countingPreferences(List<String> folders) async {
  SharedPreferences.setMockInitialValues({
    'manga_folders': [
      for (final folder in folders) MangaRepository.normalizeRoot(folder),
    ],
  });
  return _CountingPreferences(await SharedPreferences.getInstance());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'revocation during a direct manga scan stops persistence and reconcile',
    () async {
      const root = '/storage/emulated/0/Manga';
      const channel = MethodChannel('hialyth/direct_storage');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var allowed = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'validate');
        expect(call.arguments['path'], root);
        return allowed ? 'available' : 'access_denied';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final harness = await _ScanHarness.create();
      addTearDown(harness.dispose);
      final controller = harness.controller(
        directStorage: const DirectStorage(android: true),
      );
      final gate = harness.source.gateNextScan();
      final add = controller.addFolder(root);
      await gate.started.future;
      allowed = false;
      gate.release.complete();
      expect(await add, isFalse);
      expect(controller.state.failureReasons, {FailureReason.accessDenied});
      expect(harness.folders.state, isEmpty);
      expect(harness.repository.reconcileCalls, 0);

      allowed = true;
      expect(await controller.addFolder(root), isTrue);
      allowed = false;
      await controller.rescanRoot(root);
      expect(harness.folders.state, [root]);
      expect(harness.repository.reconcileCalls, 1);
      expect(harness.source.scanRoots, [root, root]);
    },
  );

  test('cancel stops a blocked scan and a later scan still succeeds', () async {
    const root = 'content://hialyth/manga-cancel';
    final normalized = MangaRepository.normalizeRoot(root);
    final harness = await _ScanHarness.create(folders: [root]);
    addTearDown(harness.dispose);
    final controller = harness.controller();

    final gate = harness.source.gateNextScan();
    final scan = controller.rescanRoot(root);
    await gate.started.future;
    expect(harness.source.scanRoots, [normalized]);
    expect(controller.state.running, isTrue);
    expect(controller.state.scanningRoot, normalized);
    expect(controller.state.canCancel, isTrue);
    expect(controller.state.cancelling, isFalse);
    expect(controller.state.cancelled, isFalse);

    controller.cancel();
    expect(controller.state.running, isTrue);
    expect(controller.state.canCancel, isFalse);
    expect(controller.state.cancelling, isTrue);
    expect(controller.state.cancelled, isFalse);

    gate.release.complete();
    await scan;

    expect(controller.state.running, isFalse);
    expect(controller.state.scanningRoot, isNull);
    expect(controller.state.canCancel, isFalse);
    expect(controller.state.cancelling, isFalse);
    expect(controller.state.cancelled, isTrue);
    expect(controller.state.error, isNull);
    expect(harness.repository.reconcileCalls, 0);
    expect(harness.folders.state, [normalized]);
    expect(harness.preferences.readFolders(), [normalized]);

    final nextGate = harness.source.gateNextScan();
    final nextScan = controller.rescanRoot(root);
    await nextGate.started.future;
    expect(harness.source.scanRoots, [normalized, normalized]);
    expect(controller.state.running, isTrue);
    expect(controller.state.scanningRoot, normalized);
    expect(controller.state.canCancel, isTrue);
    expect(controller.state.cancelling, isFalse);
    expect(controller.state.cancelled, isFalse);
    expect(controller.state.error, isNull);

    nextGate.release.complete();
    await nextScan;

    expect(controller.state.running, isFalse);
    expect(controller.state.scanningRoot, isNull);
    expect(controller.state.canCancel, isFalse);
    expect(controller.state.cancelling, isFalse);
    expect(controller.state.cancelled, isFalse);
    expect(controller.state.lastScan, isNotNull);
    expect(controller.state.error, isNull);
    expect(harness.repository.reconcileCalls, 1);
    expect(harness.folders.state, [normalized]);
    expect(harness.preferences.readFolders(), [normalized]);
  });

  test(
    'dispose during a scan prevents repository and folder persistence',
    () async {
      const root = 'content://hialyth/manga-dispose';
      final normalized = MangaRepository.normalizeRoot(root);
      final harness = await _ScanHarness.create();
      addTearDown(harness.dispose);
      final controller = harness.controller();

      final gate = harness.source.gateNextScan();
      final scan = controller.addFolder(root);
      await gate.started.future;
      expect(harness.source.scanRoots, [normalized]);
      expect(controller.state.running, isTrue);

      harness.disposeController(controller);
      gate.release.complete();
      final saved = await scan;

      expect(saved, isFalse);
      expect(harness.repository.reconcileCalls, 0);
      expect(harness.repository.mangasForTest, isEmpty);
      expect(harness.folders.state, isEmpty);
      expect(harness.preferences.readFolders(), isEmpty);
    },
  );

  test('removeFolder during a scan is queued and applied afterwards', () async {
    const root = 'content://hialyth/manga-remove';
    final normalized = MangaRepository.normalizeRoot(root);
    final harness = await _ScanHarness.create(folders: [root]);
    addTearDown(harness.dispose);
    final controller = harness.controller();

    final gate = harness.source.gateNextScan();
    final scan = controller.rescanRoot(root);
    await gate.started.future;
    final removal = controller.removeFolder(root);

    expect(harness.folders.state, [normalized]);
    expect(harness.repository.removeRootCalls, 0);

    gate.release.complete();
    await scan;
    await removal;

    expect(harness.repository.removeRootCalls, 1);
    expect(harness.repository.removedRoots, [normalized]);
    expect(harness.folders.state, isEmpty);
    expect(harness.preferences.readFolders(), isEmpty);
    expect(harness.source.scanRoots, [normalized]);
    expect(controller.state.running, isFalse);
    expect(controller.state.scanningRoot, isNull);
    expect(controller.state.canCancel, isFalse);
    expect(controller.state.cancelling, isFalse);
    expect(controller.state.cancelled, isFalse);
    expect(controller.state.error, isNull);
  });

  test(
    'second controller is rejected during a scan and admitted afterwards',
    () async {
      const root = 'content://hialyth/manga-duplicate';
      final normalized = MangaRepository.normalizeRoot(root);
      final harness = await _ScanHarness.create(folders: [root]);
      addTearDown(harness.dispose);
      final firstController = harness.controller();
      final secondController = harness.controller();

      final firstGate = harness.source.gateNextScan();
      final first = firstController.rescanRoot(root);
      await firstGate.started.future;
      expect(harness.source.scanRoots, [normalized]);
      expect(firstController.state.running, isTrue);
      expect(firstController.state.scanningRoot, normalized);

      await secondController.rescanRoot(root);
      expect(harness.source.scanRoots, [normalized]);
      expect(secondController.state.running, isFalse);
      expect(secondController.state.scanningRoot, isNull);
      expect(harness.repository.reconcileCalls, 0);

      final secondGate = harness.source.gateNextScan();
      firstGate.release.complete();
      await first;
      expect(firstController.state.running, isFalse);
      expect(firstController.state.error, isNull);
      expect(harness.repository.reconcileCalls, 1);

      final second = secondController.rescanRoot(root);
      await secondGate.started.future;
      expect(harness.source.scanRoots, [normalized, normalized]);
      expect(secondController.state.running, isTrue);
      expect(secondController.state.scanningRoot, normalized);
      expect(secondController.state.canCancel, isTrue);
      expect(secondController.state.cancelling, isFalse);
      expect(secondController.state.cancelled, isFalse);

      secondGate.release.complete();
      await second;

      expect(secondController.state.running, isFalse);
      expect(secondController.state.scanningRoot, isNull);
      expect(secondController.state.canCancel, isFalse);
      expect(secondController.state.cancelling, isFalse);
      expect(secondController.state.cancelled, isFalse);
      expect(secondController.state.lastScan, isNotNull);
      expect(secondController.state.error, isNull);
      expect(harness.repository.reconcileCalls, 2);
    },
  );

  test(
    'reconcile failure after folder save keeps the root saved and retryable',
    () async {
      const root = 'content://hialyth/manga-reconcile-failure';
      addTearDown(AppLog.resetForTests);
      final normalized = MangaRepository.normalizeRoot(root);
      final harness = await _ScanHarness.create();
      addTearDown(harness.dispose);
      harness.repository.resolveFailuresRemaining = 1;
      final controller = harness.controller();

      final saved = await controller.addFolder(root);

      expect(saved, isFalse);
      expect(harness.repository.reconcileCalls, 1);
      expect(harness.repository.resolveCalls, 1);
      expect(harness.repository.removeRootCalls, 0);
      expect(harness.repository.removedRoots, isEmpty);
      expect(harness.folders.state, [normalized]);
      expect(harness.preferences.readFolders(), [normalized]);
      expect(controller.state.running, isFalse);
      expect(controller.state.scanningRoot, isNull);
      expect(controller.state.canCancel, isFalse);
      expect(controller.state.cancelling, isFalse);
      expect(controller.state.cancelled, isFalse);
      expect(controller.state.error, contains('duplicate resolution failed'));
      await AppLog.flush();
      final failure = AppLog.recent.lastWhere(
        (r) => r.event == 'manga.scan.failed',
      );
      expect(failure.data?['stage'], 'commit');
      expect(failure.error?['stack'], isNotEmpty);
      expect(failure.data.toString(), isNot(contains(root)));

      await controller.rescanRoot(root);

      expect(harness.repository.reconcileCalls, 2);
      expect(harness.repository.resolveCalls, 2);
      expect(harness.repository.removeRootCalls, 0);
      expect(harness.folders.state, [normalized]);
      expect(harness.preferences.readFolders(), [normalized]);
      expect(controller.state.running, isFalse);
      expect(controller.state.scanningRoot, isNull);
      expect(controller.state.cancelled, isFalse);
      expect(controller.state.lastScan, isNotNull);
      expect(controller.state.error, isNull);
    },
  );

  test(
    'replacement controller completes before the disposed controller scan',
    () async {
      const root = 'content://hialyth/manga-replacement';
      final normalized = MangaRepository.normalizeRoot(root);
      final harness = await _ScanHarness.create(folders: [root]);
      addTearDown(harness.dispose);
      final oldController = harness.controller();
      final oldGate = harness.source.gateNextScan();
      final oldScan = oldController.rescanRoot(root);
      await oldGate.started.future;
      expect(harness.source.scanRoots, [normalized]);
      expect(oldController.state.running, isTrue);

      harness.disposeController(oldController);
      final replacement = harness.controller();
      await replacement.rescanRoot(root);

      expect(harness.source.scanRoots, [normalized, normalized]);
      expect(harness.repository.reconcileCalls, 1);
      expect(harness.repository.removeRootCalls, 0);
      expect(replacement.state.running, isFalse);
      expect(replacement.state.lastScan, isNotNull);
      expect(replacement.state.error, isNull);

      oldGate.release.complete();
      await oldScan;

      expect(harness.source.scanRoots, [normalized, normalized]);
      expect(harness.repository.reconcileCalls, 1);
      expect(harness.repository.resolveCalls, 1);
      expect(harness.repository.removeRootCalls, 0);
      expect(harness.folders.state, [normalized]);
      expect(harness.preferences.readFolders(), [normalized]);
    },
  );

  test('failed folder save settles state and reports an error', () async {
    const root = 'content://hialyth/manga-save-failure';
    final normalized = MangaRepository.normalizeRoot(root);
    SharedPreferences.setMockInitialValues(const {});
    final preferences = _FailingFolderPreferences(
      await SharedPreferences.getInstance(),
    );
    final harness = await _ScanHarness.create(preferences: preferences);
    addTearDown(harness.dispose);
    final controller = harness.controller();

    final gate = harness.source.gateNextScan();
    final scan = controller.addFolder(root);
    await gate.started.future;
    gate.release.complete();
    final saved = await scan;

    expect(saved, isFalse);
    expect(preferences.writeFolderCalls, greaterThan(0));
    expect(harness.repository.reconcileCalls, 0);
    expect(harness.repository.resolveCalls, 0);
    expect(harness.source.scanRoots, [normalized]);
    expect(harness.folders.state, isEmpty);
    expect(preferences.readFolders(), isEmpty);
    expect(controller.state.running, isFalse);
    expect(controller.state.scanningRoot, isNull);
    expect(controller.state.canCancel, isFalse);
    expect(controller.state.cancelling, isFalse);
    expect(controller.state.cancelled, isFalse);
    final error = controller.state.error;
    expect(error, isNotNull);
    expect(error, isNotEmpty);
    expect(error!.toLowerCase(), anyOf(contains('folder'), contains('save')));
  });

  test(
    'disposing the provider while scanning cancels before reconciliation',
    () async {
      const root = 'content://hialyth/manga-provider-dispose';
      final normalized = MangaRepository.normalizeRoot(root);
      SharedPreferences.setMockInitialValues({
        'manga_folders': [normalized],
      });
      final prefs = await SharedPreferences.getInstance();
      final covers = _createCovers();
      final repository = _RecordingMangaRepository();
      final source = _GatedMangaSource();
      final gate = source.gateNextScan();
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          mangaRepoProvider.overrideWithValue(repository),
          mangaCoverDirectoryProvider.overrideWithValue(covers),
          mangaScannerProvider.overrideWithValue(
            MangaScanner(
              coverCache: MangaCoverCache(covers),
              sourceAccessFactory: (_) => source,
              background: false,
            ),
          ),
        ],
      );

      final controller = container.read(mangaScanProvider.notifier);
      final scan = controller.rescanAll();
      await gate.started.future;
      expect(controller.state.running, isTrue);
      expect(source.scanRoots, [normalized]);

      container.dispose();
      gate.release.complete();
      await scan;

      expect(repository.reconcileCalls, 0);
      expect(repository.resolveCalls, 0);
    },
  );

  test('failed rescan preserves previously saved manga and progress', () async {
    const root = 'content://hialyth/manga-unavailable';
    final normalized = MangaRepository.normalizeRoot(root);
    final harness = await _ScanHarness.create(folders: [root]);
    addTearDown(harness.dispose);
    final seeded = (await harness.repository.reconcileScan(root, [
      Manga()
        ..sourceKey = '$normalized::Series'
        ..title = 'Series'
        ..rootPath = normalized
        ..relativePath = 'Series'
        ..folderPath = '$normalized/Series'
        ..chapters = [
          MangaChapter.from(
            title: 'Chapter 1',
            source: '$normalized/Series/ch1',
            stableKey: 'ch-1',
            pages: [
              MangaPage.image(source: 'p1.jpg'),
              MangaPage.image(source: 'p2.jpg'),
            ],
          ),
        ],
    ])).single;
    await harness.repository.saveProgressByKey(seeded.id, 'ch-1', 1);

    final controller = harness.controller();
    harness.source.failNextTree = true;
    await controller.rescanRoot(root);

    expect(controller.state.error, contains('Folder access revoked'));
    expect(controller.state.failedRoot, normalized);
    final stored = await harness.repository.getMangaById(seeded.id);
    expect(stored, isNotNull);
    expect(stored!.currentChapterKey, 'ch-1');
    expect(stored.currentPage, 1);
  });

  test('removeMangaFromLibrary does not leave orphaned ignoredEntries when deleteManga fails', () async {
    const root = 'content://hialyth/manga-remove-fail';
    final normalized = MangaRepository.normalizeRoot(root);
    final harness = await _ScanHarness.create(folders: [root]);
    addTearDown(harness.dispose);
    final seeded = (await harness.repository.reconcileScan(root, [
      Manga()
        ..sourceKey = '$normalized::Series'
        ..title = 'Series'
        ..rootPath = normalized
        ..relativePath = 'Series'
        ..folderPath = '$normalized/Series'
        ..chapters = [
          MangaChapter.from(
            title: 'Chapter 1',
            source: '$normalized/Series/ch1',
            stableKey: 'ch-1',
            pages: [MangaPage.image(source: 'p1.jpg')],
          ),
        ],
    ])).single;

    final controller = harness.controller();
    await harness.preferences.writeProgress(
      seeded.id,
      const MangaProgress(chapterKey: 'ch-1', chapter: 0, page: 0),
    );
    harness.repository.failNextDeleteManga = true;
    final outcome = await controller.removeMangaFromLibrary(seeded);

    expect(outcome, isA<OperationFailure>());
    expect(controller.state.error, isNull);
    expect(harness.preferences.readIgnoredEntries(), isEmpty);
    expect(harness.preferences.readProgress(seeded.id), isNotNull);
  });

  test('restore reports partial success when ignore removal succeeded but rescan failed', () async {
    const root = 'content://hialyth/manga-restore-partial';
    final normalized = MangaRepository.normalizeRoot(root);
    final harness = await _ScanHarness.create(folders: [root]);
    addTearDown(harness.dispose);
    final entry = MangaIgnoredEntry(
      key: 'title:$normalized::Series',
      kind: MangaIgnoreKind.title,
      rootPath: normalized,
      mangaSourceKey: '$normalized::Series',
      title: 'Series',
    );
    await harness.preferences.addIgnoredEntry(entry);
    final controller = harness.controller();
    harness.source.failNextTree = true;

    final outcome = await controller.restoreIgnoredEntry(entry);

    expect(outcome, isA<Partial<void>>());
    final partial = outcome as Partial<void>;
    expect(partial.failure.stage, 'rescan');
    expect(harness.preferences.readIgnoredEntries(), isEmpty);
    expect(controller.state.error, contains('Folder access revoked'));
  });

  test(
    'folder removal rolls back the saved root when repository delete fails',
    () async {
      const root = 'content://hialyth/manga-remove-root-fail';
      final normalized = MangaRepository.normalizeRoot(root);
      final harness = await _ScanHarness.create(folders: [root]);
      addTearDown(harness.dispose);
      final controller = harness.controller();
      await controller.addFolder(root);
      expect(harness.folders.state, [normalized]);

      harness.repository.failNextRemoveRoot = true;
      final outcome = await controller.removeFolder(root);

      expect(outcome, isA<OperationFailure>());
      expect(harness.folders.state, [normalized]);
      expect(harness.preferences.readFolders(), [normalized]);
      expect(controller.state.error, isNull);
    },
  );

  test(
    'failed new manga folder retry keeps add intent with zero saved roots',
    () async {
      const root = 'content://hialyth/manga-add-retry-zero';
      final normalized = MangaRepository.normalizeRoot(root);
      final preferences = await _countingPreferences(const []);
      final harness = await _ScanHarness.create(preferences: preferences);
      addTearDown(harness.dispose);
      final controller = harness.controller();
      harness.source.failNextTree = true;

      final saved = await controller.addFolder(root);

      expect(saved, isFalse);
      expect(controller.state.failedRoot, normalized);
      expect(controller.state.attempted, 1);
      expect(controller.state.committed, 0);
      expect(controller.state.failed, 1);
      expect(harness.folders.state, isEmpty);
      expect(preferences.writeFolderCalls, 0);

      await controller.retryFailed();

      expect(harness.source.scanRoots, [normalized, normalized]);
      expect(controller.state.error, isNull);
      expect(controller.state.cancelled, isFalse);
      expect(controller.state.attempted, 1);
      expect(controller.state.committed, 1);
      expect(controller.state.failed, 0);
      expect(harness.folders.state, [normalized]);
      expect(preferences.readFolders(), [normalized]);
      expect(preferences.writeFolderCalls, 1);
      expect(harness.repository.reconcileCalls, 1);
    },
  );

  test('failed new manga folder retry with one other root saves only the failed root once', () async {
    const root = 'content://hialyth/manga-add-retry-one';
    const other = 'content://hialyth/manga-existing';
    final normalized = MangaRepository.normalizeRoot(root);
    final normalizedOther = MangaRepository.normalizeRoot(other);
    final preferences = await _countingPreferences([other]);
    final harness = await _ScanHarness.create(preferences: preferences);
    addTearDown(harness.dispose);
    final controller = harness.controller();
    harness.source.failNextTree = true;

    expect(await controller.addFolder(root), isFalse);
    expect(harness.folders.state, [normalizedOther]);
    expect(preferences.writeFolderCalls, 0);

    await controller.retryFailed();

    expect(harness.source.scanRoots, [normalized, normalized]);
    expect(harness.folders.state, [normalizedOther, normalized]);
    expect(preferences.readFolders(), [normalizedOther, normalized]);
    expect(preferences.writeFolderCalls, 1);
    expect(controller.state.error, isNull);
    expect(harness.repository.reconcileCalls, 1);
  });

  test(
    'retryFailed after failed reconcile keeps the root saved once',
    () async {
      const root = 'content://hialyth/manga-retry-saved';
      final normalized = MangaRepository.normalizeRoot(root);
      final preferences = await _countingPreferences(const []);
      final harness = await _ScanHarness.create(preferences: preferences);
      addTearDown(harness.dispose);
      harness.repository.resolveFailuresRemaining = 1;
      final controller = harness.controller();

      expect(await controller.addFolder(root), isFalse);
      expect(harness.folders.state, [normalized]);
      expect(preferences.writeFolderCalls, 1);
      expect(controller.state.failedRoot, normalized);

      await controller.retryFailed();

      expect(controller.state.error, isNull);
      expect(harness.folders.state, [normalized]);
      expect(preferences.readFolders(), [normalized]);
      expect(preferences.writeFolderCalls, 1);
      expect(harness.repository.reconcileCalls, 2);
      expect(harness.repository.resolveCalls, 2);
    },
  );

  test('retry skips successful manga roots and stops after recovery', () async {
    const roots = ['content://hialyth/manga-a', 'content://hialyth/manga-b'];
    final harness = await _ScanHarness.create(folders: roots);
    addTearDown(harness.dispose);
    final controller = harness.controller();
    harness.source.failNextTree = true;
    await controller.rescanAll();
    expect(controller.state.partial, isTrue);
    await controller.retryFailed();
    expect(controller.state.error, isNull);
    await controller.retryFailed();
    expect(harness.source.scanRoots, [...roots, roots.first]);
  });

  test(
    'cancelling a multi-root manga rescan reports attempted and skipped',
    () async {
      const rootA = 'content://hialyth/manga-multi-a';
      const rootB = 'content://hialyth/manga-multi-b';
      final normalizedA = MangaRepository.normalizeRoot(rootA);
      final normalizedB = MangaRepository.normalizeRoot(rootB);
      final harness = await _ScanHarness.create(folders: [rootA, rootB]);
      addTearDown(harness.dispose);
      final controller = harness.controller();
      final gate = harness.source.gateNextScan();

      final scan = controller.rescanAll();
      await gate.started.future;
      expect(harness.source.scanRoots, [normalizedA]);
      controller.cancel();
      gate.release.complete();
      await scan;

      expect(harness.source.scanRoots, [normalizedA]);
      expect(controller.state.cancelled, isTrue);
      expect(controller.state.attempted, 1);
      expect(controller.state.committed, 0);
      expect(controller.state.skipped, 1);
      expect(controller.state.failed, 0);
      expect(controller.state.error, isNull);
      expect(harness.repository.reconcileCalls, 0);
      expect(harness.folders.state, [normalizedA, normalizedB]);
    },
  );

  test(
    'cancel before commit of a new manga folder leaves it unsaved',
    () async {
      const root = 'content://hialyth/manga-cancel-before-save';
      final normalized = MangaRepository.normalizeRoot(root);
      final preferences = await _countingPreferences(const []);
      final harness = await _ScanHarness.create(preferences: preferences);
      addTearDown(harness.dispose);
      final controller = harness.controller();
      final gate = harness.source.gateNextScan();

      final scan = controller.addFolder(root);
      await gate.started.future;
      controller.cancel();
      gate.release.complete();
      final saved = await scan;

      expect(saved, isFalse);
      expect(harness.source.scanRoots, [normalized]);
      expect(controller.state.cancelled, isTrue);
      expect(controller.state.committed, 0);
      expect(controller.state.attempted, 1);
      expect(harness.folders.state, isEmpty);
      expect(preferences.writeFolderCalls, 0);
      expect(harness.repository.reconcileCalls, 0);
    },
  );

  test('cancel during the manga commit finishes the commit intact', () async {
    const root = 'content://hialyth/manga-cancel-commit';
    final normalized = MangaRepository.normalizeRoot(root);
    final preferences = await _countingPreferences(const []);
    final harness = await _ScanHarness.create(preferences: preferences);
    addTearDown(harness.dispose);
    harness.repository
      ..reconcileGate = Completer<void>()
      ..reconcileStarted = Completer<void>();
    final controller = harness.controller();

    final pending = controller.addFolder(root);
    await harness.repository.reconcileStarted!.future;
    expect(harness.folders.state, [normalized]);
    controller.cancel();
    harness.repository.reconcileGate!.complete();
    final saved = await pending;

    expect(saved, isTrue);
    expect(controller.state.error, isNull);
    expect(controller.state.cancelled, isFalse);
    expect(controller.state.committed, 1);
    expect(harness.folders.state, [normalized]);
    expect(preferences.writeFolderCalls, 1);
    expect(harness.repository.reconcileCalls, 1);
  });

  test('partial manga scan returns failure and separates warnings', () async {
    final root = Directory.systemTemp.createTempSync('hialyth_manga_partial_');
    addTearDown(() => root.deleteSync(recursive: true));
    final series = Directory('${root.path}/Series')
      ..createSync(recursive: true);
    File('${series.path}/01.jpg').writeAsBytesSync([1]);
    File('${root.path}/Broken.cbz').writeAsBytesSync([1, 2, 3]);
    final covers = _createCovers();
    final preferences = await _preferencesWithFolders(const []);
    final repository = _RecordingMangaRepository();
    final folders = MangaFoldersNotifier(preferences);
    final controller = MangaScanController(
      repository: repository,
      scanner: MangaScanner(
        coverCache: MangaCoverCache(covers),
        background: false,
      ),
      folders: folders,
      preferences: preferences,
      coverDirectory: covers,
    );
    addTearDown(controller.dispose);

    final saved = await controller.addFolder(root.path);

    expect(saved, isFalse);
    expect(controller.state.error, contains('Broken.cbz'));
    expect(controller.state.warnings, isEmpty);
    expect(
      controller.state.failedRoot,
      MangaRepository.normalizeRoot(root.path),
    );
    expect(controller.state.attempted, 1);
    expect(controller.state.committed, 1);
    expect(controller.state.failed, 1);
    expect(folders.state, [MangaRepository.normalizeRoot(root.path)]);
    expect(repository.reconcileCalls, 1);
  });

  test('removed manga folder can be re-added and survives restart', () async {
    const root = 'content://hialyth/manga-readd';
    final normalized = MangaRepository.normalizeRoot(root);
    final preferences = await _countingPreferences([root]);
    final harness = await _ScanHarness.create(preferences: preferences);
    addTearDown(harness.dispose);
    final controller = harness.controller();
    await controller.addFolder(root);
    expect(harness.folders.state, [normalized]);

    final removed = await controller.removeFolder(root);
    expect(removed, isA<Applied<void>>());
    expect(harness.folders.state, isEmpty);
    expect(preferences.readFolders(), isEmpty);

    expect(await controller.addFolder(root), isTrue);
    expect(harness.folders.state, [normalized]);
    expect(preferences.readFolders(), [normalized]);

    final restartedFolders = MangaFoldersNotifier(preferences);
    expect(restartedFolders.state, [normalized]);
    expect(preferences.readFolders(), [normalized]);
  });

  test(
    'removing a manga folder keeps shared anime roots and preferences',
    () async {
      const root = '/shared-library-root';
      SharedPreferences.setMockInitialValues({
        'library_folders': [root],
        'manga_folders': [root],
      });
      final prefs = await SharedPreferences.getInstance();
      final preferences = MangaPreferences(prefs);
      final folders = MangaFoldersNotifier(preferences);
      final covers = _createCovers();
      final repository = _RecordingMangaRepository();
      final controller = MangaScanController(
        repository: repository,
        scanner: MangaScanner(
          coverCache: MangaCoverCache(covers),
          background: false,
        ),
        folders: folders,
        preferences: preferences,
        coverDirectory: covers,
      );
      addTearDown(controller.dispose);

      final outcome = await controller.removeFolder(root);

      expect(outcome, isA<Applied<void>>());
      expect(preferences.readFolders(), isEmpty);
      expect(prefs.getStringList('library_folders'), [root]);
      expect(repository.removeRootCalls, 1);
    },
  );

  test(
    'queued mutation starts promptly after cancelling a real background scan',
    () async {
      final root = Directory.systemTemp.createTempSync('hialyth_bg_scan_');
      addTearDown(() => root.deleteSync(recursive: true));
      for (var i = 0; i < 100; i++) {
        final series = Directory('${root.path}/Series $i')
          ..createSync(recursive: true);
        File('${series.path}/cover.jpg').writeAsBytesSync([i]);
        File('${series.path}/01.jpg').writeAsBytesSync([i]);
      }
      final covers = _createCovers();
      final preferences = await _preferencesWithFolders([root.path]);
      final folders = MangaFoldersNotifier(preferences);
      final repository = _RecordingMangaRepository();
      final controller = MangaScanController(
        repository: repository,
        scanner: MangaScanner(coverCache: MangaCoverCache(covers)),
        folders: folders,
        preferences: preferences,
        coverDirectory: covers,
      );
      addTearDown(controller.dispose);

      final scan = controller.rescanRoot(root.path);
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (covers.listSync().isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(covers.listSync(), isNotEmpty);

      controller.cancel();
      final stopwatch = Stopwatch()..start();
      final removal = controller.removeFolder(root.path);
      final outcome = await removal.timeout(const Duration(seconds: 3));
      stopwatch.stop();
      await scan.timeout(const Duration(seconds: 3));

      expect(outcome, isA<Applied<void>>());
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
      expect(folders.state, isEmpty);
      expect(repository.removeRootCalls, 1);
      expect(repository.reconcileCalls, 0);
      final cached = covers.listSync().length;
      expect(cached, lessThan(100));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(covers.listSync().length, cached);
    },
  );
}
