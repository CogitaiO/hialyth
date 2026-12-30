import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_index_models.dart';
import 'package:nekaido_pre/data/services/manga_metadata_service.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/manga_progress_saver.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_details_screen.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/presentation/settings/manga_indexing_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_metadata_provider.dart';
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

Directory _duplicateRoot() {
  final root = Directory.systemTemp.createTempSync('hialyth_ui_dup_');
  final pageA = buildPng(width: 2, height: 3);
  final pageB = buildPng(width: 4, height: 5);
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

class _BlockingMangaRepository extends MemoryMangaRepository {
  final Completer<void> firstGetAllMangasStarted = Completer<void>();
  final Completer<void> firstGetAllMangas = Completer<void>();
  bool _blocked = false;

  @override
  Future<List<Manga>> getAllMangas() async {
    if (!_blocked) {
      _blocked = true;
      firstGetAllMangasStarted.complete();
      await firstGetAllMangas.future;
    }
    return super.getAllMangas();
  }
}

class _RetryMetadataRepository extends MemoryMangaRepository {
  bool failWrite = false;

  @override
  Future<Manga?> getMangaById(int id) {
    if (failWrite) throw StateError('private write failure');
    return super.getMangaById(id);
  }
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
  bool settle = true,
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
  if (settle) await tester.pumpAndSettle();
}

Future<({ProviderContainer container, SharedPreferences prefs})> _mount(
  WidgetTester tester,
  Widget home, {
  required MemoryMangaRepository repository,
  required Directory coverDir,
  Map<String, Object> prefValues = const {},
  Size size = const Size(390, 800),
  double textScale = 1.0,
  MangaFolderPicker? picker,
  MangaMetadataService? metadataService,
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
      mangaScannerProvider.overrideWithValue(
        MangaScanner(coverCache: MangaCoverCache(coverDir), background: false),
      ),
      if (picker != null) mangaFolderPickerProvider.overrideWithValue(picker),
      if (metadataService != null)
        mangaMetadataServiceProvider.overrideWithValue(metadataService),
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
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container: container, prefs: prefs);
}

http.Client _metadataClient({
  required String query,
  required List<Map<String, dynamic>> searchResults,
  required Map<int, Map<String, dynamic>> details,
  List<int> coverBytes = const [9, 8, 7],
}) {
  return MockClient((request) async {
    final path = request.url.path;
    if (path == '/api/mangas') {
      final data = request.url.queryParameters['search'] == query
          ? searchResults
          : const [];
      return http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    final match = RegExp(r'^/api/mangas/(\d+)$').firstMatch(path);
    if (match != null) {
      final data = details[int.parse(match.group(1)!)];
      if (data == null) return http.Response('not found', 404);
      return http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (path.startsWith('/system/mangas/')) {
      return http.Response.bytes(coverBytes, 200);
    }
    return http.Response('not found', 404);
  });
}

Map<String, dynamic> _searchJson(int id, String name, String russian) => {
  'id': id,
  'name': name,
  'russian': russian,
  'kind': 'manga',
  'status': 'released',
  'aired_on': '1998-01-01',
  'image': {'original': '/system/mangas/$id.jpg'},
};

Map<String, dynamic> _detailsJson(int id, String name, String russian) => {
  ..._searchJson(id, name, russian),
  'description': 'Detailed summary for $russian',
  'genres': [
    {'name': 'Action', 'russian': 'Экшен'},
  ],
  'authors': [
    {'name': 'Author One', 'russian': 'Автор Один'},
  ],
};

Future<void> _seedDetailsManga(
  WidgetTester tester,
  MemoryMangaRepository repository,
  Directory root,
) async {
  await tester.runAsync(() async {
    final localCover = _write('${root.path}/local.cover', [1, 2, 3]);
    await repository.reconcileScan('/library', [
      Manga()
        ..sourceKey = '/library::Ambiguous'
        ..title = 'Ambiguous'
        ..rootPath = '/library'
        ..relativePath = 'Ambiguous'
        ..coverCachePath = localCover.path
        ..chapters = [
          MangaChapter.from(
            title: 'Ch 1',
            source: '/library/Ambiguous/Ch 1',
            stableKey: 'folder:Ambiguous/Ch 1',
            pages: [MangaPage.image(source: '/library/Ambiguous/Ch 1/1.jpg')],
          ),
        ],
    ]);
  });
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

  testWidgets('duplicate hint, marker and per-case merge work from UI', (
    tester,
  ) async {
    final root = _duplicateRoot();
    final coverDir = Directory.systemTemp.createTempSync('hialyth_ui_cov_');
    addTearDown(() {
      root.deleteSync(recursive: true);
      coverDir.deleteSync(recursive: true);
    });
    final repository = MemoryMangaRepository();
    final mounted = await _mount(
      tester,
      const MangaLibraryScreen(),
      repository: repository,
      coverDir: coverDir,
      picker: () async => root.path,
    );
    await tester.tap(find.byKey(const ValueKey('manga-empty-add-folder')));
    await _pumpUntil(tester, () => find.text('Series').evaluate().isNotEmpty);

    expect(find.byKey(const ValueKey('manga-duplicate-hint')), findsOneWidget);
    expect(find.text('Duplicate'), findsWidgets);
    final manga = repository.mangasForTest.single;
    expect(manga.chapters, hasLength(2));
    await tester.tap(find.byKey(const ValueKey('manga-duplicate-hint')));
    await tester.pumpAndSettle();
    // The action is "Got it" inside the banner; open and tap it explicitly.
    final dismiss = find.text('Got it');
    if (dismiss.evaluate().isNotEmpty) {
      await tester.tap(dismiss.last);
      await tester.pumpAndSettle();
    }
    expect(mounted.prefs.getBool('manga_duplicate_hint_seen'), isTrue);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(ValueKey('manga-grid-card-${manga.id}')));
    await tester.pumpAndSettle();
    await tapMangaAction(tester, 'manga-action-chapters-${manga.id}');
    await tester.pumpAndSettle();
    expect(find.text('Duplicate'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-0')));
    await tester.pumpAndSettle();
    expect(find.text('Merge duplicates'), findsOneWidget);
    expect(find.text('Hide extra copy'), findsOneWidget);
    expect(find.text('Remove from library'), findsOneWidget);
    await tester.tap(find.text('Merge duplicates'));
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => repository.mangasForTest.single.chapters.length == 1,
    );
    final merged = repository.mangasForTest.single;
    expect(merged.chapters.single.isAssembled, isTrue);
    final preferences = MangaPreferences(mounted.prefs);
    expect(preferences.mergedGroupKeys(), isNotEmpty);
  });

  testWidgets('hide duplicate copy persists ignore entry and restore works', (
    tester,
  ) async {
    final root = _duplicateRoot();
    final coverDir = Directory.systemTemp.createTempSync('hialyth_ui_hide_');
    addTearDown(() {
      root.deleteSync(recursive: true);
      coverDir.deleteSync(recursive: true);
    });
    final repository = MemoryMangaRepository();
    final mounted = await _mount(
      tester,
      const MangaLibraryScreen(),
      repository: repository,
      coverDir: coverDir,
      picker: () async => root.path,
    );
    await tester.tap(find.byKey(const ValueKey('manga-empty-add-folder')));
    await _pumpUntil(tester, () => find.text('Series').evaluate().isNotEmpty);
    final manga = repository.mangasForTest.single;
    await tester.longPress(find.byKey(ValueKey('manga-grid-card-${manga.id}')));
    await tester.pumpAndSettle();
    await tapMangaAction(tester, 'manga-action-chapters-${manga.id}');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hide extra copy'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('manga-chapter-confirm-dialog')),
      findsOneWidget,
    );
    expect(find.textContaining('Hide "'), findsOneWidget);
    expect(
      find.textContaining('Files on disk are not deleted'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Hide'));
    await tester.pumpAndSettle();
    await _pumpUntil(
      tester,
      () => repository.mangasForTest.single.chapters.length == 1,
    );
    final preferences = MangaPreferences(mounted.prefs);
    expect(preferences.readIgnoredEntries(), hasLength(1));
    expect(
      preferences.readIgnoredEntries().single.kind,
      MangaIgnoreKind.chapter,
    );

    // Rescan keeps the hidden duplicate hidden.
    final lastScanBeforeRescan = mounted.container
        .read(mangaScanProvider)
        .lastScan;
    await openMangaFolders(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('manga-rescan')));
    await _pumpUntil(tester, () {
      final scan = mounted.container.read(mangaScanProvider);
      return !scan.running &&
          scan.lastScan != null &&
          (lastScanBeforeRescan == null ||
              scan.lastScan!.isAfter(lastScanBeforeRescan));
    });
    expect(repository.mangasForTest.single.chapters, hasLength(1));
    expect(preferences.readIgnoredEntries(), hasLength(1));
  });

  testWidgets(
    'details fetch recovers after a thrown write and keeps local cover',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('hialyth_ui_meta_');
      final coverDir = Directory.systemTemp.createTempSync(
        'hialyth_ui_meta_cov_',
      );
      addTearDown(() {
        root.deleteSync(recursive: true);
        coverDir.deleteSync(recursive: true);
      });
      final repository = _RetryMetadataRepository();
      await _seedDetailsManga(tester, repository, root);
      final localCover = File('${root.path}/local.cover');
      final service = MangaMetadataService(
        client: _metadataClient(
          query: 'Ambiguous',
          searchResults: [_searchJson(1, 'Ambiguous', 'Неоднозначный')],
          details: {1: _detailsJson(1, 'Ambiguous', 'Неоднозначный')},
          coverBytes: buildPng(width: 2, height: 3),
        ),
      );
      final mounted = await _mount(
        tester,
        MangaDetailsScreen(mangaId: repository.mangasForTest.single.id),
        repository: repository,
        coverDir: coverDir,
        metadataService: service,
      );
      expect(
        find.text(
          'No metadata yet. Lookup uses Shikimori and works offline once cached.',
        ),
        findsWidgets,
      );
      repository.failWrite = true;
      await tapMangaAction(tester, 'manga-details-more');
      await tester.tap(find.byKey(const ValueKey('manga-metadata-action')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('manga-metadata-fetch')));
      await _pumpUntil(
        tester,
        () => find
            .textContaining('Could not save metadata')
            .evaluate()
            .isNotEmpty,
      );
      expect(repository.mangasForTest.single.hasMetadata, isFalse);
      expect(find.textContaining('private write failure'), findsNothing);
      repository.failWrite = false;
      await tapMangaAction(tester, 'manga-details-more');
      await tester.tap(find.byKey(const ValueKey('manga-metadata-action')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('manga-metadata-fetch')));
      await _pumpUntil(
        tester,
        () => find
            .text('Detailed summary for Неоднозначный')
            .evaluate()
            .isNotEmpty,
      );
      final updated = repository.mangasForTest.single;
      expect(updated.metadataSource, 'shikimori');
      expect(updated.externalId, '1');
      expect(updated.description, contains('Detailed summary'));
      expect(updated.genres, contains('Экшен'));
      expect(updated.author, 'Автор Один');
      expect(localCover.readAsBytesSync(), [1, 2, 3]);
      expect(
        File(updated.metadataCoverCachePath!).readAsBytesSync(),
        buildPng(width: 2, height: 3),
      );
      expect(mounted.prefs, isNotNull);
      service.dispose();
    },
  );

  testWidgets('ambiguous metadata opens manual search and selection', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync('hialyth_ui_meta2_');
    final coverDir = Directory.systemTemp.createTempSync(
      'hialyth_ui_meta2_cov_',
    );
    addTearDown(() {
      root.deleteSync(recursive: true);
      coverDir.deleteSync(recursive: true);
    });
    final repository = MemoryMangaRepository();
    await _seedDetailsManga(tester, repository, root);
    final service = MangaMetadataService(
      client: _metadataClient(
        query: 'Ambiguous',
        searchResults: [
          _searchJson(10, 'Other A', 'Другой A'),
          _searchJson(11, 'Other B', 'Другой B'),
        ],
        details: {11: _detailsJson(11, 'Other B', 'Другой B')},
      ),
    );
    await _mount(
      tester,
      MangaDetailsScreen(mangaId: repository.mangasForTest.single.id),
      repository: repository,
      coverDir: coverDir,
      metadataService: service,
    );
    await tapMangaAction(tester, 'manga-details-more');
    await tester.tap(find.byKey(const ValueKey('manga-metadata-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('manga-metadata-fetch')));
    await _pumpUntil(
      tester,
      () => find.text('Search Shikimori').evaluate().isNotEmpty,
    );
    expect(
      find.byKey(const ValueKey('manga-metadata-candidate-10')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('manga-metadata-candidate-11')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('manga-metadata-candidate-11')));
    await _pumpUntil(
      tester,
      () => find.text('Detailed summary for Другой B').evaluate().isNotEmpty,
    );
    expect(repository.mangasForTest.single.externalId, '11');
    service.dispose();
  });

  testWidgets(
    'Indexing settings toggles auto-merge and restores ignored items',
    (tester) async {
      final coverDir = Directory.systemTemp.createTempSync('hialyth_ui_idx_');
      addTearDown(() => coverDir.deleteSync(recursive: true));
      final repository = MemoryMangaRepository();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final preferences = MangaPreferences(prefs);
      await preferences.addIgnoredEntry(
        const MangaIgnoredEntry(
          key: 'title:/library::Ignored',
          kind: MangaIgnoreKind.title,
          rootPath: '/library',
          mangaSourceKey: '/library::Ignored',
          title: 'Ignored Title',
          sourceLabel: 'Ignored',
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            mangaRepoProvider.overrideWithValue(repository),
            mangaCoverDirectoryProvider.overrideWithValue(coverDir),
            mangaScannerProvider.overrideWithValue(
              MangaScanner(
                coverCache: MangaCoverCache(coverDir),
                background: false,
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MangaIndexingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ignored Title'), findsOneWidget);
      final collapseToggle = find.byKey(
        const ValueKey('manga-collapse-download-copies'),
      );
      expect(tester.widget<SwitchListTile>(collapseToggle).value, isTrue);
      await tester.tap(collapseToggle);
      await tester.pumpAndSettle();
      expect(prefs.getBool('manga_collapse_download_copies'), isFalse);
      expect(tester.widget<SwitchListTile>(collapseToggle).value, isFalse);
      expect(prefs.getBool('manga_auto_merge'), isNull);

      final toggle = find.byKey(const ValueKey('manga-auto-merge'));
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(prefs.getBool('manga_auto_merge'), isTrue);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      expect(prefs.getBool('manga_collapse_download_copies'), isFalse);

      await tester.tap(
        find.byKey(const ValueKey('manga-restore-title:/library::Ignored')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ignored Title'), findsNothing);
      expect(find.text('No ignored manga or chapters.'), findsOneWidget);
      expect(preferences.readIgnoredEntries(), isEmpty);
    },
  );

  testWidgets('restore reports rescan failure without false success', (
    tester,
  ) async {
    final coverDir = Directory.systemTemp.createTempSync(
      'hialyth_ui_idx_fail_',
    );
    addTearDown(() => coverDir.deleteSync(recursive: true));
    final repository = MemoryMangaRepository();
    final entry = MangaIgnoredEntry(
      key: 'title:/missing-root::Ignored',
      kind: MangaIgnoreKind.title,
      rootPath: '/missing-root',
      mangaSourceKey: '/missing-root::Ignored',
      title: 'Ignored Title',
    );
    final mounted = await _mount(
      tester,
      const MangaIndexingScreen(),
      repository: repository,
      coverDir: coverDir,
      prefValues: {
        'manga_folders': ['/missing-root'],
        'manga_ignored_entries': jsonEncode([entry.toJson()]),
      },
    );
    expect(find.text('Ignored Title'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('manga-restore-title:/missing-root::Ignored')),
    );
    await _pumpUntil(
      tester,
      () => find
          .textContaining('folder could not be rescanned')
          .evaluate()
          .isNotEmpty,
    );
    expect(find.text('Restored. Rescan started.'), findsNothing);
    expect(mounted.prefs.getString('manga_ignored_entries'), '[]');
    expect(find.text('Ignored Title'), findsNothing);
  });

  testWidgets(
    'cancelling a blocked manga folder scan leaves library unchanged',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('hialyth_ui_cancel_');
      final coverDir = Directory.systemTemp.createTempSync(
        'hialyth_ui_cancel_cov_',
      );
      addTearDown(() {
        root.deleteSync(recursive: true);
        coverDir.deleteSync(recursive: true);
      });
      _write('${root.path}/Series/Ch 1/01.png');
      final repository = _BlockingMangaRepository();
      await _mount(
        tester,
        const MangaLibraryScreen(),
        repository: repository,
        coverDir: coverDir,
        picker: () async => root.path,
      );

      await tester.tap(find.byKey(const ValueKey('manga-empty-add-folder')));
      final cancelButton = find.byKey(const ValueKey('manga-scan-cancel'));
      await _pumpUntil(
        tester,
        () =>
            repository.firstGetAllMangasStarted.isCompleted &&
            cancelButton.evaluate().isNotEmpty,
        settle: false,
      );
      expect(cancelButton, findsOneWidget);
      expect(repository.firstGetAllMangas.isCompleted, isFalse);
      expect(repository.mangasForTest, isEmpty);

      await tester.tap(cancelButton);
      await tester.pump();
      repository.firstGetAllMangas.complete();
      await _pumpUntil(
        tester,
        () =>
            find.byKey(const ValueKey('manga-scan-cancel')).evaluate().isEmpty,
      );

      expect(repository.mangasForTest, isEmpty);
      await openMangaFolders(tester);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('manga-add-folder')),
            )
            .onPressed,
        isNotNull,
      );
      expect(find.byType(SnackBar), findsNothing);
    },
  );
}
