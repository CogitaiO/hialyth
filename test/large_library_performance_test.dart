@Tags(['slow'])
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_duplicates.dart';
import 'package:nekaido_pre/data/services/manga_progress_saver.dart';
import 'package:nekaido_pre/data/services/manga_scan_metrics.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/presentation/manga_reader/manga_reader_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/app_back_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'large_library_fixture.dart';
import 'manga_test_support.dart';

void _metric(String name, Map<String, Object?> values) {
  final parts = values.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join(' ');
  debugPrint('A5_METRIC $name $parts');
}

void _setupView(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _loadFonts() async {
  await (FontLoader('packages/iconsax_flutter/FlutterIconsax')..addFont(
        rootBundle.load('packages/iconsax_flutter/fonts/FlutterIconsax.ttf'),
      ))
      .load();
  for (final font in ['Inter', 'JetBrainsMono']) {
    await (FontLoader(
      font,
    )..addFont(rootBundle.load('assets/fonts/$font-Variable.ttf'))).load();
  }
}

Future<({MangaScanResult result, MangaScanMetrics metrics, int elapsedMicros})>
_measureScan(
  MangaScanner scanner,
  String root, {
  List<Manga>? cachedLibrary,
}) async {
  MangaScanMetrics? captured;
  final stopwatch = Stopwatch()..start();
  final result = await measureMangaScan(
    () => scanner.scan(root, cachedLibrary: cachedLibrary),
    onComplete: (metrics) => captured = metrics,
  );
  stopwatch.stop();
  return (
    result: result,
    metrics: captured!,
    elapsedMicros: stopwatch.elapsedMicroseconds,
  );
}

Future<(ProviderContainer, SharedPreferences)> _mountLibrary(
  WidgetTester tester,
  MemoryMangaRepository repository,
  Directory coverDirectory,
  String rootPath,
) async {
  SharedPreferences.setMockInitialValues({
    'has_seen_vpn_warning': true,
    'manga_folders': [MangaRepository.normalizeRoot(rootPath)],
  });
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      mangaRepoProvider.overrideWithValue(repository),
      mangaCoverDirectoryProvider.overrideWithValue(coverDirectory),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const MangaLibraryScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container, prefs);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  var elapsed = Duration.zero;
  while (!condition()) {
    if (elapsed >= timeout) {
      throw StateError('Timed out waiting for widget condition');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    elapsed += const Duration(milliseconds: 50);
  }
  await tester.pumpAndSettle();
}

int _median(List<int> values) {
  final sorted = [...values]..sort();
  return sorted[sorted.length ~/ 2];
}

class _TrackingMangaRepository extends MemoryMangaRepository {
  int libraryListeners = 0;
  int librarySubscriptions = 0;
  int libraryEvents = 0;
  bool libraryStreamPaused = false;

  @override
  Stream<List<Manga>> watchLibrary() {
    final source = super.watchLibrary();
    return Stream<List<Manga>>.multi((listener) {
      librarySubscriptions++;
      libraryListeners++;
      var active = true;
      late final StreamSubscription<List<Manga>> subscription;
      subscription = source.listen(
        (event) {
          if (!active) return;
          libraryEvents++;
          listener.add(event);
        },
        onError: listener.addError,
        onDone: () {
          if (!active) return;
          active = false;
          libraryStreamPaused = false;
          libraryListeners--;
          listener.close();
        },
      );
      listener.onCancel = () {
        if (!active) return Future<void>.value();
        active = false;
        libraryStreamPaused = false;
        libraryListeners--;
        return subscription.cancel();
      };
      listener.onPause = () {
        libraryStreamPaused = true;
        subscription.pause();
      };
      listener.onResume = () {
        libraryStreamPaused = false;
        subscription.resume();
      };
    });
  }
}

int _countFiles(Directory directory) => directory
    .listSync(recursive: true, followLinks: false)
    .whereType<File>()
    .length;

int _countPages(List<Manga> mangas) => mangas.fold<int>(
  0,
  (total, manga) =>
      total +
      manga.chapters.fold<int>(
        0,
        (chapterTotal, chapter) => chapterTotal + chapter.pages.length,
      ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LargeLibraryFixture fixture;

  setUpAll(() async {
    await initializeIsarCoreForTests();
    await _loadFonts();
    fixture = await LargeLibraryFixture.create();
  });

  tearDownAll(() async {
    await fixture.dispose();
  });

  setUp(MangaProgressSaver.resetSessions);

  test('fixture manifest matches deterministic large-library counts', () async {
    expect(_countFiles(fixture.root), largeLibraryPhysicalFileCount);
    final directory = Directory(fixture.root.path);
    final directoryCount = directory
        .listSync(recursive: true, followLinks: false)
        .whereType<Directory>()
        .length;
    final cover = File('${fixture.root.path}/Series 000/cover.png');
    expect(cover.lengthSync(), 16 * 1024);
    final dimensions = MangaCoverCache.probeDimensionsSync(cover.path);
    expect(dimensions!.width, 300);
    expect(dimensions.height, 450);
    expect(fixture.safTree().entries.length, greaterThan(300));
    _metric('fixture', {
      'titles': largeLibraryTitleCount,
      'files': largeLibraryPhysicalFileCount,
      'pages': largeLibraryPageCount,
      'dirs': directoryCount,
      'saf_entries': fixture.safTree().entries.length,
    });
  });

  test('measure local and SAF-style scan timings', () async {
    final localWarmupCovers = Directory.systemTemp.createTempSync(
      'a5_local_warm_cov_',
    );
    final safWarmupCovers = Directory.systemTemp.createTempSync(
      'a5_saf_warm_cov_',
    );
    final localCovers = Directory.systemTemp.createTempSync('a5_local_cov_');
    final safCovers = Directory.systemTemp.createTempSync('a5_saf_cov_');
    addTearDown(() async {
      await localWarmupCovers.delete(recursive: true);
      await safWarmupCovers.delete(recursive: true);
      await localCovers.delete(recursive: true);
      await safCovers.delete(recursive: true);
    });

    // Warm the VM and page cache before the timed runs.
    final localWarmup = await _measureScan(
      MangaScanner(coverCache: MangaCoverCache(localWarmupCovers)),
      fixture.root.path,
    );
    final safWarmup = await _measureScan(
      MangaScanner(
        coverCache: MangaCoverCache(safWarmupCovers),
        sourceAccessFactory: (_) => fixture.safSource(),
      ),
      fixture.safRoot,
    );
    expect(localWarmup.result.mangas, hasLength(largeLibraryTitleCount));
    expect(safWarmup.result.mangas, hasLength(largeLibraryTitleCount));

    final localScanner = MangaScanner(coverCache: MangaCoverCache(localCovers));
    final localInitial = await _measureScan(localScanner, fixture.root.path);
    final localWarm = await _measureScan(
      localScanner,
      fixture.root.path,
      cachedLibrary: localInitial.result.mangas,
    );

    final safSource = fixture.safSource();
    final safScanner = MangaScanner(
      coverCache: MangaCoverCache(safCovers),
      sourceAccessFactory: (_) => safSource,
    );
    final safInitial = await _measureScan(safScanner, fixture.safRoot);
    final safWarm = await _measureScan(
      safScanner,
      fixture.safRoot,
      cachedLibrary: safInitial.result.mangas,
    );

    for (final entry in [
      ('local_initial', localInitial),
      ('local_warm', localWarm),
      ('saf_initial', safInitial),
      ('saf_warm', safWarm),
    ]) {
      expect(entry.$2.result.mangas, hasLength(largeLibraryTitleCount));
      expect(_countPages(entry.$2.result.mangas), largeLibraryPageCount);
      expect(entry.$2.result.failures, isEmpty);
      expect(entry.$2.result.warnings, isEmpty);
      expect(
        entry.$2.result.mangas.every(
          (manga) =>
              !manga.isDuplicate &&
              manga.chapters.every((chapter) => !chapter.isDuplicate),
        ),
        isTrue,
      );
      _metric('scan_${entry.$1}', {
        'total_ms': (entry.$2.elapsedMicros / 1000).toStringAsFixed(1),
        'metrics': entry.$2.metrics.formatSummary(),
      });
    }
  });

  test(
    'measure reconcile and duplicate resolution write amplification',
    () async {
      final covers = Directory.systemTemp.createTempSync('a5_db_cov_');
      final dbDir = Directory.systemTemp.createTempSync('a5_db_');
      addTearDown(() async {
        await covers.delete(recursive: true);
        await dbDir.delete(recursive: true);
      });
      final scanner = MangaScanner(coverCache: MangaCoverCache(covers));
      final firstScan = await _measureScan(scanner, fixture.root.path);
      final secondScan = await _measureScan(
        scanner,
        fixture.root.path,
        cachedLibrary: firstScan.result.mangas,
      );

      final isar = await Isar.open(
        [MangaSchema],
        name: 'manga',
        directory: dbDir.path,
        inspector: false,
      );
      addTearDown(() async {
        await isar.close(deleteFromDisk: true);
      });
      final repository = MangaRepository(isar);

      Future<({int elapsedMicros, int libraryEvents})> timed(
        Future<void> Function() action,
      ) async {
        var events = 0;
        final counted = repository.watchLibrary().skip(1).listen((_) {
          events++;
        });
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final sw = Stopwatch()..start();
        await action();
        sw.stop();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await counted.cancel();
        return (elapsedMicros: sw.elapsedMicroseconds, libraryEvents: events);
      }

      final firstReconcile = await timed(
        () => repository.reconcileScan(
          fixture.root.path,
          firstScan.result.mangas,
        ),
      );
      final firstResolve = await timed(
        () => repository.resolveLibraryDuplicates(const MangaScanOptions()),
      );
      final secondReconcile = await timed(
        () => repository.reconcileScan(
          fixture.root.path,
          secondScan.result.mangas,
        ),
      );
      final secondResolve = await timed(
        () => repository.resolveLibraryDuplicates(const MangaScanOptions()),
      );
      final stored = await repository.getAllMangas();
      expect(stored, hasLength(largeLibraryTitleCount));
      expect(_countPages(stored), largeLibraryPageCount);
      _metric('reconcile_initial', {
        'ms': (firstReconcile.elapsedMicros / 1000).toStringAsFixed(1),
        'watch_events': firstReconcile.libraryEvents,
      });
      _metric('resolve_initial', {
        'ms': (firstResolve.elapsedMicros / 1000).toStringAsFixed(1),
        'watch_events': firstResolve.libraryEvents,
      });
      _metric('reconcile_unchanged', {
        'ms': (secondReconcile.elapsedMicros / 1000).toStringAsFixed(1),
        'watch_events': secondReconcile.libraryEvents,
      });
      _metric('resolve_unchanged', {
        'ms': (secondResolve.elapsedMicros / 1000).toStringAsFixed(1),
        'watch_events': secondResolve.libraryEvents,
      });
    },
  );

  testWidgets('measure manga grid text layout and cover probing', (
    tester,
  ) async {
    _setupView(tester);
    final repository = MemoryMangaRepository();
    await repository.reconcileScan(
      fixture.root.path,
      fixture.syntheticMangas(),
    );
    final coverDir = Directory.systemTemp.createTempSync('a5_grid_cov_');
    addTearDown(() => coverDir.delete(recursive: true));

    final initialDurations = <int>[];
    for (var run = -1; run < 3; run++) {
      SharedPreferences.setMockInitialValues({
        'has_seen_vpn_warning': true,
        'manga_folders': [MangaRepository.normalizeRoot(fixture.root.path)],
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          mangaRepoProvider.overrideWithValue(repository),
          mangaCoverDirectoryProvider.overrideWithValue(coverDir),
        ],
      );
      final sw = Stopwatch()..start();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MangaLibraryScreen(),
          ),
        ),
      );
      sw.stop();
      if (run >= 0) initialDurations.add(sw.elapsedMicroseconds);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
    }

    SharedPreferences.setMockInitialValues({
      'has_seen_vpn_warning': true,
      'manga_folders': [MangaRepository.normalizeRoot(fixture.root.path)],
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        mangaRepoProvider.overrideWithValue(repository),
        mangaCoverDirectoryProvider.overrideWithValue(coverDir),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MangaLibraryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rebuildDurations = <int>[];
    final firstId = repository.mangasForTest.first.id;
    for (var turn = 0; turn < 3; turn++) {
      await repository.saveProgress(firstId, 0, turn);
      await tester.pump();
    }
    for (var turn = 0; turn < 7; turn++) {
      await repository.saveProgress(firstId, 0, 3 + turn);
      final sw = Stopwatch()..start();
      await tester.pump();
      sw.stop();
      rebuildDurations.add(sw.elapsedMicroseconds);
    }

    final resolveDurations = <int>[];
    final probeDurations = <int>[];
    final coverMangas = fixture.syntheticMangas();
    final warmStates = [
      for (final manga in coverMangas) MangaCoverCache.resolveState(manga),
    ];
    for (final state in warmStates) {
      if (state.isLoading) MangaCoverCache.probeDimensionsSync(state.path!);
    }
    for (var run = 0; run < 3; run++) {
      final resolveSw = Stopwatch()..start();
      final coverStates = [
        for (final manga in coverMangas) MangaCoverCache.resolveState(manga),
      ];
      resolveSw.stop();
      resolveDurations.add(resolveSw.elapsedMicroseconds);
      final probeSw = Stopwatch()..start();
      for (final state in coverStates) {
        if (state.isLoading) {
          MangaCoverCache.probeDimensionsSync(state.path!);
        }
      }
      probeSw.stop();
      probeDurations.add(probeSw.elapsedMicroseconds);
    }
    expect(tester.takeException(), isNull);

    _metric('grid', {
      'initial_median_us': _median(initialDurations),
      'initial_runs_us': initialDurations.join(','),
      'rebuild_median_us': _median(rebuildDurations),
      'rebuild_runs_us': rebuildDurations.join(','),
      'cover_resolve_300_median_us': _median(resolveDurations),
      'cover_resolve_300_runs_us': resolveDurations.join(','),
      'cover_sync_probe_300_median_us': _median(probeDurations),
      'cover_sync_probe_300_runs_us': probeDurations.join(','),
    });
  });

  testWidgets('measure watchLibrary rebuilds during reader page turns', (
    tester,
  ) async {
    _setupView(tester);
    final repository = _TrackingMangaRepository();
    await repository.reconcileScan(
      fixture.root.path,
      fixture.syntheticMangas(),
    );
    final coverDir = Directory.systemTemp.createTempSync('a5_reader_cov_');
    addTearDown(() => coverDir.delete(recursive: true));
    final mounted = await _mountLibrary(
      tester,
      repository,
      coverDir,
      fixture.root.path,
    );
    final container = mounted.$1;
    addTearDown(container.dispose);
    final initialListeners = repository.libraryListeners;

    await tester.tap(find.text('Series 000'));
    await _pumpUntil(
      tester,
      () =>
          find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
          find.text('1 / 12').evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    final listenersWhileReading = repository.libraryListeners;
    final subscriptionsWhileReading = repository.librarySubscriptions;
    final pausedWhileReading = repository.libraryStreamPaused;
    repository.libraryEvents = 0;

    final sw = Stopwatch()..start();
    for (var turn = 0; turn < 6; turn++) {
      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
    }
    sw.stop();
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    final eventsWhileReading = repository.libraryEvents;
    expect(find.text('7 / 12'), findsOneWidget);
    final manga = repository.mangasForTest.first;
    expect((await repository.getProgress(manga.id))!.page, 6);

    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => find.text('Continue: Ch. 1 · p. 7').evaluate().isNotEmpty,
    );
    final listenersAfterReturn = repository.libraryListeners;
    _metric('reader_page_turns', {
      'turns': 6,
      'elapsed_ms': (sw.elapsedMicroseconds / 1000).toStringAsFixed(1),
      'library_events': eventsWhileReading,
      'initial_listeners': initialListeners,
      'library_listeners_while_reading': listenersWhileReading,
      'library_stream_paused_while_reading': pausedWhileReading,
      'library_subscriptions_while_reading': subscriptionsWhileReading,
      'library_listeners_after_return': listenersAfterReturn,
    });
  });
}
