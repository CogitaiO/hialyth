@Tags(['slow'])
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_progress_saver.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/presentation/manga_reader/manga_reader_screen.dart';
import 'package:nekaido_pre/presentation/manga_reader/reader_behavior.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';
import 'manga_navigation.dart';

File _write(String path, [List<int>? bytes]) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes ?? testPngBytes);
  return file;
}

Future<void> _seedFolder(
  WidgetTester tester,
  MemoryMangaRepository repository,
  Directory coverDir,
  Directory root,
) async {
  await tester.runAsync(() async {
    final scanner = MangaScanner(coverCache: MangaCoverCache(coverDir));
    final result = await scanner.scan(root.path);
    await repository.reconcileScan(root.path, result.mangas);
  });
}

Directory _makeSeriesLibrary() {
  final root = Directory.systemTemp.createTempSync('hialyth_manga_ui_');
  _write('${root.path}/Series/cover.png');
  _write('${root.path}/Series/Ch 1/01.png');
  _write('${root.path}/Series/Ch 1/02.png');
  _write(
    '${root.path}/Series/Ch 2.cbz',
    buildCbz({'02.png': testPngBytes, '01.png': testPngBytes}),
  );
  _write('${root.path}/Series/Ch 3.cbr', buildRar4({'01.png': testPngBytes}));
  return root;
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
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

Future<void> _tapMangaRescan(WidgetTester tester) async {
  await openMangaFolders(tester);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('manga-rescan')));
  await tester.pump();
}

Future<({ProviderContainer container, SharedPreferences prefs})> _mountManga(
  WidgetTester tester,
  MemoryMangaRepository repository,
  Directory coverDir, {
  Map<String, Object> prefValues = const {},
  Size size = const Size(390, 800),
  double textScale = 1.0,
  bool disableAnimations = false,
  MangaFolderPicker? picker,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({
    'has_seen_vpn_warning': true,
    ...prefValues,
  });
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      mangaRepoProvider.overrideWithValue(repository),
      mangaCoverDirectoryProvider.overrideWithValue(coverDir),
      if (picker != null) mangaFolderPickerProvider.overrideWithValue(picker),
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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
        home: const MangaLibraryScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container: container, prefs: prefs);
}

class _FlakyCompleteRepository extends MemoryMangaRepository {
  Object? completeError;

  @override
  Future<MangaProgress?> completeManga(Id id) async {
    final error = completeError;
    if (error != null) throw error;
    return super.completeManga(id);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await (FontLoader('packages/iconsax_flutter/FlutterIconsax')..addFont(
          rootBundle.load('packages/iconsax_flutter/fonts/FlutterIconsax.ttf'),
        ))
        .load();
    for (final font in ['Inter', 'JetBrainsMono']) {
      await (FontLoader(
        font,
      )..addFont(rootBundle.load('assets/fonts/$font-Variable.ttf'))).load();
    }
  });

  setUp(MangaProgressSaver.resetSessions);

  testWidgets('folder actions scroll in short landscape with large text', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() => temp.delete(recursive: true));
    await _mountManga(
      tester,
      MemoryMangaRepository(),
      temp,
      size: const Size(640, 320),
      textScale: 2,
    );
    await openMangaFolders(tester);
    await tester.pumpAndSettle();
    final rescan = find.byKey(const ValueKey('manga-rescan'));
    await tester.ensureVisible(rescan);
    await tester.pumpAndSettle();
    expect(rescan.hitTestable(), findsOneWidget);
    expect(tester.widget<OutlinedButton>(rescan).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty state offers Add manga folder with 48 dp targets', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() => temp.delete(recursive: true));
    final repository = MemoryMangaRepository();
    await _mountManga(tester, repository, temp);

    expect(find.text('Your manga library is empty'), findsOneWidget);
    expect(find.text('Add manga folder'), findsOneWidget);
    final emptyAdd = find.byKey(const ValueKey('manga-empty-add-folder'));
    expect(emptyAdd, findsOneWidget);
    expect(tester.getSize(emptyAdd).height, greaterThanOrEqualTo(48));
    for (final key in const [
      'library-menu-button',
      'manga-view-toggle',
      'manga-toolbar-add-folder',
    ]) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
      expect(size.width, greaterThanOrEqualTo(48), reason: key);
    }

    final semantics = tester.ensureSemantics();
    try {
      expect(find.bySemanticsLabel(RegExp('Add manga folder')), findsWidgets);
    } finally {
      semantics.dispose();
    }

    await openMangaFolders(tester);
    await tester.pumpAndSettle();
    for (final key in const ['manga-add-folder', 'manga-rescan']) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
    }
  });

  testWidgets(
    'add folder scans, opens reader, saves progress and restores it with mode',
    (tester) async {
      final root = _makeSeriesLibrary();
      final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      final repository = MemoryMangaRepository();
      final mounted = await _mountManga(
        tester,
        repository,
        coverDir,
        picker: () async => root.path,
      );

      await tester.tap(find.byKey(const ValueKey('manga-empty-add-folder')));
      await _pumpUntil(tester, () => find.text('Series').evaluate().isNotEmpty);
      expect(find.text('Not started'), findsOneWidget);
      expect(mounted.prefs.getStringList('manga_folders'), [
        MangaRepository.normalizeRoot(root.path),
      ]);
      expect(repository.getAllMangas(), completion(hasLength(1)));

      final semantics = tester.ensureSemantics();
      expect(
        find.bySemanticsLabel(RegExp(r'Series\. Not started')),
        findsWidgets,
      );
      semantics.dispose();

      // Let the "folder added" SnackBar expire so it does not cover the
      // reader's bottom controls after navigation.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await startReading(tester);
      await _pumpUntil(
        tester,
        () => find.byType(MangaReaderScreen).evaluate().isNotEmpty,
      );
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);

      await returnToLibrary(tester);
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('Ch. 1 · p. 2').evaluate().isNotEmpty,
      );
      final manga = repository.mangasForTest.single;
      expect(
        mounted.prefs.getString('manga_progress_${manga.id}'),
        contains('"chapterKey":"folder:Series/Ch 1"'),
      );
      expect(
        await repository.getProgress(manga.id),
        const MangaProgress(
          chapterKey: 'folder:Series/Ch 1',
          chapter: 0,
          page: 1,
        ),
      );

      // The separate resume button opens the saved page directly.
      final resume = find.byKey(ValueKey('manga-resume-${manga.id}'));
      expect(find.text('Continue reading'), findsOneWidget);
      await tester.tap(
        find.descendant(of: resume, matching: find.text('Ch. 1 · p. 2')),
      );
      await _pumpUntil(
        tester,
        () => find.byType(MangaReaderScreen).evaluate().isNotEmpty,
      );
      expect(find.text('2 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Reading mode'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(PopupMenuItem<ReadingMode>, 'Left to right'),
      );
      await tester.pumpAndSettle();
      expect(mounted.prefs.getString('manga_reader_mode'), 'pagedLtr');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(resume, findsOneWidget);
      await tapMangaAction(tester, 'manga-filter-chip-1');
      expect(resume, findsNothing);
      expect(find.text('Series'), findsOneWidget);
      await tapMangaAction(tester, 'manga-filter-chip-2');
      expect(find.text('Series'), findsNothing);
      await tester.drag(
        find.byKey(const ValueKey('manga-filter-strip')),
        const Offset(400, 0),
      );
      await tester.pumpAndSettle();
      await tapMangaAction(tester, 'manga-filter-chip-0');
      expect(resume, findsOneWidget);
      await startReading(tester);
      await _pumpUntil(
        tester,
        () => find.byType(MangaReaderScreen).evaluate().isNotEmpty,
      );
      final reader = tester.widget<MangaReaderScreen>(
        find.byType(MangaReaderScreen),
      );
      expect(reader.initialMode, ReadingMode.pagedLtr);
      expect(reader.initialPage, 1);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(mounted.prefs.containsKey('pref_color'), isFalse);
    },
  );

  testWidgets('scan error is shown and the folder is not stored', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() => temp.delete(recursive: true));
    final repository = MemoryMangaRepository();
    final missing = '${temp.path}/missing-folder';
    final mounted = await _mountManga(
      tester,
      repository,
      temp,
      picker: () async => missing,
    );

    await tester.tap(find.byKey(const ValueKey('manga-empty-add-folder')));
    await _pumpUntil(
      tester,
      () => find
          .text('Folder temporarily unavailable. Try again later.')
          .evaluate()
          .isNotEmpty,
    );
    expect(find.textContaining(temp.path), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    expect(
      mounted.prefs.getStringList('manga_folders'),
      anyOf(isNull, isEmpty),
    );
    expect(await repository.getAllMangas(), isEmpty);
  });

  testWidgets('an empty folder is stored and explains that nothing was found', (
    tester,
  ) async {
    final emptyFolder = Directory.systemTemp.createTempSync('hialyth_empty_');
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await emptyFolder.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    final repository = MemoryMangaRepository();
    final mounted = await _mountManga(
      tester,
      repository,
      coverDir,
      picker: () async => emptyFolder.path,
    );
    await tester.tap(find.byKey(const ValueKey('manga-empty-add-folder')));
    await _pumpUntil(
      tester,
      () => find.text('No manga found in this folder').evaluate().isNotEmpty,
    );
    expect(mounted.prefs.getStringList('manga_folders'), [
      MangaRepository.normalizeRoot(emptyFolder.path),
    ]);
  });

  testWidgets('chapter sheet opens image, CBZ and CBR chapters', (
    tester,
  ) async {
    final root = _makeSeriesLibrary();
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await root.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    final repository = MemoryMangaRepository();
    await _seedFolder(tester, repository, coverDir, root);
    await _mountManga(
      tester,
      repository,
      coverDir,
      prefValues: {
        'manga_folders': [MangaRepository.normalizeRoot(root.path)],
      },
    );

    final manga = repository.mangasForTest.single;
    expect(find.text('Series'), findsWidgets);
    final chapterButton = find.byKey(const ValueKey('manga-details-chapters'));
    await openMangaDetails(tester, title: manga.title);
    expect(tester.getSize(chapterButton).width, greaterThanOrEqualTo(48));
    await tester.tap(chapterButton);
    await tester.pumpAndSettle();
    expect(find.text('Chapters'), findsOneWidget);
    expect(find.text('Ch 1'), findsOneWidget);
    expect(find.text('Ch 2'), findsOneWidget);
    expect(find.text('Ch 3'), findsOneWidget);

    await tester.tap(find.text('Ch 2'));
    await _pumpUntil(
      tester,
      () =>
          find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
          find.byType(Image).evaluate().isNotEmpty,
    );
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('Page failed to load'), findsNothing);
    await returnToLibrary(tester);
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => find.text('Ch. 2 · p. 1').evaluate().isNotEmpty,
    );

    await openMangaDetails(tester, title: manga.title);
    await tester.tap(chapterButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ch 3'));
    await _pumpUntil(
      tester,
      () =>
          find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
          find.byType(Image).evaluate().isNotEmpty,
    );
    expect(find.text('1 / 1'), findsOneWidget);
    expect(find.text('Page failed to load'), findsNothing);
  });

  testWidgets('remove folder asks for confirmation and clears its manga', (
    tester,
  ) async {
    final root = _makeSeriesLibrary();
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await root.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    final repository = MemoryMangaRepository();
    await _seedFolder(tester, repository, coverDir, root);
    final mounted = await _mountManga(
      tester,
      repository,
      coverDir,
      prefValues: {
        'manga_folders': [MangaRepository.normalizeRoot(root.path)],
      },
    );

    await openMangaFolders(tester);
    await tester.pumpAndSettle();
    expect(find.text('Manga folders'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove folder'));
    await tester.pumpAndSettle();
    expect(find.text('Remove manga folder?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();

    expect(await repository.getAllMangas(), isEmpty);
    expect(mounted.prefs.getStringList('manga_folders'), isEmpty);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Your manga library is empty'), findsOneWidget);
  });

  testWidgets(
    'rescan adds new titles, keeps progress and shows skipped failure',
    (tester) async {
      final root = _makeSeriesLibrary();
      _write('${root.path}/Series/broken.cbr', [1, 2, 3, 4]);
      final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      final repository = MemoryMangaRepository();
      await _seedFolder(tester, repository, coverDir, root);
      final manga = repository.mangasForTest.single;
      await repository.saveProgress(manga.id, 0, 1);
      await _mountManga(
        tester,
        repository,
        coverDir,
        prefValues: {
          'manga_folders': [MangaRepository.normalizeRoot(root.path)],
        },
      );
      expect(find.text('Ch. 1 · p. 2'), findsWidgets);

      _write('${root.path}/Second/Ch 1/01.png');
      await _tapMangaRescan(tester);
      await _pumpUntil(
        tester,
        () =>
            find.text('Second').evaluate().isNotEmpty &&
            find.text('Skipped: broken.cbr').evaluate().isNotEmpty,
      );
      expect(find.text('Series'), findsWidgets);
      expect(find.text('Ch. 1 · p. 2'), findsWidgets);
      expect(
        find.text('Scan incomplete. Imported titles are kept.'),
        findsOneWidget,
      );
      expect(find.textContaining('Unable to scan'), findsNothing);
      expect(find.textContaining(root.path), findsNothing);
      expect(find.textContaining('warning during scan'), findsNothing);
    },
  );

  for (final size in const [Size(320, 640), Size(390, 800), Size(800, 360)]) {
    testWidgets(
      'manga library lays out cards at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        final root = _makeSeriesLibrary();
        final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
        addTearDown(() async {
          await root.delete(recursive: true);
          await coverDir.delete(recursive: true);
        });
        final repository = MemoryMangaRepository();
        await _seedFolder(tester, repository, coverDir, root);
        await _mountManga(
          tester,
          repository,
          coverDir,
          size: size,
          prefValues: {
            'manga_folders': [MangaRepository.normalizeRoot(root.path)],
          },
        );
        expect(find.text('Series'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('manga library grid and list survive 320x640 at text scale 2.0', (
    tester,
  ) async {
    final root = _makeSeriesLibrary();
    _write('${root.path}/Series/Ch 1/10.png');
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await root.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    final repository = MemoryMangaRepository();
    await _seedFolder(tester, repository, coverDir, root);
    await _mountManga(
      tester,
      repository,
      coverDir,
      size: const Size(320, 640),
      textScale: 2.0,
      prefValues: {
        'manga_folders': [MangaRepository.normalizeRoot(root.path)],
      },
    );
    expect(find.text('Series'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('List view'));
    await tester.pumpAndSettle();
    expect(find.text('Series'), findsWidgets);
    final manga = repository.mangasForTest.single;
    expect(
      tester
          .getSize(find.byKey(ValueKey('manga-list-card-${manga.id}')))
          .height,
      greaterThanOrEqualTo(48),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion library interactions remain functional', (
    tester,
  ) async {
    final root = _makeSeriesLibrary();
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await root.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    final repository = MemoryMangaRepository();
    await _seedFolder(tester, repository, coverDir, root);
    await _mountManga(
      tester,
      repository,
      coverDir,
      disableAnimations: true,
      prefValues: {
        'manga_folders': [MangaRepository.normalizeRoot(root.path)],
      },
    );
    await tester.tap(find.byTooltip('List view'));
    await tester.pumpAndSettle();
    expect(find.text('Series'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reader uses intrinsic proportions for wide, portrait and long pages',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('hialyth_geometry_');
      final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      _write(
        '${root.path}/Series/Ch 1/01_wide.png',
        buildPng(width: 120, height: 40),
      );
      _write(
        '${root.path}/Series/Ch 1/02_portrait.png',
        buildPng(width: 40, height: 120),
      );
      _write(
        '${root.path}/Series/Ch 1/03_long.png',
        buildPng(width: 10, height: 100),
      );
      final repository = MemoryMangaRepository();
      await _seedFolder(tester, repository, coverDir, root);
      await _mountManga(
        tester,
        repository,
        coverDir,
        prefValues: {
          'manga_folders': [MangaRepository.normalizeRoot(root.path)],
        },
      );

      await startReading(tester);
      await _pumpUntil(
        tester,
        () => find.byType(MangaReaderScreen).evaluate().isNotEmpty,
      );
      MangaReaderScreen reader() =>
          tester.widget<MangaReaderScreen>(find.byType(MangaReaderScreen));

      await _pumpUntil(tester, () {
        final pages = reader().pages;
        return pages.length == 3 && (pages[0].aspectRatio - 3).abs() < .001;
      });
      expect(reader().pages[0].aspectRatio, closeTo(3, .001));

      await tester.tap(find.byTooltip('Next page'));
      await _pumpUntil(tester, () {
        final pages = reader().pages;
        return (pages[1].aspectRatio - (40 / 120)).abs() < .001;
      });
      expect(reader().pages[1].aspectRatio, closeTo(40 / 120, .001));

      await tester.tap(find.byTooltip('Next page'));
      await _pumpUntil(tester, () {
        final pages = reader().pages;
        return (pages[2].aspectRatio - .1).abs() < .001;
      });
      expect(reader().pages[2].aspectRatio, closeTo(.1, .001));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('next chapter from chapter end becomes the saved continuation', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('hialyth_next_');
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await root.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    _write('${root.path}/Series/Ch 1/01.png');
    _write('${root.path}/Series/Ch 1/02.png');
    _write('${root.path}/Series/Ch 2/01.png');
    _write('${root.path}/Series/Ch 2/02.png');
    _write('${root.path}/Series/Ch 2/03.png');
    _write('${root.path}/Series/Ch 3/01.png');
    final repository = MemoryMangaRepository();
    await _seedFolder(tester, repository, coverDir, root);
    final folders = [MangaRepository.normalizeRoot(root.path)];
    final mounted = await _mountManga(
      tester,
      repository,
      coverDir,
      prefValues: {'manga_folders': folders},
    );
    final manga = repository.mangasForTest.single;

    await startReading(tester);
    await _pumpUntil(
      tester,
      () => find.byType(MangaReaderScreen).evaluate().isNotEmpty,
    );
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('Next chapter'), findsOneWidget);
    await tester.tap(find.text('Next chapter'));
    await _pumpUntil(tester, () => find.text('1 / 3').evaluate().isNotEmpty);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.byType(MangaReaderScreen), findsOneWidget);

    await returnToLibrary(tester);
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => find.text('Ch. 2 · p. 1').evaluate().isNotEmpty,
    );
    final progress = await repository.getProgress(manga.id);
    expect(progress!.chapterKey, 'folder:Series/Ch 2');
    expect(progress.chapter, 1);
    expect(progress.page, 0);
    final progressRaw = mounted.prefs.getString('manga_progress_${manga.id}');

    // Simulate a restart with the same repository and persisted preferences.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _mountManga(
      tester,
      repository,
      coverDir,
      prefValues: {
        'manga_folders': folders,
        'manga_progress_${manga.id}': progressRaw!,
      },
    );
    await _pumpUntil(
      tester,
      () => find.text('Ch. 2 · p. 1').evaluate().isNotEmpty,
    );
    await startReading(tester);
    await _pumpUntil(
      tester,
      () =>
          find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
          find.text('1 / 3').evaluate().isNotEmpty,
    );
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('failed next chapter does not overwrite the saved position', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('hialyth_next_fail_');
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await root.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    _write('${root.path}/Series/Ch 1/01.png');
    _write('${root.path}/Series/Ch 1/02.png');
    final nextPage = _write('${root.path}/Series/Ch 2/01.png');
    final repository = MemoryMangaRepository();
    await _seedFolder(tester, repository, coverDir, root);
    final folders = [MangaRepository.normalizeRoot(root.path)];
    await _mountManga(
      tester,
      repository,
      coverDir,
      prefValues: {'manga_folders': folders},
    );
    final manga = repository.mangasForTest.single;

    await startReading(tester);
    await _pumpUntil(
      tester,
      () =>
          find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
          find.text('1 / 2').evaluate().isNotEmpty,
    );
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.runAsync(() async => nextPage.deleteSync());
    await tester.tap(find.text('Next chapter'));
    await _pumpUntil(
      tester,
      () => find.text('Page failed to load').evaluate().isNotEmpty,
    );
    expect(find.text('2 / 2'), findsOneWidget);
    await returnToLibrary(tester);
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => find.text('Ch. 1 · p. 2').evaluate().isNotEmpty,
    );
    final progress = await repository.getProgress(manga.id);
    expect(progress!.chapterKey, 'folder:Series/Ch 1');
    expect(progress.page, 1);
  });

  testWidgets('RAR volume chapters open and continue to the next chapter', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('hialyth_rar_series_');
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await root.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    final series = Directory('${root.path}/Vagabond')..createSync();
    _write(
      '${series.path}/Volume 01.rar',
      buildRar4({
        'Volume 01/001.png': testPngBytes,
        'Volume 01/002.png': testPngBytes,
      }),
    );
    _write(
      '${series.path}/Volume 03.rar',
      buildRar4({
        'Volume 03/Chapter 022/01.png': testPngBytes,
        'Volume 03/Chapter 022/02.png': testPngBytes,
        'Volume 03/Chapter 023/01.png': testPngBytes,
        'Volume 03/Chapter 023/02.png': testPngBytes,
      }),
    );
    final repository = MemoryMangaRepository();
    await _seedFolder(tester, repository, coverDir, series);
    final folders = [MangaRepository.normalizeRoot(series.path)];
    await _mountManga(
      tester,
      repository,
      coverDir,
      prefValues: {'manga_folders': folders},
    );
    final manga = repository.mangasForTest.single;
    expect(manga.title, 'Vagabond');
    expect(manga.chapters.map((chapter) => chapter.title), [
      'Volume 01',
      'Chapter 022',
      'Chapter 023',
    ]);
    expect(find.text('Vagabond'), findsOneWidget);

    await openMangaDetails(tester, title: manga.title);
    await tapMangaAction(tester, 'manga-details-chapters');
    await tester.pumpAndSettle();
    expect(find.text('Volume 01'), findsOneWidget);
    expect(find.text('Chapter 022'), findsOneWidget);
    expect(find.text('Chapter 023'), findsOneWidget);
    await tester.tap(find.text('Chapter 022'));
    await _pumpUntil(
      tester,
      () =>
          find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
          find.text('1 / 2').evaluate().isNotEmpty,
    );
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.tap(find.text('Next chapter'));
    await _pumpUntil(tester, () => find.text('1 / 2').evaluate().isNotEmpty);
    expect(find.text('1 / 2'), findsOneWidget);
    await returnToLibrary(tester);
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => find.text('Ch. 3 · p. 1').evaluate().isNotEmpty,
    );
    final progress = await repository.getProgress(manga.id);
    expect(progress!.chapterKey, 'archive:Volume 03.rar#Volume 03/Chapter 023');
    expect(progress.chapter, 2);
    expect(progress.page, 0);
  });

  testWidgets('finishing the last chapter persists the completed status', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('hialyth_finish_');
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await root.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    _write('${root.path}/Series/Ch 1/01.png');
    final repository = MemoryMangaRepository();
    await _seedFolder(tester, repository, coverDir, root);
    final folders = [MangaRepository.normalizeRoot(root.path)];
    final mounted = await _mountManga(
      tester,
      repository,
      coverDir,
      prefValues: {'manga_folders': folders},
    );
    final manga = repository.mangasForTest.single;

    await startReading(tester);
    await _pumpUntil(
      tester,
      () =>
          find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
          find.text('1 / 1').evaluate().isNotEmpty,
    );
    expect(find.text('Finish'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await _pumpUntil(tester, () => manga.completed);
    expect(manga.completed, isTrue);
    expect(manga.completedAt, isNotNull);
    final raw = mounted.prefs.getString('manga_progress_${manga.id}');
    expect(raw, contains('"completed":true'));

    await returnToLibrary(tester);
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => find.text('Completed').evaluate().isNotEmpty,
    );
    expect(
      tester
          .widget<Text>(find.byKey(ValueKey('manga-grid-progress-${manga.id}')))
          .data,
      'Completed',
    );
    expect(find.text('Continue reading'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await _mountManga(
      tester,
      repository,
      coverDir,
      prefValues: {
        'manga_folders': folders,
        'manga_progress_${manga.id}': raw!,
      },
    );
    await _pumpUntil(
      tester,
      () => find.text('Completed').evaluate().isNotEmpty,
    );
    expect(
      tester
          .widget<Text>(find.byKey(ValueKey('manga-grid-progress-${manga.id}')))
          .data,
      'Completed',
    );
    await startReading(tester);
    await _pumpUntil(
      tester,
      () =>
          find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
          find.byKey(const ValueKey('reader-completed')).evaluate().isNotEmpty,
    );
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('reader-completed')),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'unresolved progress explains the problem and allows choosing a chapter',
    (tester) async {
      final root = _makeSeriesLibrary();
      final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      final repository = MemoryMangaRepository();
      await _seedFolder(tester, repository, coverDir, root);
      final manga = repository.mangasForTest.single;
      manga
        ..currentChapterKey = 'folder:Series/Missing'
        ..currentPage = 3
        ..lastReadAt = DateTime(2026, 1, 1);
      await _mountManga(
        tester,
        repository,
        coverDir,
        prefValues: {
          'manga_folders': [MangaRepository.normalizeRoot(root.path)],
        },
      );

      expect(find.text('Position unavailable'), findsOneWidget);
      await startReading(tester);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('saved chapter is no longer available'),
        findsOneWidget,
      );
      expect(find.text('Ch 1'), findsOneWidget);
      expect(find.text('Ch 2'), findsOneWidget);
      await tester.tap(find.text('Ch 1'));
      await _pumpUntil(
        tester,
        () =>
            find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
            find.text('1 / 2').evaluate().isNotEmpty,
      );
      expect(find.text('1 / 2'), findsOneWidget);
      await returnToLibrary(tester);
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('Ch. 1 · p. 1').evaluate().isNotEmpty,
      );
      expect(manga.currentChapterKey, 'folder:Series/Ch 1');
    },
  );

  testWidgets(
    'legacy indexed prefs progress migrates to a stable chapter key',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('hialyth_legacy_prefs_');
      final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      _write('${root.path}/Series/Ch 1/01.png');
      _write('${root.path}/Series/Ch 1/02.png');
      final repository = MemoryMangaRepository();
      await _seedFolder(tester, repository, coverDir, root);
      final manga = repository.mangasForTest.single;
      final mounted = await _mountManga(
        tester,
        repository,
        coverDir,
        prefValues: {
          'manga_folders': [MangaRepository.normalizeRoot(root.path)],
          'manga_progress_${manga.id}': '0:1',
        },
      );

      await startReading(tester);
      await _pumpUntil(
        tester,
        () =>
            find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
            find.text('2 / 2').evaluate().isNotEmpty,
      );
      expect(find.text('2 / 2'), findsOneWidget);
      await returnToLibrary(tester);
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('Ch. 1 · p. 2').evaluate().isNotEmpty,
      );
      expect(
        mounted.prefs.getString('manga_progress_${manga.id}'),
        contains('"chapterKey":"folder:Series/Ch 1"'),
      );
      expect((await repository.getProgress(manga.id))!.page, 1);
    },
  );

  testWidgets(
    'corrupt saved progress is quarantined without an implicit overwrite',
    (tester) async {
      final root = _makeSeriesLibrary();
      final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      final repository = MemoryMangaRepository();
      await _seedFolder(tester, repository, coverDir, root);
      final manga = repository.mangasForTest.single;
      const corrupt = '{broken-progress';
      final mounted = await _mountManga(
        tester,
        repository,
        coverDir,
        prefValues: {
          'manga_folders': [MangaRepository.normalizeRoot(root.path)],
          'manga_progress_${manga.id}': corrupt,
        },
      );

      await startReading(tester);
      await _pumpUntil(
        tester,
        () =>
            find.text('Saved position could not be read').evaluate().isNotEmpty,
      );
      expect(find.textContaining('preserved in quarantine'), findsOneWidget);
      expect(mounted.prefs.getString('manga_progress_${manga.id}'), corrupt);
      expect(
        mounted.prefs.getString('manga_quarantine_manga_progress_${manga.id}'),
        corrupt,
      );
    },
  );

  testWidgets(
    'damaged archive keeps library/progress and retries after repair',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('hialyth_bad_archive_');
      final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      final archive = File('${root.path}/Series/Ch 1.cbz')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(
          buildCbz({'01.png': testPngBytes, '02.png': testPngBytes}),
        );
      final repository = MemoryMangaRepository();
      await _seedFolder(tester, repository, coverDir, root);
      final manga = repository.mangasForTest.single;
      final folders = [MangaRepository.normalizeRoot(root.path)];
      await _mountManga(
        tester,
        repository,
        coverDir,
        prefValues: {'manga_folders': folders},
      );
      await repository.saveProgressByKey(
        manga.id,
        'archive:Series/Ch 1.cbz',
        1,
      );
      await startReading(tester);
      await _pumpUntil(
        tester,
        () => find.byType(MangaReaderScreen).evaluate().isNotEmpty,
      );
      await returnToLibrary(tester);
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('Ch. 1 · p. 2').evaluate().isNotEmpty,
      );

      await tester.runAsync(() async {
        archive.writeAsStringSync('definitely not a zip archive');
      });
      await _tapMangaRescan(tester);
      await _pumpUntil(
        tester,
        () => find.text('Skipped: Ch 1.cbz').evaluate().isNotEmpty,
      );
      expect(
        find.text('Scan incomplete. Imported titles are kept.'),
        findsOneWidget,
      );
      expect(find.text('Series'), findsWidgets);
      expect(find.text('Ch. 1 · p. 2'), findsWidgets);
      expect(find.text('Try again'), findsOneWidget);
      final kept = await repository.getProgress(manga.id);
      expect(kept!.chapterKey, 'archive:Series/Ch 1.cbz');
      expect(kept.page, 1);

      await tester.runAsync(() async {
        archive.writeAsBytesSync(
          buildCbz({'01.png': testPngBytes, '02.png': testPngBytes}),
        );
      });
      await tester.tap(find.text('Try again'));
      await _pumpUntil(
        tester,
        () =>
            find
                .byKey(const ValueKey('manga-scan-cancel'))
                .evaluate()
                .isEmpty &&
            find.text('Skipped: Ch 1.cbz').evaluate().isEmpty,
      );
      expect(find.text('Series'), findsWidgets);
      expect(find.text('Ch. 1 · p. 2'), findsWidgets);
      expect((await repository.getProgress(manga.id))!.page, 1);
    },
  );

  testWidgets(
    'missing folder keeps library and progress, retry rescans after restore',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('hialyth_missing_');
      final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      _write('${root.path}/Series/Ch 1/01.png');
      _write('${root.path}/Series/Ch 1/02.png');
      final repository = MemoryMangaRepository();
      await _seedFolder(tester, repository, coverDir, root);
      final folders = [MangaRepository.normalizeRoot(root.path)];
      await _mountManga(
        tester,
        repository,
        coverDir,
        prefValues: {'manga_folders': folders},
      );
      final manga = repository.mangasForTest.single;
      await repository.saveProgressByKey(manga.id, 'folder:Series/Ch 1', 1);

      await startReading(tester);
      await _pumpUntil(
        tester,
        () => find.byType(MangaReaderScreen).evaluate().isNotEmpty,
      );
      await returnToLibrary(tester);
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('Ch. 1 · p. 2').evaluate().isNotEmpty,
      );

      await tester.runAsync(() => root.delete(recursive: true));
      await _tapMangaRescan(tester);
      await _pumpUntil(
        tester,
        () => find.textContaining('unavailable').evaluate().isNotEmpty,
      );
      expect(find.textContaining('unavailable'), findsOneWidget);
      expect(find.text('Series'), findsWidgets);
      expect(find.text('Ch. 1 · p. 2'), findsWidgets);
      expect(find.text('Try again'), findsOneWidget);
      final kept = await repository.getProgress(manga.id);
      expect(kept!.chapterKey, 'folder:Series/Ch 1');
      expect(kept.page, 1);

      await tester.runAsync(() async {
        await root.create(recursive: true);
        _write('${root.path}/Series/Ch 1/01.png');
        _write('${root.path}/Series/Ch 1/02.png');
      });
      await tester.tap(find.text('Try again'));
      await _pumpUntil(
        tester,
        () =>
            find
                .byKey(const ValueKey('manga-scan-cancel'))
                .evaluate()
                .isEmpty &&
            find.textContaining('unavailable').evaluate().isEmpty,
      );
      expect(find.text('Series'), findsWidgets);
      expect(find.text('Ch. 1 · p. 2'), findsWidgets);
      final after = await repository.getProgress(manga.id);
      expect(after!.chapterKey, 'folder:Series/Ch 1');
      expect(after.page, 1);
    },
  );

  testWidgets('genre filter and search narrow manga library and reset', (
    tester,
  ) async {
    final coverDir = Directory.systemTemp.createTempSync(
      'hialyth_manga_filter_',
    );
    addTearDown(() => coverDir.deleteSync(recursive: true));
    final repository = MemoryMangaRepository();
    Manga makeManga(String title, List<String> genres, String source) => Manga()
      ..sourceKey = '/lib::$title'
      ..title = title
      ..rootPath = '/lib'
      ..relativePath = title
      ..genres = genres
      ..metadataSource = source
      ..externalId = '1';
    await tester.runAsync(() async {
      await repository.reconcileScan('/lib', [
        makeManga('Alpha Action', ['Action', 'Drama'], 'shikimori'),
        makeManga('Beta Drama', ['Drama'], 'anilist'),
        makeManga('Gamma Plain', [], 'shikimori'),
      ]);
    });
    await _mountManga(tester, repository, coverDir);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('manga-filter-chip-0')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );

    Future<void> openFilter() async {
      await tester.tap(find.byKey(const ValueKey('manga-genre-filter-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('genre-filter-sheet')), findsOneWidget);
    }

    Future<void> closeFilter() async {
      await tester.tap(find.byKey(const ValueKey('genre-filter-close')));
      await tester.pumpAndSettle();
    }

    await openFilter();
    expect(
      find.byKey(const ValueKey('genre-filter-mixed-warning')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('genre-filter-Drama')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(find.text('No genres'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('genre-filter-Drama')));
    await tester.pumpAndSettle();
    await closeFilter();
    expect(find.text('2 manga'), findsOneWidget);
    expect(find.text('Alpha Action'), findsOneWidget);
    expect(find.text('Beta Drama'), findsOneWidget);
    expect(find.text('Gamma Plain'), findsNothing);
    expect(
      find.byKey(const ValueKey('manga-genre-filter-badge')),
      findsOneWidget,
    );

    await openFilter();
    await tester.tap(find.byKey(const ValueKey('genre-filter-Action')));
    await tester.pumpAndSettle();
    await closeFilter();
    expect(find.text('2 manga'), findsOneWidget);
    await openFilter();
    await tester.tap(find.byKey(const ValueKey('genre-filter-no-genres')));
    await tester.pumpAndSettle();
    await closeFilter();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('manga-filter-chip-0')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
    expect(find.text('Gamma Plain'), findsOneWidget);

    await openFilter();
    await tester.tap(find.byKey(const ValueKey('genre-filter-clear')));
    await tester.pumpAndSettle();
    await closeFilter();
    expect(
      find.byKey(const ValueKey('manga-genre-filter-badge')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('manga-search-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('manga-search-field')),
      'Beta',
    );
    await tester.pumpAndSettle();
    expect(find.text('1 manga'), findsOneWidget);
    expect(find.text('Beta Drama'), findsOneWidget);
    expect(find.text('Alpha Action'), findsNothing);

    await openFilter();
    await tester.tap(find.byKey(const ValueKey('genre-filter-Action')));
    await tester.pumpAndSettle();
    await closeFilter();
    expect(find.byKey(const ValueKey('manga-filtered-empty')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('manga-reset-filters')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('manga-filter-chip-0')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
    expect(find.text('Alpha Action'), findsOneWidget);
    expect(find.text('Beta Drama'), findsOneWidget);
    expect(find.text('Gamma Plain'), findsOneWidget);
    expect(find.byKey(const ValueKey('manga-search-field')), findsNothing);
    expect(
      find.byKey(const ValueKey('manga-genre-filter-badge')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'removing an earlier chapter while reading keeps the explicit chapter key',
    (tester) async {
      final root = Directory.systemTemp.createTempSync(
        'hialyth_reader_remove_',
      );
      final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      _write('${root.path}/Series/Ch 1/01.png');
      _write('${root.path}/Series/Ch 2/01.png');
      _write('${root.path}/Series/Ch 3/01.png');
      _write('${root.path}/Series/Ch 3/02.png');
      _write('${root.path}/Series/Ch 4/01.png');
      final repository = MemoryMangaRepository();
      await _seedFolder(tester, repository, coverDir, root);
      final manga = repository.mangasForTest.single;
      await _mountManga(
        tester,
        repository,
        coverDir,
        prefValues: {
          'manga_folders': [MangaRepository.normalizeRoot(root.path)],
        },
      );
      await openMangaDetails(tester, title: manga.title);
      await tapMangaAction(tester, 'manga-details-chapters');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ch 3'));
      await _pumpUntil(
        tester,
        () =>
            find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
            find.text('1 / 2').evaluate().isNotEmpty,
      );

      await tester.tap(find.byKey(const ValueKey('reader-chapters-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-0')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('manga-chapter-remove-action-0')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('manga-chapter-confirm-action')),
      );
      await _pumpUntil(
        tester,
        () =>
            find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
            find.text('Chapter 2 of 3').evaluate().isNotEmpty,
      );
      expect(find.text('1 / 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(repository.mangasForTest.single.chapters.map((c) => c.stableKey), [
        'folder:Series/Ch 2',
        'folder:Series/Ch 3',
        'folder:Series/Ch 4',
      ]);
      final progress = await repository.getProgress(manga.id);
      expect(progress!.chapterKey, 'folder:Series/Ch 3');
      expect(progress.page, 1);

      await returnToLibrary(tester);
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('Ch. 2 · p. 2').evaluate().isNotEmpty,
      );
      expect(find.text('Ch. 2 · p. 2'), findsWidgets);
    },
  );

  testWidgets('failed finish keeps the reader open and can be retried', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('hialyth_finish_retry_');
    final coverDir = Directory.systemTemp.createTempSync('hialyth_cover_');
    addTearDown(() async {
      await root.delete(recursive: true);
      await coverDir.delete(recursive: true);
    });
    _write('${root.path}/Series/Ch 1/01.png');
    final repository = _FlakyCompleteRepository()
      ..completeError = StateError('storage busy');
    await _seedFolder(tester, repository, coverDir, root);
    final folders = [MangaRepository.normalizeRoot(root.path)];
    await _mountManga(
      tester,
      repository,
      coverDir,
      prefValues: {'manga_folders': folders},
    );
    final manga = repository.mangasForTest.single;

    await startReading(tester);
    await _pumpUntil(tester, () => find.text('1 / 1').evaluate().isNotEmpty);
    await tester.tap(find.text('Finish'));
    await _pumpUntil(
      tester,
      () => find
          .text('Couldn’t mark this manga as finished. Try again.')
          .evaluate()
          .isNotEmpty,
    );
    expect(manga.completed, isFalse);
    expect(find.text('Finish'), findsOneWidget);

    repository.completeError = null;
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.widgetWithText(SnackBarAction, 'Try again'));
    await tester.pump();
    await _pumpUntil(
      tester,
      () =>
          find.byKey(const ValueKey('reader-completed')).evaluate().isNotEmpty,
    );
    expect(manga.completed, isTrue);
    final button = tester.widget<FilledButton>(
      find.byKey(const ValueKey('reader-completed')),
    );
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
