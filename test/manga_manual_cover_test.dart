import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_metadata_service.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_details_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_metadata_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';
import 'manga_navigation.dart';

Map<String, dynamic> _searchItem({
  required int id,
  required String name,
  required String russian,
}) => {
  'id': id,
  'name': name,
  'russian': russian,
  'kind': 'manga',
  'status': 'released',
  'aired_on': '1997-01-01',
  'image': {'original': '/system/mangas/$id.jpg'},
};

Map<String, dynamic> _detailsItem({
  required int id,
  required String name,
  required String russian,
}) => {
  ..._searchItem(id: id, name: name, russian: russian),
  'description': 'Summary for $russian',
  'genres': [
    {'name': 'Action', 'russian': 'Экшен'},
  ],
  'authors': [
    {'name': 'Author One', 'russian': 'Автор Один'},
  ],
};

http.Client _metadataClient({
  required List<String> queries,
  required Map<String, List<Map<String, dynamic>>> searchByQuery,
  required Map<int, Map<String, dynamic>> detailsById,
}) {
  return MockClient((request) async {
    final path = request.url.path;
    if (path == '/api/mangas') {
      final query = request.url.queryParameters['search'] ?? '';
      queries.add(query);
      final data = searchByQuery[query] ?? const [];
      return http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    final match = RegExp(r'^/api/mangas/(\d+)$').firstMatch(path);
    if (match != null) {
      final id = int.parse(match.group(1)!);
      final data = detailsById[id];
      if (data == null) return http.Response('not found', 404);
      return http.Response.bytes(
        utf8.encode(jsonEncode(data)),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (path.startsWith('/system/mangas/')) {
      return http.Response.bytes(buildPng(width: 2, height: 1), 200);
    }
    return http.Response('not found', 404);
  });
}

class _ManualCoverRepository extends MemoryMangaRepository {
  final List<String?> savedPaths = [];
  final List<MangaCoverFocus> savedFocuses = [];
  final _updates = StreamController<void>.broadcast(sync: true);

  @override
  Future<void> setManualCover(
    int id,
    String? path, {
    MangaCoverFocus focus = MangaCoverFocus.left,
  }) async {
    savedPaths.add(path);
    savedFocuses.add(focus);
    final manga = await getMangaById(id);
    if (manga == null) return;
    if (path == null) {
      manga
        ..coverSourceKey = null
        ..coverCachePath = null;
    } else {
      manga
        ..coverSourceKey = MangaCoverCache.manualSourceKeyFor(focus)
        ..coverCachePath = path;
    }
    _updates.add(null);
  }

  @override
  Stream<Manga?> watchMangaById(int id) async* {
    yield await getMangaById(id);
    yield* _updates.stream.asyncMap((_) => getMangaById(id));
  }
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
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

String? _displayedCoverPath(WidgetTester tester) {
  for (final image in tester.widgetList<Image>(find.byType(Image))) {
    final provider = switch (image.image) {
      ResizeImage(:final imageProvider) => imageProvider,
      final source => source,
    };
    if (provider is FileImage) return provider.file.path;
  }
  return null;
}

Future<ProviderContainer> _mountDetails(
  WidgetTester tester, {
  required MangaRepository repository,
  required Directory coverDir,
  required int mangaId,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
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
        home: MangaDetailsScreen(mangaId: mangaId),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _pumpUntil(tester, () => _displayedCoverPath(tester) != null);
  return container;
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

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('hialyth/android_documents'),
          (call) async => null,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('hialyth/android_documents'),
          null,
        );
  });

  test('metadata lookup cleans title, auto-applies exact alternatives and reports ambiguity', () async {
    final temp = Directory.systemTemp.createTempSync('hialyth_lookup_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final manualCover = File('${temp.path}/manual.cover')
      ..writeAsBytesSync(buildPng(width: 1, height: 1));
    final repository = MemoryMangaRepository();
    final mangas = await repository.reconcileScan('/library', [
      Manga()
        ..sourceKey = '/library::Berserk'
        ..title = '[Scan] Berserk (1998)'
        ..rootPath = '/library'
        ..relativePath = 'Berserk'
        ..coverCachePath = manualCover.path
        ..coverSourceKey = 'manual'
        ..chapters = [
          MangaChapter.from(
            title: 'Ch 1',
            source: '/library/Berserk/Ch 1',
            stableKey: 'folder:Berserk/Ch 1',
            pages: [
              MangaPage.image(source: '${temp.path}/Berserk/Ch 1/01.png'),
            ],
          ),
        ],
      Manga()
        ..sourceKey = '/library::Ambiguous'
        ..title = '  Ambiguous [Group] '
        ..rootPath = '/library'
        ..relativePath = 'Ambiguous'
        ..chapters = [
          MangaChapter.from(
            title: 'Ch 1',
            source: '/library/Ambiguous/Ch 1',
            stableKey: 'folder:Ambiguous/Ch 1',
            pages: [
              MangaPage.image(source: '${temp.path}/Ambiguous/Ch 1/01.png'),
            ],
          ),
        ],
    ]);
    final exactManga = mangas.firstWhere((m) => m.relativePath == 'Berserk');
    final ambiguousManga = mangas.firstWhere(
      (m) => m.relativePath == 'Ambiguous',
    );
    final queries = <String>[];
    final service = MangaMetadataService(
      client: _metadataClient(
        queries: queries,
        searchByQuery: {
          'Berserk': [_searchItem(id: 2, name: 'Berserk', russian: 'Берсерк')],
          'Unrelated': [
            _searchItem(id: 2, name: 'Berserk', russian: 'Берсерк'),
          ],
          'Ambiguous': [
            _searchItem(id: 10, name: 'Other A', russian: 'Другой A'),
            _searchItem(id: 11, name: 'Other B', russian: 'Другой B'),
          ],
        },
        detailsById: {
          2: _detailsItem(id: 2, name: 'Berserk', russian: 'Берсерк'),
        },
      ),
    );
    final controller = MangaMetadataController(
      repository: repository,
      service: service,
      coverCache: MangaCoverCache(Directory('${temp.path}/covers')),
    );

    final exact = await controller.lookup(exactManga);
    expect(exact.query, 'Berserk');
    expect(exact.applied, isTrue);
    expect(exact.needsManualSelection, isFalse);
    expect(exact.failed, isFalse);
    expect(exact.manga?.externalId, '2');
    expect(exact.manga?.description, contains('Summary'));
    // The manual cover stays stored and still wins after metadata is cached.
    expect(exact.manga?.coverSourceKey, 'manual');
    expect(exact.manga?.coverCachePath, manualCover.path);
    expect(exact.manga?.metadataCoverCachePath, isNot(manualCover.path));
    expect(File(exact.manga!.metadataCoverCachePath!).existsSync(), isTrue);

    final ambiguous = await controller.lookup(ambiguousManga);
    expect(ambiguous.query, 'Ambiguous');
    expect(ambiguous.applied, isFalse);
    expect(ambiguous.needsManualSelection, isTrue);
    expect(ambiguous.candidates, hasLength(2));
    expect(queries, ['Berserk', 'Ambiguous']);
    expect(await controller.autoLookup(ambiguousManga), isNull);
    final unrelated = await controller.lookup(
      ambiguousManga..title = 'Unrelated',
    );
    expect(unrelated.needsManualSelection, isTrue);
    expect(unrelated.candidates, hasLength(1));
    expect(
      (await repository.getMangaById(ambiguousManga.id))!.externalId,
      isNull,
    );
    service.dispose();
  });

  testWidgets(
    'details cover dialog loads the selected chapter page and resets the override',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('hialyth_cover_ui_');
      final coverDir = Directory.systemTemp.createTempSync(
        'hialyth_cover_cache_',
      );
      addTearDown(() {
        root.deleteSync(recursive: true);
        coverDir.deleteSync(recursive: true);
      });
      final page11 = File('${root.path}/Series/Ch 1/01.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(buildPng(width: 1, height: 1));
      final page12 = File('${root.path}/Series/Ch 1/02.png')
        ..writeAsBytesSync(buildPng(width: 2, height: 1));
      final page21 = File('${root.path}/Series/Ch 2/01.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(buildPng(width: 3, height: 1));
      final selectedPageBytes = buildPng(width: 4, height: 1);
      final page22 = File('${root.path}/Series/Ch 2/02.png')
        ..writeAsBytesSync(selectedPageBytes);
      final metadataCover = File('${root.path}/metadata.cover')
        ..writeAsBytesSync(buildPng(width: 5, height: 1));
      final repository = _ManualCoverRepository();
      final manga = (await repository.reconcileScan('/library', [
        Manga()
          ..sourceKey = '/library::Series'
          ..title = 'Series'
          ..rootPath = '/library'
          ..relativePath = 'Series'
          ..metadataCoverCachePath = metadataCover.path
          ..metadataSource = 'shikimori'
          ..externalId = '2'
          ..chapters = [
            MangaChapter.from(
              title: 'Ch 1',
              source: '/library/Series/Ch 1',
              stableKey: 'folder:Series/Ch 1',
              pages: [
                MangaPage.image(source: page11.path),
                MangaPage.image(source: page12.path),
              ],
            ),
            MangaChapter.from(
              title: 'Ch 2',
              source: '/library/Series/Ch 2',
              stableKey: 'folder:Series/Ch 2',
              pages: [
                MangaPage.image(source: page21.path),
                MangaPage.image(source: page22.path),
              ],
            ),
          ],
      ])).single;
      await _mountDetails(
        tester,
        repository: repository,
        coverDir: coverDir,
        mangaId: manga.id,
      );
      expect(_displayedCoverPath(tester), metadataCover.path);
      expect(find.byKey(const ValueKey('manga-reset-cover')), findsNothing);

      await tapMangaAction(tester, 'manga-details-more');
      await tester.tap(find.byKey(const ValueKey('manga-set-cover')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('manga-cover-dialog')), findsOneWidget);
      expect(find.text('Set cover'), findsWidgets);
      expect(find.text('Page number'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('manga-cover-focus-left')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('manga-cover-focus-center')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('manga-cover-focus-right')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('manga-cover-chapter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ch 2').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('manga-cover-page')),
        '2',
      );
      await tester.tap(find.byKey(const ValueKey('manga-cover-focus-right')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('manga-cover-save')));
      await _pumpUntil(
        tester,
        () =>
            repository.savedPaths.isNotEmpty &&
            _displayedCoverPath(tester) == repository.savedPaths.first,
      );

      final storedPath = repository.savedPaths.single;
      expect(repository.savedFocuses.single, MangaCoverFocus.right);
      expect(storedPath, isNotNull);
      expect(File(storedPath!).existsSync(), isTrue);
      expect(File(storedPath).readAsBytesSync(), selectedPageBytes);
      final updated = await tester.runAsync(
        () => repository.getMangaById(manga.id),
      );
      expect(updated!.coverSourceKey, 'manual:right');
      expect(updated.coverCachePath, storedPath);
      expect(_displayedCoverPath(tester), storedPath);
      expect(
        tester.widget<Image>(find.byType(Image).first).alignment,
        Alignment.centerRight,
      );
      expect(find.byKey(const ValueKey('manga-reset-cover')), findsNothing);

      await tapMangaAction(tester, 'manga-details-more');
      await tester.tap(find.byKey(const ValueKey('manga-set-cover')));
      await tester.pumpAndSettle();
      final resetCover = find.byKey(const ValueKey('manga-reset-cover'));
      expect(resetCover, findsOneWidget);
      await tester.scrollUntilVisible(
        resetCover,
        80,
        scrollable: find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(resetCover);
      await _pumpUntil(
        tester,
        () =>
            repository.savedPaths.length == 2 &&
            _displayedCoverPath(tester) == metadataCover.path,
      );
      expect(repository.savedPaths.last, isNull);
      final reset = await tester.runAsync(
        () => repository.getMangaById(manga.id),
      );
      expect(reset!.coverSourceKey, isNull);
      expect(reset.coverCachePath, isNull);
      expect(_displayedCoverPath(tester), metadataCover.path);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('manga-reset-cover')), findsNothing);
    },
  );
}
