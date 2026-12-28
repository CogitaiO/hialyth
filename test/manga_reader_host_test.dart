import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:isar_community/isar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_page_loader.dart';
import 'package:nekaido_pre/data/services/manga_preferences.dart';
import 'package:nekaido_pre/data/services/manga_progress_saver.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_reader_host.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _ControllableMangaRepository extends MemoryMangaRepository {
  final Map<int, Object> getErrors = {};
  int getCalls = 0;
  bool returnMissing = false;

  Object? completeError;
  int completeCalls = 0;

  int saveFailuresRemaining = 0;
  Completer<void>? saveGate;
  Completer<void>? saveStarted;
  int saveCalls = 0;
  final List<(String, int)> savedByKey = [];

  @override
  Future<Manga?> getMangaById(Id id) async {
    final call = ++getCalls;
    final error = getErrors[call];
    if (error != null) throw error;
    if (returnMissing) return null;
    return super.getMangaById(id);
  }

  @override
  Future<MangaProgress?> completeManga(Id id) async {
    completeCalls++;
    final error = completeError;
    if (error != null) throw error;
    return super.completeManga(id);
  }

  @override
  Future<MangaProgress?> saveProgressByKey(
    Id id,
    String chapterKey,
    int page,
  ) async {
    saveCalls++;
    savedByKey.add((chapterKey, page));
    final gate = saveGate;
    if (gate != null) {
      final started = saveStarted;
      if (started != null && !started.isCompleted) started.complete();
      await gate.future;
    }
    if (saveFailuresRemaining > 0) {
      saveFailuresRemaining--;
      throw StateError('disk busy');
    }
    return super.saveProgressByKey(id, chapterKey, page);
  }
}

class _ControllablePreferences extends MangaPreferences {
  _ControllablePreferences(super.prefs);

  bool throwWrites = false;

  @override
  Future<bool> writeProgress(int mangaId, MangaProgress progress) async {
    if (throwWrites) throw StateError('preferences failed');
    return super.writeProgress(mangaId, progress);
  }
}

class _FakeLoader extends MangaPageLoader {
  final List<String> events = [];
  bool disposed = false;
  bool prepareFails = false;
  Completer<void>? prepareGate;
  Completer<void>? prepareStarted;

  static String _label(List<MangaPage> pages) {
    if (pages.isEmpty) return 'empty';
    return '${pages.length}:${pages.first.source}';
  }

  @override
  Future<void> beginChapter(List<MangaPage> pages) async {
    events.add('begin:${_label(pages)}');
  }

  @override
  Future<Uint8List> prepareChapter(
    List<MangaPage> pages,
    MangaPage firstPage,
  ) async {
    events.add('prepare:${_label(pages)}');
    final started = prepareStarted;
    if (started != null && !started.isCompleted) started.complete();
    final gate = prepareGate;
    if (gate != null) await gate.future;
    if (prepareFails) throw StateError('prepare failed');
    return testPngBytes;
  }

  @override
  Future<Uint8List> load(MangaPage page) async => testPngBytes;

  @override
  Uint8List? peek(MangaPage page) => null;

  @override
  Future<Uint8List> retry(MangaPage page) async => testPngBytes;

  @override
  void reject(MangaPage page, Uint8List bytes) {}

  @override
  Future<void> prefetchPages(Iterable<MangaPage> pages) async {}

  @override
  Future<void> prefetchNextChapter(MangaPage page) async {}

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    events.add('dispose');
  }
}

MangaChapter _chapter(
  String title,
  int pages, {
  required String key,
  String contentHash = '',
  String duplicateGroup = '',
  List<String> duplicateKeys = const [],
}) {
  final chapter = MangaChapter.from(
    title: title,
    source: '/tmp/$key',
    stableKey: key,
    pages: [
      for (var page = 0; page < pages; page++)
        MangaPage.image(source: '/tmp/$key/page$page.png'),
    ],
  );
  chapter.contentHash = contentHash;
  chapter.duplicateGroup = duplicateGroup;
  chapter.duplicateKeys = duplicateKeys;
  return chapter;
}

Manga _manga(
  List<MangaChapter> chapters, {
  String currentChapterKey = '',
  int currentPage = 0,
}) => Manga()
  ..title = 'Series'
  ..sourceKey = 'folder:Series'
  ..rootPath = '/tmp/series'
  ..relativePath = 'Series'
  ..chapters = chapters
  ..currentChapterKey = currentChapterKey
  ..currentPage = currentPage
  ..lastReadAt = DateTime(2026, 1, 1);

Future<void> _tapSnackBarAction(WidgetTester tester, String label) async {
  await tester.pump(const Duration(milliseconds: 500));
  final action = find.widgetWithText(SnackBarAction, label);
  expect(action, findsOneWidget);
  await tester.tap(action);
  await tester.pump();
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
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    elapsed += const Duration(milliseconds: 50);
  }
  await tester.pump();
}

class _HostHarness {
  _HostHarness({
    required this.tester,
    required this.repository,
    required this.preferences,
    required this.container,
  });

  final WidgetTester tester;
  final _ControllableMangaRepository repository;
  final _ControllablePreferences preferences;
  final ProviderContainer container;
  final _FakeLoader loader = _FakeLoader();

  Future<void> pump({int? initialChapter}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MangaReaderHost(
            mangaId: 1,
            initialChapter: initialChapter,
            loader: loader,
          ),
        ),
      ),
    );
  }

  Future<void> unmount() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }
}

Future<_HostHarness> _createHarness(
  WidgetTester tester, {
  required Manga initialManga,
  Map<String, Object> prefValues = const {},
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 900);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final coverDir = Directory.systemTemp.createTempSync('hialyth_host_cover_');
  addTearDown(() async {
    await coverDir.delete(recursive: true);
  });
  SharedPreferences.setMockInitialValues({
    'has_seen_vpn_warning': true,
    ...prefValues,
  });
  final prefs = await SharedPreferences.getInstance();
  final repository = _ControllableMangaRepository();
  await tester.runAsync(() async {
    await repository.saveManga(initialManga);
  });
  final preferences = _ControllablePreferences(prefs);
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      mangaRepoProvider.overrideWithValue(repository),
      mangaPreferencesProvider.overrideWithValue(preferences),
      mangaCoverDirectoryProvider.overrideWithValue(coverDir),
    ],
  );
  addTearDown(container.dispose);
  return _HostHarness(
    tester: tester,
    repository: repository,
    preferences: preferences,
    container: container,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(MangaProgressSaver.resetSessions);

  testWidgets(
    'initial load error is localized and repeated retries recover the reader',
    (tester) async {
      final repoError = StateError('private /tmp path secret');
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
        ], currentChapterKey: 'folder:Series/Ch 1'),
      );
      harness.repository.getErrors[1] = repoError;
      harness.repository.getErrors[2] = repoError;

      await harness.pump();
      await _pumpUntil(
        tester,
        () => find.text('Couldn’t open manga').evaluate().isNotEmpty,
      );
      expect(find.textContaining('private /tmp path secret'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      await _pumpUntil(
        tester,
        () => find.text('Try again').evaluate().isNotEmpty,
      );
      expect(harness.repository.getCalls, 2);
      expect(find.textContaining('private /tmp path secret'), findsNothing);

      await tester.tap(find.text('Try again'));
      await _pumpUntil(
        tester,
        () =>
            find.text('1 / 2').evaluate().isNotEmpty &&
            find.text('Try again').evaluate().isEmpty,
      );
      expect(harness.repository.getCalls, 3);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'missing record shows an explicit unavailable state and can retry',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter('Ch 1', 1, key: 'folder:Series/Ch 1'),
        ], currentChapterKey: 'folder:Series/Ch 1'),
      );
      harness.repository.returnMissing = true;

      await harness.pump();
      await _pumpUntil(
        tester,
        () => find.text('Manga unavailable').evaluate().isNotEmpty,
      );
      expect(find.text('Couldn’t open manga'), findsNothing);
      expect(find.textContaining('Bad state'), findsNothing);

      harness.repository.returnMissing = false;
      await tester.tap(find.text('Try again'));
      await _pumpUntil(tester, () => find.text('1 / 1').evaluate().isNotEmpty);
      expect(find.text('1 / 1'), findsOneWidget);
    },
  );

  testWidgets(
    'failed finish keeps the reader open and retries the same completion',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter('Ch 1', 1, key: 'folder:Series/Ch 1'),
        ], currentChapterKey: 'folder:Series/Ch 1'),
      );
      harness.repository.completeError = StateError('storage busy');
      await harness.pump();
      await _pumpUntil(tester, () => find.text('1 / 1').evaluate().isNotEmpty);
      expect(find.text('Finish'), findsOneWidget);

      await tester.tap(find.text('Finish'));
      await _pumpUntil(
        tester,
        () => find
            .text('Couldn’t mark this manga as finished. Try again.')
            .evaluate()
            .isNotEmpty,
      );
      expect(harness.repository.completeCalls, 1);
      final manga = harness.repository.mangasForTest.single;
      expect(manga.completed, isFalse);
      expect(find.text('Finish'), findsOneWidget);

      harness.repository.completeError = null;
      await _tapSnackBarAction(tester, 'Try again');
      await _pumpUntil(
        tester,
        () => find
            .byKey(const ValueKey('reader-completed'))
            .evaluate()
            .isNotEmpty,
      );
      expect(harness.repository.completeCalls, 2);
      expect(manga.completed, isTrue);
      final completedButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey('reader-completed')),
      );
      expect(completedButton.onPressed, isNull);
    },
  );

  testWidgets('committed completion survives a reload failure and retry', (
    tester,
  ) async {
    final harness = await _createHarness(
      tester,
      initialManga: _manga([
        _chapter('Ch 1', 1, key: 'folder:Series/Ch 1'),
      ], currentChapterKey: 'folder:Series/Ch 1'),
    );
    await harness.pump();
    await _pumpUntil(tester, () => find.text('1 / 1').evaluate().isNotEmpty);
    // Call 2 is the flush save, 3 is completeManga, 4 is the reload.
    harness.repository.getErrors[4] = StateError('reload failed');

    await tester.tap(find.text('Finish'));
    await _pumpUntil(
      tester,
      () => find
          .text('Marked as finished. Couldn’t reload the manga.')
          .evaluate()
          .isNotEmpty,
    );
    expect(find.byKey(const ValueKey('reader-completed')), findsOneWidget);
    final manga = harness.repository.mangasForTest.single;
    expect(manga.completed, isTrue);
    expect(harness.repository.completeCalls, 1);

    await _tapSnackBarAction(tester, 'Try again');
    await _pumpUntil(tester, () => find.text('Try again').evaluate().isEmpty);
    expect(harness.repository.completeCalls, 1);
    expect(harness.repository.getCalls, 5);
    expect(find.byKey(const ValueKey('reader-completed')), findsOneWidget);
  });

  testWidgets(
    'completion preference failure keeps the committed completion and retries only the mirror',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter('Ch 1', 1, key: 'folder:Series/Ch 1'),
        ], currentChapterKey: 'folder:Series/Ch 1'),
      );
      await harness.pump();
      await _pumpUntil(tester, () => find.text('1 / 1').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      harness.preferences.throwWrites = true;

      await tester.tap(find.text('Finish'));
      await _pumpUntil(
        tester,
        () => find
            .text(
              'Marked as finished. Couldn’t update your reading position in settings.',
            )
            .evaluate()
            .isNotEmpty,
      );
      final manga = harness.repository.mangasForTest.single;
      expect(manga.completed, isTrue);
      expect(harness.repository.completeCalls, 1);
      expect(find.byKey(const ValueKey('reader-completed')), findsOneWidget);

      harness.preferences.throwWrites = false;
      await _tapSnackBarAction(tester, 'Try again');
      await _pumpUntil(tester, () => find.text('Try again').evaluate().isEmpty);
      expect(harness.repository.completeCalls, 1);
      expect(harness.preferences.readProgress(manga.id)?.completed, isTrue);
    },
  );

  testWidgets(
    'failed progress write signals retry and retries the same position',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
        ], currentChapterKey: 'folder:Series/Ch 1'),
      );
      harness.repository.saveFailuresRemaining = 1;

      await harness.pump();
      await _pumpUntil(tester, () => find.text('1 / 2').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 350));
      await _pumpUntil(
        tester,
        () => find
            .text(
              'Couldn’t save your reading position. Try again before leaving.',
            )
            .evaluate()
            .isNotEmpty,
      );
      expect(harness.repository.saveCalls, 1);

      await _tapSnackBarAction(tester, 'Try again');
      await _pumpUntil(tester, () => harness.repository.saveCalls == 2);
      expect(harness.repository.saveCalls, 2);
      expect(harness.repository.savedByKey.last, ('folder:Series/Ch 1', 0));
      final manga = harness.repository.mangasForTest.single;
      expect(manga.currentChapterKey, 'folder:Series/Ch 1');
      expect(manga.currentPage, 0);
    },
  );

  testWidgets('dispose retries a failed position when no newer turn exists', (
    tester,
  ) async {
    final harness = await _createHarness(
      tester,
      initialManga: _manga([
        _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
      ], currentChapterKey: 'folder:Series/Ch 1'),
    );
    harness.repository.saveFailuresRemaining = 1;

    await harness.pump();
    await _pumpUntil(tester, () => find.text('1 / 2').evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 350));
    await _pumpUntil(tester, () => harness.repository.saveCalls == 1);
    await harness.unmount();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
    expect(harness.repository.saveCalls, 2);
    final manga = harness.repository.mangasForTest.single;
    expect(manga.currentChapterKey, 'folder:Series/Ch 1');
    expect(manga.currentPage, 0);
  });

  testWidgets(
    'disposing during chapter preparation never re-pins the previous chapter',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
          _chapter('Ch 2', 2, key: 'folder:Series/Ch 2'),
        ], currentChapterKey: 'folder:Series/Ch 1'),
      );
      final gate = Completer<void>();
      final started = Completer<void>();
      harness.loader
        ..prepareGate = gate
        ..prepareStarted = started;
      await harness.pump();
      await _pumpUntil(tester, () => find.text('1 / 2').evaluate().isNotEmpty);
      harness.loader.events.clear();

      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      await _pumpUntil(tester, () => find.text('2 / 2').evaluate().isNotEmpty);
      harness.loader.prepareFails = true;
      await tester.tap(find.text('Next chapter'));
      await _pumpUntil(
        tester,
        () =>
            harness.loader.events.any((event) => event.startsWith('prepare:')),
      );

      await harness.unmount();
      harness.loader.prepareFails = true;
      gate.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      expect(
        harness.loader.events.where((event) => event.startsWith('begin:')),
        isEmpty,
      );
      expect(harness.loader.events, contains('dispose'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed chapter switch restores the live previous chapter', (
    tester,
  ) async {
    final harness = await _createHarness(
      tester,
      initialManga: _manga([
        _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
        _chapter('Ch 2', 2, key: 'folder:Series/Ch 2'),
      ], currentChapterKey: 'folder:Series/Ch 1'),
    );
    harness.loader.prepareFails = true;
    await harness.pump();
    await _pumpUntil(
      tester,
      () => find.text('Chapter 1 of 2').evaluate().isNotEmpty,
    );
    harness.loader.events.clear();

    await tester.tap(find.byTooltip('Next page'));
    await tester.pump();
    await _pumpUntil(tester, () => find.text('2 / 2').evaluate().isNotEmpty);
    await tester.tap(find.text('Next chapter'));
    await _pumpUntil(
      tester,
      () => find.text('Page failed to load').evaluate().isNotEmpty,
    );
    expect(
      harness.loader.events,
      contains('begin:2:/tmp/folder:Series/Ch 1/page0.png'),
    );
    expect(find.text('Chapter 1 of 2'), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
    final manga = harness.repository.mangasForTest.single;
    expect(manga.currentChapterKey, 'folder:Series/Ch 1');
    expect(manga.currentPage, 1);
  });

  testWidgets(
    'immediate reopen waits for the previous in-flight progress write',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
        ], currentChapterKey: 'folder:Series/Ch 1'),
      );
      final gate = Completer<void>();
      final started = Completer<void>();
      harness.repository
        ..saveGate = gate
        ..saveStarted = started;

      await harness.pump();
      await _pumpUntil(tester, () => find.text('1 / 2').evaluate().isNotEmpty);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      await _pumpUntil(tester, () => find.text('2 / 2').evaluate().isNotEmpty);

      await harness.unmount();
      await tester.runAsync(() => started.future);
      expect(harness.repository.saveCalls, 1);

      harness.repository.saveStarted = null;
      await harness.pump();
      await tester.pump();
      expect(harness.repository.getCalls, 1);
      expect(find.text('Loading page...'), findsOneWidget);

      gate.complete();
      await _pumpUntil(tester, () => find.text('2 / 2').evaluate().isNotEmpty);
      // The completed save reads the record, then the reopened reader loads it.
      expect(harness.repository.getCalls, 3);
      expect(harness.repository.saveCalls, 1);
      final manga = harness.repository.mangasForTest.single;
      expect(manga.currentChapterKey, 'folder:Series/Ch 1');
      expect(manga.currentPage, 1);
    },
  );

  testWidgets(
    'removing an earlier chapter keeps the current identity and saves its key',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
          _chapter('Ch 2', 2, key: 'folder:Series/Ch 2'),
          _chapter('Ch 3', 2, key: 'folder:Series/Ch 3'),
          _chapter('Ch 4', 2, key: 'folder:Series/Ch 4'),
        ], currentChapterKey: 'folder:Series/Ch 3'),
      );
      await harness.pump();
      await _pumpUntil(
        tester,
        () => find.text('Chapter 3 of 4').evaluate().isNotEmpty,
      );
      harness.loader.events.clear();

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
        () => find.text('Chapter 2 of 3').evaluate().isNotEmpty,
      );
      expect(find.text('Ch 3 · Chapter 2 of 3'), findsNothing);
      expect(find.text('Chapter 2 of 3'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(
        harness.loader.events,
        contains('begin:2:/tmp/folder:Series/Ch 3/page0.png'),
      );
      expect(
        harness.repository.mangasForTest.single.chapters.map(
          (c) => c.stableKey,
        ),
        ['folder:Series/Ch 2', 'folder:Series/Ch 3', 'folder:Series/Ch 4'],
      );

      await tester.tap(find.byTooltip('Next page'));
      await tester.pump();
      await _pumpUntil(tester, () => find.text('2 / 2').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(harness.repository.savedByKey.last, ('folder:Series/Ch 3', 1));

      await harness.unmount();
      MangaProgressSaver.resetSessions();
      await harness.pump();
      await _pumpUntil(
        tester,
        () =>
            find.text('2 / 2').evaluate().isNotEmpty &&
            find.text('Chapter 2 of 3').evaluate().isNotEmpty,
      );
      expect(find.text('2 / 2'), findsOneWidget);
    },
  );

  testWidgets('removing the last chapter keeps earlier current chapter', (
    tester,
  ) async {
    final harness = await _createHarness(
      tester,
      initialManga: _manga([
        _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
        _chapter('Ch 2', 2, key: 'folder:Series/Ch 2'),
        _chapter('Ch 3', 2, key: 'folder:Series/Ch 3'),
      ], currentChapterKey: 'folder:Series/Ch 2'),
    );
    await harness.pump();
    await _pumpUntil(
      tester,
      () => find.text('Chapter 2 of 3').evaluate().isNotEmpty,
    );
    await tester.tap(find.byKey(const ValueKey('reader-chapters-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-2')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('manga-chapter-remove-action-2')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('manga-chapter-confirm-action')),
    );
    await _pumpUntil(
      tester,
      () => find.text('Chapter 2 of 2').evaluate().isNotEmpty,
    );
    expect(find.text('Chapter 2 of 2'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets(
    'removing the current chapter shows choose-chapter recovery and stays explicit',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
          _chapter('Ch 2', 2, key: 'folder:Series/Ch 2'),
          _chapter('Ch 3', 2, key: 'folder:Series/Ch 3'),
        ], currentChapterKey: 'folder:Series/Ch 2'),
      );
      await harness.pump();
      await _pumpUntil(
        tester,
        () => find.text('Chapter 2 of 3').evaluate().isNotEmpty,
      );
      harness.loader.events.clear();
      await tester.tap(find.byKey(const ValueKey('reader-chapters-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-1')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('manga-chapter-remove-action-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('manga-chapter-confirm-action')),
      );
      await _pumpUntil(
        tester,
        () => find.text('Position unavailable').evaluate().isNotEmpty,
      );
      expect(find.text('Choose chapter'), findsOneWidget);
      expect(find.text('Chapter 2 of 3'), findsNothing);
      expect(harness.loader.events, contains('begin:empty'));
      expect(
        harness.repository.mangasForTest.single.currentChapterKey,
        'folder:Series/Ch 2',
      );

      await tester.tap(find.text('Choose chapter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ch 1'));
      await _pumpUntil(
        tester,
        () =>
            find.text('1 / 2').evaluate().isNotEmpty &&
            find.text('Chapter 1 of 2').evaluate().isNotEmpty,
      );
      expect(find.text('Chapter 1 of 2'), findsOneWidget);
    },
  );

  testWidgets(
    'merging the current duplicate resolves its alias and saves the target key',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga([
          _chapter(
            'Alpha',
            1,
            key: 'folder:Series/Alpha',
            contentHash: 'hash-alpha',
            duplicateGroup: 'chapter:hash-alpha',
            duplicateKeys: const ['folder:Series/Alpha copy'],
          ),
          _chapter(
            'Alpha copy',
            1,
            key: 'folder:Series/Alpha copy',
            contentHash: 'hash-alpha',
            duplicateGroup: 'chapter:hash-alpha',
            duplicateKeys: const ['folder:Series/Alpha'],
          ),
        ], currentChapterKey: 'folder:Series/Alpha copy'),
      );
      await harness.pump();
      await _pumpUntil(
        tester,
        () => find.text('Alpha copy · Chapter 2 of 2').evaluate().isNotEmpty,
      );
      await tester.tap(find.byKey(const ValueKey('reader-chapters-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-0')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('manga-chapter-merge-action-0')),
      );
      await _pumpUntil(
        tester,
        () => find.text('Alpha · Chapter 1 of 1').evaluate().isNotEmpty,
      );
      expect(find.text('Alpha · Chapter 1 of 1'), findsOneWidget);
      expect(find.text('Alpha copy · Chapter 2 of 2'), findsNothing);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(harness.repository.savedByKey.last, ('folder:Series/Alpha', 0));
      expect(
        harness.repository.mangasForTest.single.currentChapterKey,
        'folder:Series/Alpha',
      );
    },
  );

  testWidgets(
    'reload after a reduced page count clamps the page and resets the chapter loader',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga(
          [
            _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
            _chapter('Ch 2', 4, key: 'folder:Series/Ch 2'),
          ],
          currentChapterKey: 'folder:Series/Ch 2',
          currentPage: 2,
        ),
      );
      await harness.pump();
      await _pumpUntil(tester, () => find.text('3 / 4').evaluate().isNotEmpty);
      harness.loader.events.clear();
      final manga = harness.repository.mangasForTest.single;
      manga.chapters[1].pages = manga.chapters[1].pages.take(2).toList();

      await tester.tap(find.byKey(const ValueKey('reader-chapters-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await _pumpUntil(tester, () => find.text('2 / 2').evaluate().isNotEmpty);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('Chapter 2 of 2'), findsOneWidget);
      expect(
        harness.loader.events,
        contains('begin:2:/tmp/folder:Series/Ch 2/page0.png'),
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(harness.repository.mangasForTest.single.currentPage, 1);
      expect(harness.repository.savedByKey.last, ('folder:Series/Ch 2', 1));
    },
  );

  testWidgets(
    'initial unresolved progress offers choose chapter and keeps the key',
    (tester) async {
      final harness = await _createHarness(
        tester,
        initialManga: _manga(
          [
            _chapter('Ch 1', 2, key: 'folder:Series/Ch 1'),
            _chapter('Ch 2', 2, key: 'folder:Series/Ch 2'),
          ],
          currentChapterKey: 'folder:Series/Missing',
          currentPage: 3,
        ),
      );
      await harness.pump();
      await _pumpUntil(
        tester,
        () => find.text('Position unavailable').evaluate().isNotEmpty,
      );
      expect(find.text('Choose chapter'), findsOneWidget);
      expect(
        find.textContaining('saved chapter is no longer available'),
        findsOneWidget,
      );

      await tester.tap(find.text('Choose chapter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ch 1'));
      await _pumpUntil(
        tester,
        () =>
            find.text('1 / 2').evaluate().isNotEmpty &&
            find.text('Chapter 1 of 2').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(
        harness.repository.mangasForTest.single.currentChapterKey,
        'folder:Series/Ch 1',
      );
      expect(harness.repository.savedByKey.last, ('folder:Series/Ch 1', 0));
    },
  );
}
