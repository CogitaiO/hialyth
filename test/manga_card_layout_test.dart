import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/manga_cover.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _testRoot = '/tmp/hialyth_manga_card_layout_test';

class _StaticMangaRepository extends Fake implements MangaRepository {
  _StaticMangaRepository(this.mangas);

  final List<Manga> mangas;

  @override
  Stream<List<Manga>> watchLibrary() => Stream<List<Manga>>.value(mangas);

  @override
  Future<List<Manga>> getAllMangas() async => mangas;
}

List<Manga> _fixtureMangas() {
  final longChapters = List.generate(12, (chapterIndex) {
    final chapter = chapterIndex + 1;
    return MangaChapter.from(
      title: 'Ch $chapter',
      source: 'Series/Ch $chapter',
      stableKey: 'folder:Series/Ch $chapter',
      pages: List.generate(
        12,
        (pageIndex) =>
            MangaPage.image(source: 'Series/Ch $chapter/${pageIndex + 1}.png'),
      ),
    );
  });
  final longTitle = Manga()
    ..id = 1
    ..sourceKey = 'folder:Series'
    ..title = 'A Very Long Manga Title That Wraps Across Multiple Lines Without Hiding The Saved Page'
    ..rootPath = _testRoot
    ..relativePath = 'Series'
    ..chapters = longChapters
    ..currentChapter = 11
    ..currentPage = 11
    ..currentChapterKey = longChapters.last.stableKey
    ..lastReadAt = DateTime(2026, 1, 1)
    ..mergedSourceKeys = const ['folder:Series', 'archive:Series.cbz'];

  final duplicateChapter = MangaChapter.from(
    title: 'Ch 1',
    source: 'Merged Duplicate/Ch 1',
    stableKey: 'folder:Merged Duplicate/Ch 1',
    pages: [
      MangaPage.image(source: 'Merged Duplicate/Ch 1/01.png'),
      MangaPage.image(source: 'Merged Duplicate/Ch 1/02.png'),
    ],
  );
  final duplicateCard = Manga()
    ..id = 2
    ..sourceKey = 'folder:Merged Duplicate'
    ..title = 'Merged Duplicate Card'
    ..rootPath = _testRoot
    ..relativePath = 'Merged Duplicate'
    ..chapters = [duplicateChapter]
    ..currentChapter = 0
    ..currentPage = 1
    ..currentChapterKey = duplicateChapter.stableKey
    ..lastReadAt = DateTime(2026, 1, 1)
    ..duplicateSourceKeys = const ['folder:Other Copy']
    ..mergedSourceKeys = const ['folder:Merged Duplicate', 'folder:Other Copy'];

  return [longTitle, duplicateCard];
}

String _expectedProgress(Manga manga) =>
    manga.id == 1 ? 'Continue: Ch. 12 · p. 12' : 'Continue: Ch. 1 · p. 2';

Future<void> _mountLibrary(
  WidgetTester tester, {
  required List<Manga> mangas,
  required Size size,
  required double textScale,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final coverDir = Directory.systemTemp.createTempSync('hialyth_card_cover_');
  addTearDown(() => coverDir.delete(recursive: true));

  SharedPreferences.setMockInitialValues({
    'has_seen_vpn_warning': true,
    'manga_folders': [MangaRepository.normalizeRoot(_testRoot)],
  });
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      mangaRepoProvider.overrideWithValue(_StaticMangaRepository(mangas)),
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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const MangaLibraryScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectGridCardGeometry(WidgetTester tester, List<Manga> mangas) {
  for (final manga in mangas) {
    final cardFinder = find.byKey(ValueKey('manga-grid-card-${manga.id}'));
    final progressFinder = find.byKey(
      ValueKey('manga-grid-progress-${manga.id}'),
    );
    final buttonFinder = find.byKey(ValueKey('manga-chapters-${manga.id}'));
    expect(cardFinder, findsOneWidget, reason: manga.title);
    expect(progressFinder, findsOneWidget, reason: manga.title);
    expect(buttonFinder, findsOneWidget, reason: manga.title);

    final cardRect = tester.getRect(cardFinder);
    final progressRect = tester.getRect(progressFinder);
    final buttonRect = tester.getRect(buttonFinder);

    expect(
      progressRect.overlaps(buttonRect),
      isFalse,
      reason:
          '${manga.title}: progress $progressRect overlaps button $buttonRect',
    );
    expect(progressRect.left, greaterThanOrEqualTo(cardRect.left - 0.01));
    expect(progressRect.right, lessThanOrEqualTo(cardRect.right + 0.01));
    expect(progressRect.top, greaterThanOrEqualTo(cardRect.top - 0.01));
    expect(progressRect.bottom, lessThanOrEqualTo(cardRect.bottom + 0.01));
    expect(progressRect.height, greaterThan(0));

    expect(buttonRect.left, greaterThanOrEqualTo(cardRect.left - 0.01));
    expect(buttonRect.right, lessThanOrEqualTo(cardRect.right + 0.01));
    expect(buttonRect.top, greaterThanOrEqualTo(cardRect.top - 0.01));
    expect(buttonRect.bottom, lessThanOrEqualTo(cardRect.bottom + 0.01));
    expect(buttonRect.width, greaterThanOrEqualTo(48));
    expect(buttonRect.height, greaterThanOrEqualTo(48));

    final progressText = tester.widget<Text>(progressFinder);
    expect(progressText.maxLines, isNull);
    expect(progressText.overflow, isNot(TextOverflow.ellipsis));
    final paragraph = tester.renderObject<RenderParagraph>(progressFinder);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(paragraph.text.toPlainText(), _expectedProgress(manga));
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

  for (final size in const [Size(390, 800), Size(320, 640)]) {
    for (final textScale in const [1.0, 1.3, 2.0]) {
      final label =
          '${size.width.toInt()}x${size.height.toInt()} at text scale $textScale';
      testWidgets('manga grid keeps progress clear at $label', (tester) async {
        final mangas = _fixtureMangas();
        await _mountLibrary(
          tester,
          mangas: mangas,
          size: size,
          textScale: textScale,
        );
        expect(tester.takeException(), isNull);
        _expectGridCardGeometry(tester, mangas);

        final firstCard = tester.getSize(
          find.byKey(const ValueKey('manga-grid-card-1')),
        );
        final secondCard = tester.getSize(
          find.byKey(const ValueKey('manga-grid-card-2')),
        );
        expect(firstCard.width, closeTo(secondCard.width, 0.01));
        expect(firstCard.height, closeTo(secondCard.height, 0.01));

        final firstRect = tester.getRect(
          find.byKey(const ValueKey('manga-grid-card-1')),
        );
        final secondRect = tester.getRect(
          find.byKey(const ValueKey('manga-grid-card-2')),
        );
        expect(firstRect.top, closeTo(secondRect.top, 0.01));
        expect(secondRect.left - firstRect.right, closeTo(AppSpacing.sm, 0.01));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('manga list keeps full progress at 320x640 text scale 2.0', (
    tester,
  ) async {
    final mangas = _fixtureMangas();
    await _mountLibrary(
      tester,
      mangas: mangas,
      size: const Size(320, 640),
      textScale: 2.0,
    );
    await tester.tap(find.byTooltip('List view'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (final manga in mangas) {
      final cardFinder = find.byKey(ValueKey('manga-list-card-${manga.id}'));
      final progressFinder = find.byKey(
        ValueKey('manga-list-progress-${manga.id}'),
      );
      final buttonFinder = find.byKey(
        ValueKey('manga-list-chapters-${manga.id}'),
      );
      final menuFinder = find.byKey(ValueKey('manga-menu-${manga.id}'));
      expect(cardFinder, findsOneWidget, reason: manga.title);
      expect(progressFinder, findsOneWidget, reason: manga.title);
      expect(buttonFinder, findsOneWidget, reason: manga.title);
      final cardRect = tester.getRect(cardFinder);
      final progressRect = tester.getRect(progressFinder);
      final buttonRect = tester.getRect(buttonFinder);
      final menuRect = tester.getRect(menuFinder);
      expect(progressRect.overlaps(buttonRect), isFalse);
      expect(progressRect.overlaps(menuRect), isFalse);
      expect(
        cardRect.contains(buttonRect.topLeft) &&
            cardRect.contains(buttonRect.bottomRight),
        isTrue,
        reason: '${manga.title}: chapter action must live inside the card',
      );
      expect(
        cardRect.contains(menuRect.topLeft) &&
            cardRect.contains(menuRect.bottomRight),
        isTrue,
        reason: '${manga.title}: menu must live inside the card',
      );

      final progressText = tester.widget<Text>(progressFinder);
      expect(progressText.maxLines, isNull);
      expect(progressText.overflow, isNot(TextOverflow.ellipsis));
      final paragraph = tester.renderObject<RenderParagraph>(progressFinder);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.text.toPlainText(), _expectedProgress(manga));
      expect(buttonRect.width, greaterThanOrEqualTo(48));
      expect(buttonRect.height, greaterThanOrEqualTo(48));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'manga card menu marks removal as dangerous and names the title',
    (tester) async {
      final mangas = _fixtureMangas();
      await _mountLibrary(
        tester,
        mangas: mangas,
        size: const Size(390, 800),
        textScale: 1.0,
      );
      final manga = mangas.first;
      await tester.tap(find.byKey(ValueKey('manga-menu-${manga.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('media-action-sheet')), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('media-action-sheet-title')),
            )
            .data,
        manga.title,
      );
      final removeItem = find.byKey(
        ValueKey('manga-action-remove-${manga.id}'),
      );
      expect(removeItem, findsOneWidget);
      expect(
        find.descendant(of: removeItem, matching: find.byIcon(AppIcons.delete)),
        findsOneWidget,
      );
      final removeLabel = tester.widget<Text>(
        find.descendant(
          of: removeItem,
          matching: find.text('Remove from library'),
        ),
      );
      expect(removeLabel.style?.color, AppSurfaces.danger);

      await tester.tap(removeItem);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('manga-remove-title-dialog')),
        findsOneWidget,
      );
      expect(
        find.text('Remove "${manga.title}" from library?'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Files on disk are not deleted'),
        findsOneWidget,
      );
      final confirm = tester.widget<FilledButton>(
        find.byKey(const ValueKey('manga-remove-title-confirm')),
      );
      expect(
        confirm.style?.backgroundColor?.resolve(const <WidgetState>{}),
        AppSurfaces.danger,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('manga-remove-title-dialog')),
        findsNothing,
      );
    },
  );

  testWidgets('manga grid and list cards open the shared cover action sheet', (
    tester,
  ) async {
    final mangas = _fixtureMangas();
    await _mountLibrary(
      tester,
      mangas: mangas,
      size: const Size(320, 640),
      textScale: 2.0,
    );
    final first = mangas.first;
    await tester.longPress(find.byKey(ValueKey('manga-grid-card-${first.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('media-action-sheet')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('media-action-sheet')),
        matching: find.byType(MangaCover),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('media-action-sheet-title')))
          .data,
      first.title,
    );
    expect(
      find.byKey(ValueKey('manga-action-details-${first.id}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('manga-action-chapters-${first.id}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('manga-action-remove-${first.id}')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('media-action-sheet')), findsNothing);

    final duplicate = mangas[1];
    await tester.longPress(
      find.byKey(ValueKey('manga-grid-card-${duplicate.id}')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey('manga-action-merge-${duplicate.id}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('manga-action-hide-${duplicate.id}')),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('List view'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(ValueKey('manga-list-card-${first.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('media-action-sheet')), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('media-action-sheet-title')))
          .data,
      first.title,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('manga grid golden at 390x800', (tester) async {
    final mangas = _fixtureMangas();
    await _mountLibrary(
      tester,
      mangas: mangas,
      size: const Size(390, 800),
      textScale: 1.0,
    );
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/manga_grid_390x800.png'),
    );
  });

  testWidgets('manga grid golden at 320x640 text scale 2.0', (tester) async {
    final mangas = _fixtureMangas();
    await _mountLibrary(
      tester,
      mangas: mangas,
      size: const Size(320, 640),
      textScale: 2.0,
    );
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/manga_grid_320x640_text_scale_2.png'),
    );
  });
}
