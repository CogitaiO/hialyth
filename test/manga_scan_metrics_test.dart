import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_documents.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/manga_scan_metrics.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/data/services/manga_source.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _BlockingMangaSource implements MangaSourceAccess {
  final started = Completer<void>();
  final release = Completer<void>();
  final List<String> scanRoots = [];

  @override
  bool isLocalLocation(String location) => false;

  @override
  Future<MangaDocumentTree?> scanTree(String root) async {
    scanRoots.add(root);
    if (!started.isCompleted) started.complete();
    await release.future;
    return const MangaDocumentTree(name: 'Library', entries: []);
  }

  @override
  Future<Uint8List> readBytes(String location, {required String cacheKey}) =>
      throw UnsupportedError('No file reads in blocking source');

  @override
  Future<String> localPath(String location, {required String cacheKey}) =>
      throw UnsupportedError('No local paths in blocking source');
}

File _write(String path, List<int> bytes) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  return file;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sums stages and counts calls with materialize exclusive', () async {
    MangaScanMetrics? captured;
    await measureMangaScan(() async {
      await measureMangaScanStage(MangaScanStage.listPages, () async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await measureMangaScanStage(MangaScanStage.materialize, () async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
        });
      });
      await measureMangaScanStage(
        MangaScanStage.hash,
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }, onComplete: (metrics) => captured = metrics);
    final metrics = captured!;
    expect(metrics.calls(MangaScanStage.listPages), 1);
    expect(metrics.calls(MangaScanStage.materialize), 1);
    expect(metrics.calls(MangaScanStage.hash), 1);
    expect(metrics.calls(MangaScanStage.reconcile), 0);

    final materialize = metrics.micros(MangaScanStage.materialize);
    final listPages = metrics.micros(MangaScanStage.listPages);
    expect(materialize, greaterThanOrEqualTo(100000));
    expect(listPages, greaterThan(0));
    expect(listPages, lessThan(materialize));
    expect(metrics.stagesMicros, lessThanOrEqualTo(metrics.totalMicros));
    expect(metrics.remainderMicros, metrics.totalMicros - metrics.stagesMicros);

    final summary = metrics.formatSummary();
    expect(summary, startsWith('Manga scan timings: total='));
    expect(summary, contains('scanTree=0.0ms x0'));
    for (final label in [
      'listPages=',
      'hash=',
      'materialize=',
      'reconcile=',
      'resolveDuplicates=',
      'remainder=',
    ]) {
      expect(summary, contains(label));
    }
  });

  test('Android materialize await is measured inside listPages', () async {
    const channel = MethodChannel('hialyth/android_documents');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'materialize') {
            await Future<void>.delayed(const Duration(milliseconds: 80));
            return '/tmp/cache/book.cbr';
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    MangaScanMetrics? captured;
    await measureMangaScan(() async {
      await measureMangaScanStage(MangaScanStage.listPages, () async {
        final path = await AndroidMangaSourceAccess().localPath(
          'content://provider/document/book.cbr',
          cacheKey: 'book',
        );
        expect(path, '/tmp/cache/book.cbr');
      });
    }, onComplete: (metrics) => captured = metrics);

    final metrics = captured!;
    expect(metrics.calls(MangaScanStage.materialize), 1);
    expect(metrics.calls(MangaScanStage.listPages), 1);
    expect(
      metrics.micros(MangaScanStage.materialize),
      greaterThanOrEqualTo(60000),
    );
    expect(
      metrics.micros(MangaScanStage.listPages),
      lessThan(metrics.micros(MangaScanStage.materialize)),
    );
  });

  test('scanner metrics cross the background isolate boundary', () async {
    final temp = Directory.systemTemp.createTempSync('hialyth_scan_metrics_');
    final covers = Directory.systemTemp.createTempSync('hialyth_scan_covers_');
    addTearDown(() {
      temp.deleteSync(recursive: true);
      covers.deleteSync(recursive: true);
    });
    _write('${temp.path}/Series/Ch 1/01.png', [1, 2, 3]);
    _write('${temp.path}/Series/Ch 1/02.png', [3, 2, 1]);
    _write(
      '${temp.path}/Series/Vol 1.cbz',
      buildCbz({
        '01.png': [4, 5, 6],
      }),
    );

    final scanner = MangaScanner(coverCache: MangaCoverCache(covers));
    MangaScanMetrics? captured;
    final result = await measureMangaScan(
      () => scanner.scan(temp.path),
      onComplete: (metrics) => captured = metrics,
    );
    expect(result.mangas, hasLength(1));
    final metrics = captured!;
    expect(metrics.calls(MangaScanStage.scanTree), 1);
    expect(metrics.calls(MangaScanStage.listPages), 1);
    expect(metrics.calls(MangaScanStage.hash), 0);
    expect(metrics.totalMicros, greaterThan(0));
    expect(metrics.remainderMicros, greaterThanOrEqualTo(0));
  });

  test('controller logs one summary per scan operation', () async {
    final rootA = Directory.systemTemp.createTempSync('hialyth_scan_a_');
    final rootB = Directory.systemTemp.createTempSync('hialyth_scan_b_');
    final covers = Directory.systemTemp.createTempSync('hialyth_scan_cov_');
    addTearDown(() {
      rootA.deleteSync(recursive: true);
      rootB.deleteSync(recursive: true);
      covers.deleteSync(recursive: true);
    });
    _write('${rootA.path}/Series A/01.png', [1]);
    _write('${rootB.path}/Series B/01.png', [2]);

    SharedPreferences.setMockInitialValues({
      'manga_folders': [
        MangaRepository.normalizeRoot(rootA.path),
        MangaRepository.normalizeRoot(rootB.path),
      ],
    });
    final preferences = MangaPreferences(await SharedPreferences.getInstance());
    final folders = MangaFoldersNotifier(preferences);
    final controller = MangaScanController(
      repository: MemoryMangaRepository(),
      scanner: MangaScanner(
        coverCache: MangaCoverCache(covers),
        background: false,
      ),
      folders: folders,
      preferences: preferences,
      coverDirectory: covers,
    );
    addTearDown(controller.dispose);

    final messages = <String>[];
    final subscription = talker.stream.listen((data) {
      final message = data.message ?? '';
      if (message.startsWith('Manga scan timings:')) messages.add(message);
    });
    addTearDown(subscription.cancel);

    await controller.rescanRoot(rootA.path);
    await Future<void>.delayed(Duration.zero);
    expect(messages, hasLength(1));
    await controller.rescanAll();
    await Future<void>.delayed(Duration.zero);
    expect(messages, hasLength(2));
    expect(messages.last, contains('reconcile='));
    expect(messages.last, contains('resolveDuplicates='));
    expect(messages.last, contains('remainder='));
  });

  test(
    'MS01 ignores a second scan request while the first is in flight',
    () async {
      final covers = Directory.systemTemp.createTempSync('hialyth_scan_ms01_');
      addTearDown(() => covers.deleteSync(recursive: true));
      const rootA = 'content://hialyth/manga-a';
      SharedPreferences.setMockInitialValues({
        'manga_folders': [MangaRepository.normalizeRoot(rootA)],
      });
      final preferences = MangaPreferences(
        await SharedPreferences.getInstance(),
      );
      final folders = MangaFoldersNotifier(preferences);
      final source = _BlockingMangaSource();
      final controller = MangaScanController(
        repository: MemoryMangaRepository(),
        scanner: MangaScanner(
          coverCache: MangaCoverCache(covers),
          sourceAccessFactory: (_) => source,
          background: false,
        ),
        folders: folders,
        preferences: preferences,
        coverDirectory: covers,
      );
      addTearDown(controller.dispose);

      final first = controller.rescanRoot(rootA);
      await source.started.future;
      expect(source.scanRoots, [rootA]);
      expect(controller.state.running, isTrue);
      expect(controller.state.scanningRoot, rootA);
      expect(controller.state.lastScan, isNull);

      try {
        await controller.rescanRoot(rootA).timeout(const Duration(seconds: 5));
        expect(source.scanRoots, [rootA]);
        expect(controller.state.running, isTrue);
        expect(controller.state.scanningRoot, rootA);
      } finally {
        source.release.complete();
      }
      await first;
      expect(source.scanRoots, [rootA]);
      expect(controller.state.running, isFalse);
      expect(controller.state.scanningRoot, isNull);
      expect(controller.state.lastScan, isNotNull);
      expect(controller.state.error, isNull);
    },
  );
}
