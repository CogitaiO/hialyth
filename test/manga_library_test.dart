import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_progress_saver.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/presentation/manga_reader/manga_reader_screen.dart';
import 'package:nekaido_pre/presentation/manga_reader/reader_behavior.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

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
    buildCbz({
      '02.png': testPngBytes,
      '01.png': testPngBytes,
    }),
  );
  _write(
    '${root.path}/Series/Ch 3.cbr',
    buildRar4({
      '01.png': testPngBytes,
    }),
  );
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
      'manga-add-folder',
      'manga-rescan',
      'manga-view-toggle',
      'manga-folders',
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

      await tester.tap(
        find.byKey(const ValueKey('manga-empty-add-folder')),
      );
      await _pumpUntil(
        tester,
        () => find.text('Series').evaluate().isNotEmpty,
      );
      expect(find.text('Not started'), findsOneWidget);
      expect(
        mounted.prefs.getStringList('manga_folders'),
        [MangaRepository.normalizeRoot(root.path)],
      );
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

      await tester.tap(find.text('Series'));
      await _pumpUntil(
        tester,
        () => find.byType(MangaReaderScreen).evaluate().isNotEmpty,
      );
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('Continue: Ch. 1 · p. 2').evaluate().isNotEmpty,
      );
      final manga = repository.mangasForTest.single;
      expect(mounted.prefs.getString('manga_progress_${manga.id}'), '0:1');
      expect(await repository.getProgress(manga.id), const MangaProgress(
        chapter: 0,
        page: 1,
      ));

      // Reopen on the saved page, change the reading mode and return.
      await tester.tap(find.text('Series'));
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
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Series'));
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

    await tester.tap(
      find.byKey(const ValueKey('manga-empty-add-folder')),
    );
    await _pumpUntil(
      tester,
      () => find
          .text('Unable to scan the manga folder. Check access and try again.')
          .evaluate()
          .isNotEmpty,
    );
    expect(find.textContaining('unavailable'), findsOneWidget);
    expect(mounted.prefs.getStringList('manga_folders'), anyOf(isNull, isEmpty));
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
    await tester.tap(
      find.byKey(const ValueKey('manga-empty-add-folder')),
    );
    await _pumpUntil(
      tester,
      () => find.text('No manga found in this folder').evaluate().isNotEmpty,
    );
    expect(
      mounted.prefs.getStringList('manga_folders'),
      [MangaRepository.normalizeRoot(emptyFolder.path)],
    );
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
    expect(find.text('Series'), findsOneWidget);
    final chapterButton = find.byKey(ValueKey('manga-chapters-${manga.id}'));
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
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => find.text('Continue: Ch. 2 · p. 1').evaluate().isNotEmpty,
    );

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

    await tester.tap(find.byKey(const ValueKey('manga-folders')));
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

  testWidgets('rescan adds new titles, keeps progress and shows warnings', (
    tester,
  ) async {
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
    expect(find.text('Continue: Ch. 1 · p. 2'), findsOneWidget);

    _write('${root.path}/Second/Ch 1/01.png');
    await tester.tap(find.byKey(const ValueKey('manga-rescan')));
    await _pumpUntil(
      tester,
      () =>
          find.text('Second').evaluate().isNotEmpty &&
          find.textContaining('warning during scan').evaluate().isNotEmpty,
    );
    expect(find.text('Series'), findsOneWidget);
    expect(find.text('Continue: Ch. 1 · p. 2'), findsOneWidget);
    expect(find.text('1 warning during scan'), findsOneWidget);
  });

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
        expect(find.text('Series'), findsOneWidget);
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
    expect(find.text('Series'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('List view'));
    await tester.pumpAndSettle();
    expect(find.text('Series'), findsOneWidget);
    final manga = repository.mangasForTest.single;
    expect(
      tester.getSize(find.byKey(ValueKey('manga-list-chapters-${manga.id}'))).height,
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
    expect(find.text('Series'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}


