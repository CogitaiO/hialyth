import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_progress_saver.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/presentation/manga_reader/manga_reader_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/app_back_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _TrackingMangaRepository extends MemoryMangaRepository {
  int libraryListeners = 0;
  int libraryEvents = 0;

  @override
  Stream<List<Manga>> watchLibrary() {
    final source = super.watchLibrary();
    return Stream<List<Manga>>.multi((listener) {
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
          libraryListeners--;
          listener.close();
        },
      );
      listener.onCancel = () {
        if (!active) return Future<void>.value();
        active = false;
        libraryListeners--;
        return subscription.cancel();
      };
      listener.onPause = subscription.pause;
      listener.onResume = subscription.resume;
    });
  }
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(MangaProgressSaver.resetSessions);

  testWidgets(
    'reader page turns pause the manga library watcher and refresh on return',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final root = Directory.systemTemp.createTempSync('hialyth_visibility_');
      final coverDir = Directory.systemTemp.createTempSync(
        'hialyth_visibility_cover_',
      );
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      final pages = <MangaPage>[];
      for (var index = 0; index < 6; index++) {
        final file = File(
          '${root.path}/Series/Ch 1/${(index + 1).toString().padLeft(2, '0')}.png',
        )..createSync(recursive: true);
        file.writeAsBytesSync(testPngBytes);
        pages.add(MangaPage.image(source: file.path, size: 10 + index));
      }
      final chapter = MangaChapter.from(
        title: 'Ch 1',
        source: '${root.path}/Series/Ch 1',
        stableKey: 'folder:Series/Ch 1',
        pages: pages,
      );
      final manga = Manga()
        ..sourceKey = '${root.path}::Series'
        ..title = 'Series'
        ..rootPath = root.path
        ..relativePath = 'Series'
        ..folderPath = '${root.path}/Series'
        ..chapters = [chapter];

      final repository = _TrackingMangaRepository();
      await repository.reconcileScan(root.path, [manga]);
      final saved = repository.mangasForTest.single;

      SharedPreferences.setMockInitialValues({
        'has_seen_vpn_warning': true,
        'manga_folders': [MangaRepository.normalizeRoot(root.path)],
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
      expect(repository.libraryListeners, 1);
      expect(find.text('Series'), findsOneWidget);

      await tester.tap(find.text('Series'));
      await _pumpUntil(
        tester,
        () =>
            find.byType(MangaReaderScreen).evaluate().isNotEmpty &&
            find.text('1 / 6').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(repository.libraryListeners, 0);
      final eventsBefore = repository.libraryEvents;
      Text hiddenProgress() => tester.widget<Text>(
        find.byKey(
          ValueKey('manga-grid-progress-${saved.id}'),
          skipOffstage: false,
        ),
      );
      final hiddenBeforeTurns = hiddenProgress().data;

      for (var turn = 0; turn < 3; turn++) {
        await tester.tap(find.byTooltip('Next page'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
      }
      expect(find.text('4 / 6'), findsOneWidget);
      expect((await repository.getProgress(saved.id))!.page, 3);
      expect(repository.libraryEvents, eventsBefore);
      expect(repository.libraryListeners, 0);
      expect(hiddenProgress().data, hiddenBeforeTurns);

      await tester.tap(find.byType(AppBackButton));
      await tester.pumpAndSettle();
      await _pumpUntil(
        tester,
        () => find.text('Continue: Ch. 1 · p. 4').evaluate().isNotEmpty,
      );
      expect(repository.libraryListeners, 1);
      expect(find.text('Continue: Ch. 1 · p. 4'), findsOneWidget);
    },
  );
}
