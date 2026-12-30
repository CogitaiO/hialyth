import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'shared grid keeps row height for long titles and adapts to text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final root = Directory.systemTemp.createTempSync('hialyth_grid_cache_');
      final coverDir = Directory.systemTemp.createTempSync(
        'hialyth_grid_cache_cover_',
      );
      addTearDown(() async {
        await root.delete(recursive: true);
        await coverDir.delete(recursive: true);
      });
      final chapter = MangaChapter.from(
        title: 'Ch 1',
        source: '${root.path}/Series/Ch 1',
        stableKey: 'folder:Series/Ch 1',
        pages: [
          for (var i = 1; i <= 3; i++)
            MangaPage.image(source: '${root.path}/Series/Ch 1/0$i.png'),
        ],
      );
      final repository = MemoryMangaRepository();
      await repository.reconcileScan(root.path, [
        Manga()
          ..sourceKey = '${root.path}::Series'
          ..title = 'A'
          ..rootPath = root.path
          ..relativePath = 'Series'
          ..folderPath = '${root.path}/Series'
          ..chapters = [chapter],
      ]);
      final manga = repository.mangasForTest.single;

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
      double cardHeight() => tester
          .getSize(find.byKey(ValueKey('manga-grid-card-${manga.id}')))
          .height;
      void expectNoOverlap() {
        final card = tester.getRect(
          find.byKey(ValueKey('manga-grid-card-${manga.id}')),
        );
        final progress = tester.getRect(
          find.byKey(ValueKey('manga-grid-progress-${manga.id}')),
        );
        expect(
          find.byKey(ValueKey('manga-chapters-${manga.id}')),
          findsNothing,
        );
        expect(progress.right, lessThanOrEqualTo(card.right + .01));
        expect(progress.bottom, lessThanOrEqualTo(card.bottom + .01));
      }

      final shortHeight = cardHeight();
      expectNoOverlap();

      manga.title = 'A Very Long Manga Title That Wraps Across Both Available Title Lines And More';
      await repository.saveManga(manga);
      await tester.pumpAndSettle();
      expect(cardHeight(), shortHeight);
      expectNoOverlap();

      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(cardHeight(), greaterThan(shortHeight));
      expectNoOverlap();
    },
  );
}
