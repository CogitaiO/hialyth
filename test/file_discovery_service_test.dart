import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/direct_storage.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/providers/scan_provider.dart';

class ScanRepository extends Fake implements AnimeRepository {
  int reconciliations = 0;
  Map<String, List<String>>? grouped;

  @override
  Future<List<Anime>> reconcileScan(
    String folder,
    Map<String, List<String>> grouped, {
    Set<String> unclassified = const {},
  }) async {
    reconciliations++;
    this.grouped = grouped;
    return [];
  }
}

class _PhaseRepository extends ScanRepository {
  Anime? affected;
  Completer<void>? reconcileGate;
  Completer<void>? reconcileStarted;

  @override
  Future<List<Anime>> reconcileScan(
    String folder,
    Map<String, List<String>> grouped, {
    Set<String> unclassified = const {},
  }) async {
    reconciliations++;
    this.grouped = grouped;
    if (reconcileStarted != null && !reconcileStarted!.isCompleted) {
      reconcileStarted!.complete();
    }
    if (reconcileGate != null) await reconcileGate!.future;
    return affected == null ? const [] : [affected!];
  }

  @override
  Future<bool> applyMetadata(
    Id id,
    MetadataDetails details, {
    Anime? expected,
    bool onlyIfMissing = false,
    bool replaceCover = false,
  }) async => true;
}

class _CancelFailureScanner extends Fake implements FileDiscoveryService {
  final gate = Completer<void>();

  @override
  Future<ScanResult> scanAndGroupFiles(
    String folderPath, {
    bool Function()? isCancelled,
    Future<void>? cancellation,
  }) async {
    await gate.future;
    throw StateError('Storage failed concurrently');
  }
}

void stalledWorker((String, SendPort) request) {
  Timer.periodic(const Duration(seconds: 1), (_) {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Android rejects loss of direct access before committing an empty scan',
    () async {
      final directory = Directory.systemTemp.createTempSync('direct-anime');
      addTearDown(() => directory.deleteSync(recursive: true));
      const channel = MethodChannel('hialyth/direct_storage');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var checks = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'validate');
        expect(call.arguments['path'], directory.path);
        return ++checks == 2 ? 'access_denied' : 'available';
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final repository = ScanRepository();
      final scanner = FileDiscoveryService(
        repository,
        directStorage: const DirectStorage(android: true),
      );
      await expectLater(
        scanner.scanAndGroupFiles(directory.path),
        throwsA(
          isA<PlatformException>().having(
            (e) => e.code,
            'code',
            'access_denied',
          ),
        ),
      );
      expect(repository.reconciliations, 0);

      final episode = File('${directory.path}/Orbit - 01.mkv')..createSync();
      File('${directory.path}/Orbit - 01.mka').createSync();
      File('${directory.path}/Orbit - 01.ass').createSync();
      final result = await scanner.scanAndGroupFiles(directory.path);
      expect(result.committed, isTrue);
      expect(repository.grouped, {
        'Orbit': [episode.path],
      });
      expect(checks, 4);
    },
  );
  test('Android document scan groups names and keeps document URIs', () async {
    const channel = MethodChannel('hialyth/android_documents');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'scan');
          return {
            'complete': true,
            'entries': [
              {
                'name': 'Example - 01.mkv',
                'uri': 'content://provider/tree/a/document/1',
              },
              {
                'name': 'Example - 02.mkv',
                'uri': 'content://provider/tree/a/document/2',
              },
            ],
          };
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final repo = ScanRepository();
    final result = await FileDiscoveryService(repo)
        .scanAndGroupFiles('content://provider/tree/a');
    expect(result.files, 2);
    expect(repo.grouped!['Example'], hasLength(2));
  });
  test(
    'cancels a running worker without reconciling partial results',
    () async {
      final repo = ScanRepository();
      final cancellation = Completer<void>();
      final scanner = FileDiscoveryService(repo, scanWorker: stalledWorker);
      final pending = scanner.scanAndGroupFiles(
        '/unused',
        cancellation: cancellation.future,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      cancellation.complete();
      final result = await pending.timeout(const Duration(seconds: 2));
      expect(result.cancelled, isTrue);
      expect(result.committed, isFalse);
      expect(result.metadataAttempted, 0);
      expect(repo.reconciliations, 0);
    },
  );

  test('times out without reconciling partial results', () async {
    final repo = ScanRepository();
    final scanner = FileDiscoveryService(
      repo,
      scanWorker: stalledWorker,
      scanTimeout: const Duration(milliseconds: 30),
    );
    await expectLater(
      scanner.scanAndGroupFiles('/unused'),
      throwsA(isA<TimeoutException>()),
    );
    expect(repo.reconciliations, 0);
  });

  test(
    'structured episode parsing does not change existing scan keys',
    () async {
      final repo = ScanRepository();
      final directory = await Directory.systemTemp.createTemp('hialyth-scan-');
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/Orbit.S02E03.mkv';
      await File(path).create();
      await FileDiscoveryService(repo).scanAndGroupFiles(directory.path);
      expect(repo.grouped, {
        'Orbit S02E03': [path],
      });
    },
  );

  test('scans actual media and reports unavailable folders', () async {
    final repo = ScanRepository();
    final scanner = FileDiscoveryService(repo);
    final directory = await Directory.systemTemp.createTemp('hialyth-scan-');
    addTearDown(() => directory.delete(recursive: true));
    await File('${directory.path}/Example - 01.mkv').create();
    await File('${directory.path}/ignore.txt').create();
    final result = await scanner.scanAndGroupFiles(directory.path);
    expect(result.files, 1);
    expect(repo.reconciliations, 1);
    expect(repo.grouped!.values.single, hasLength(1));
    await expectLater(
      scanner.scanAndGroupFiles('${directory.path}/missing'),
      throwsA(isA<FileSystemException>()),
    );
    expect(repo.reconciliations, 1);
  });

  test('ScanController surfaces unavailable folder error while still scanning valid roots', () async {
    final repo = ScanRepository();
    final scanner = FileDiscoveryService(repo);
    final directory = await Directory.systemTemp.createTemp(
      'hialyth-scan-ctrl-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final missing = '${directory.path}/unavailable';
    final valid = '${directory.path}/available';
    await Directory(valid).create();
    await File('$valid/Show - 01.mkv').create();

    final controller = ScanController(scanner);
    addTearDown(AppLog.resetForTests);
    addTearDown(controller.dispose);
    final result = await controller.scan([missing, valid]);

    expect(result.outcome, ScanOutcome.failed);
    expect(result.errors, [missing]);
    await AppLog.flush();
    final event = AppLog.recent.singleWhere(
      (r) => r.event == 'anime.scan.failed',
    );
    expect(event.data?['stage'], 'discovery');
    expect(event.error?['stack'], isNotEmpty);
    expect(event.data.toString(), isNot(contains(missing)));
    expect(result.completed, 2);
    expect(result.total, 2);
    expect(result.attempted, 2);
    expect(result.committed, 1);
    expect(result.failed, 1);
    expect(result.skipped, 0);
    expect(repo.reconciliations, 1);
    expect(repo.grouped!['Show'], ['$valid/Show - 01.mkv']);
  });

  test(
    'cancel during the local commit finishes the commit and reports phases',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'hialyth-scan-commit-',
      );
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/Orbit - 01.mkv').create();
      final repo = _PhaseRepository()
        ..affected = (Anime()
          ..id = 1
          ..title = 'Orbit'
          ..episodePaths = ['${directory.path}/Orbit - 01.mkv'])
        ..reconcileGate = Completer<void>()
        ..reconcileStarted = Completer<void>();
      final cancellation = Completer<void>();
      final scanner = FileDiscoveryService(repo);

      final pending = scanner.scanAndGroupFiles(
        directory.path,
        cancellation: cancellation.future,
      );
      await repo.reconcileStarted!.future;
      cancellation.complete();
      repo.reconcileGate!.complete();
      final result = await pending;

      expect(result.committed, isTrue);
      expect(result.cancelled, isTrue);
      expect(result.enrichmentCancelled, isTrue);
      expect(result.metadataAttempted, 0);
      expect(repo.reconciliations, 1);
    },
  );

  test(
    'cancel after local commit stops enrichment but keeps committed rows',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'hialyth-scan-enrichment-',
      );
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/Orbit - 01.mkv').create();
      final repo = _PhaseRepository()
        ..affected = (Anime()
          ..id = 1
          ..title = 'Orbit'
          ..episodePaths = ['${directory.path}/Orbit - 01.mkv']);
      final lookupStarted = Completer<void>();
      final lookupRelease = Completer<void>();
      final cancellation = Completer<void>();
      final scanner = FileDiscoveryService(
        repo,
        metadataLookup: (title, request) async {
          if (!lookupStarted.isCompleted) lookupStarted.complete();
          await lookupRelease.future;
          return null;
        },
      );

      final pending = scanner.scanAndGroupFiles(
        directory.path,
        cancellation: cancellation.future,
      );
      await lookupStarted.future;
      cancellation.complete();
      lookupRelease.complete();
      final result = await pending;

      expect(result.committed, isTrue);
      expect(result.cancelled, isTrue);
      expect(result.enrichmentCancelled, isTrue);
      expect(result.metadataAttempted, 1);
      expect(result.metadataCompleted, 0);
      expect(result.warnings, isEmpty);
      expect(repo.reconciliations, 1);
    },
  );

  test('cancel does not hide a concurrent folder failure', () async {
    final scanner = _CancelFailureScanner();
    final controller = ScanController(scanner);
    addTearDown(AppLog.resetForTests);
    addTearDown(controller.dispose);

    final pending = controller.scan(['/root']);
    await Future<void>.delayed(Duration.zero);
    controller.cancel();
    scanner.gate.complete();
    final result = await pending;

    expect(result.errors, ['/root']);
    expect(result.cancelled, isTrue);
    expect(result.outcome, ScanOutcome.failed);
    expect(result.attempted, 1);
    expect(result.committed, 0);
    expect(result.failed, 1);
    await AppLog.flush();
    final event = AppLog.recent.singleWhere(
      (record) => record.event == 'anime.scan.failed',
    );
    expect(event.data?['stage'], 'discovery');
    expect(event.data.toString(), isNot(contains('/root')));
  });
}
