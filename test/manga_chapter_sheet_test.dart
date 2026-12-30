import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_chapter_sheet.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/current_row_highlight.dart';

const _greenAccent = Color(0xFF4ADE80);

double _contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

MangaChapter _chapter(
  String title,
  int pages, {
  required String key,
  String duplicateGroup = '',
  List<String> duplicateKeys = const [],
  List<String> merged = const [],
}) {
  final chapter = MangaChapter.from(
    title: title,
    source: '/lib/${key.isEmpty ? 'untitled' : key}',
    stableKey: key.isEmpty ? '' : 'folder:$key',
    pages: [
      for (var page = 0; page < pages; page++)
        MangaPage.image(source: '/lib/$key/$page.jpg'),
    ],
  );
  chapter.duplicateGroup = duplicateGroup;
  chapter.duplicateKeys = duplicateKeys;
  chapter.mergedSourceKeys = merged;
  return chapter;
}

Manga _manga(
  List<MangaChapter> chapters, {
  String title = 'Test Manga',
  String currentChapterKey = '',
  int currentChapter = 0,
  int currentPage = 0,
}) {
  return Manga()
    ..id = 1
    ..title = title
    ..sourceKey = 'folder:Test'
    ..chapters = chapters
    ..currentChapterKey = currentChapterKey
    ..currentChapter = currentChapter
    ..currentPage = currentPage
    ..lastReadAt = DateTime(2026, 1, 1);
}

Widget _app(
  Widget home, {
  double textScale = 1.0,
  Color accent = _greenAccent,
}) => MaterialApp(
  theme: AppTheme.dark(accent: accent),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: TextScaler.linear(textScale)),
    child: child!,
  ),
  home: home,
);

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _openSheet(
  WidgetTester tester,
  Manga manga, {
  int? currentChapter,
  MangaChapterAction? onRemoveChapter,
  MangaChapterAction? onMergeDuplicate,
  MangaChapterAction? onHideDuplicate,
  double textScale = 1.0,
  Color accent = _greenAccent,
}) async {
  await tester.pumpWidget(
    _app(
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showMangaChapterSheet(
                context,
                manga,
                currentChapter: currentChapter,
                onRemoveChapter: onRemoveChapter,
                onMergeDuplicate: onMergeDuplicate,
                onHideDuplicate: onHideDuplicate,
              ),
              child: const Text('Open sheet'),
            ),
          ),
        ),
      ),
      textScale: textScale,
      accent: accent,
    ),
  );
  await tester.tap(find.text('Open sheet'));
  await tester.pumpAndSettle();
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

  testWidgets('short landscape keeps chapter navigation and list reachable', (
    tester,
  ) async {
    await _setSize(tester, const Size(640, 280));
    final manga = _manga([
      _chapter('One', 2, key: 'one'),
      _chapter('Two', 2, key: 'two'),
    ], title: 'Последняя станция · Last stop · 次の電車 ' * 4);
    await _openSheet(tester, manga, currentChapter: 0, textScale: 2);
    final list = find.byType(ListView);
    expect(tester.getSize(list).height, greaterThanOrEqualTo(48));
    final next = find.byKey(const ValueKey('manga-chapter-next'));
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    expect(next.hitTestable(), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(list, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'chapter sheet names the manga, highlights the current chapter and demotes merged sources at 320 dp',
    (tester) async {
      await _setSize(tester, const Size(320, 640));
      const longTitle =
          'Очень длинное название манги, которое занимает две строки в шапке';
      final current = _chapter(
        'Ch 1',
        3,
        key: 'ch1',
        merged: const ['folder:ch1', 'archive:one.cbz', 'archive:two.cbz'],
      );
      final fallback = _chapter('', 2, key: 'ch2');
      final duplicate = _chapter(
        'Ch 3',
        1,
        key: 'ch3',
        duplicateGroup: 'chapter:dup',
        duplicateKeys: const ['folder:copy'],
      );
      final manga = _manga(
        [current, fallback, duplicate],
        title: longTitle,
        currentChapterKey: current.stableKey,
        currentChapter: 0,
        currentPage: 1,
      );

      await _openSheet(tester, manga, currentChapter: 0, textScale: 2.0);
      expect(tester.takeException(), isNull);

      final headerTitle = tester.widget<Text>(
        find.byKey(const ValueKey('manga-chapter-sheet-title')),
      );
      expect(headerTitle.data, longTitle);
      expect(headerTitle.maxLines, 2);
      expect(find.text('Chapters'), findsOneWidget);

      expect(find.text('Chapter 2'), findsOneWidget);
      expect(find.text('Chapters'), findsOneWidget);

      final currentTile = find.ancestor(
        of: find.text('Ch 1'),
        matching: find.byType(ListTile),
      );
      expect(tester.widget<ListTile>(currentTile).selected, isTrue);
      expect(find.byKey(const ValueKey('current-row-bar')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('manga-chapter-current-marker-0')),
        findsOneWidget,
      );

      final semantics = tester.ensureSemantics();
      try {
        final highlight = find.ancestor(
          of: find.text('Ch 1'),
          matching: find.byType(CurrentRowHighlight),
        );
        expect(tester.getSemantics(highlight), isSemantics(isSelected: true));
      } finally {
        semantics.dispose();
      }

      final subtitleFinder = find.textContaining('Saved page 2');
      final subtitle = tester.widget<Text>(subtitleFinder);
      final context = tester.element(subtitleFinder);
      final tokens = context.appTheme;
      final theme = Theme.of(context);
      final selectedSurface = AppSurfaces.controlSurface(
        theme.colorScheme.primary,
        tokens.container,
      );
      expect(subtitle.style?.color, tokens.textPrimary);
      expect(
        _contrast(subtitle.style!.color!, selectedSurface),
        greaterThanOrEqualTo(4.5),
      );

      final mergedFinder = find.byKey(const ValueKey('manga-chapter-merged-0'));
      final merged = tester.widget<Text>(mergedFinder);
      expect(merged.data, 'Merged · 3 sources');
      expect(merged.style?.color, tokens.textSecondary);
      expect(
        find.ancestor(of: mergedFinder, matching: find.byType(Container)),
        findsNothing,
      );
      expect(
        _contrast(merged.style!.color!, selectedSurface),
        greaterThanOrEqualTo(4.5),
      );

      await tester.drag(find.byType(ListView), const Offset(0, -260));
      await tester.pumpAndSettle();
      final duplicateBadge = find.text('Duplicate');
      expect(duplicateBadge, findsOneWidget);
      final normalTile = find.ancestor(
        of: find.text('Ch 3'),
        matching: find.byType(ListTile),
      );
      expect(tester.widget<ListTile>(normalTile).selected, isFalse);
      expect(
        find.ancestor(of: duplicateBadge, matching: find.byType(Container)),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'remove chapter is dangerous, names the target and explains disk files stay',
    (tester) async {
      await _setSize(tester, const Size(390, 800));
      final removed = <String>[];
      final normal = _chapter('Ch 1', 2, key: 'ch1');
      final assembled = _chapter(
        'Ch 2',
        3,
        key: 'ch2',
        merged: const ['folder:ch2', 'archive:one.cbz', 'archive:two.cbz'],
      );
      final manga = _manga([normal, assembled]);

      await _openSheet(
        tester,
        manga,
        onRemoveChapter: (item, chapter) async {
          removed.add(chapter.title);
          return const Applied(null);
        },
      );

      await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-0')));
      await tester.pumpAndSettle();
      final removeItem = find.byKey(
        const ValueKey('manga-chapter-remove-action-0'),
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
      final menuTokens = tester.element(removeItem).appTheme;
      expect(removeLabel.style?.color, menuTokens.danger);

      await tester.tap(removeItem);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('manga-chapter-confirm-dialog')),
        findsOneWidget,
      );
      expect(find.text('Remove "Ch 1" from library?'), findsOneWidget);
      expect(
        find.textContaining('Files on disk are not deleted'),
        findsOneWidget,
      );
      final confirm = tester.widget<FilledButton>(
        find.byKey(const ValueKey('manga-chapter-confirm-action')),
      );
      expect(
        confirm.style?.backgroundColor?.resolve(const <WidgetState>{}),
        AppSurfaces.danger,
      );

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(removed, isEmpty);
      expect(
        find.byKey(const ValueKey('manga-chapter-sheet-title')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-1')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('manga-chapter-remove-action-1')),
      );
      await tester.pumpAndSettle();
      final dialog = find.byKey(const ValueKey('manga-chapter-confirm-dialog'));
      expect(find.text('Remove "Ch 2" from library?'), findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.textContaining('3 sources')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: dialog,
          matching: find.textContaining('Files on disk are not deleted'),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('manga-chapter-confirm-action')),
      );
      await tester.pumpAndSettle();
      expect(removed, ['Ch 2']);
      expect(
        find.byKey(const ValueKey('manga-chapter-sheet-title')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'hide duplicate copy confirms the named chapter and uses the hide callback',
    (tester) async {
      await _setSize(tester, const Size(390, 800));
      final hidden = <String>[];
      final removed = <String>[];
      final duplicate = _chapter(
        'Ch 1',
        2,
        key: 'ch1',
        duplicateGroup: 'chapter:dup',
        duplicateKeys: const ['folder:copy'],
      );
      final manga = _manga([duplicate]);

      await _openSheet(
        tester,
        manga,
        onRemoveChapter: (item, chapter) async {
          removed.add(chapter.title);
          return const Applied(null);
        },
        onHideDuplicate: (item, chapter) async {
          hidden.add(chapter.title);
          return const Applied(null);
        },
      );

      await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-0')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('manga-chapter-hide-action-0')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hide "Ch 1"?'), findsOneWidget);
      expect(
        find.textContaining('Files on disk are not deleted'),
        findsOneWidget,
      );
      final hideButton = find.widgetWithText(FilledButton, 'Hide');
      expect(hideButton, findsOneWidget);
      await tester.tap(hideButton);
      await tester.pumpAndSettle();
      expect(hidden, ['Ch 1']);
      expect(removed, isEmpty);
      expect(
        find.byKey(const ValueKey('manga-chapter-sheet-title')),
        findsNothing,
      );
    },
  );

  testWidgets('failed chapter action stays open and can be retried', (
    tester,
  ) async {
    await _setSize(tester, const Size(390, 800));
    final duplicate = _chapter(
      'Ch 1',
      2,
      key: 'ch1',
      duplicateGroup: 'chapter:dup',
      duplicateKeys: const ['folder:copy'],
    );
    final manga = _manga([duplicate]);
    var calls = 0;
    await _openSheet(
      tester,
      manga,
      onHideDuplicate: (item, chapter) async {
        calls++;
        if (calls == 1) {
          return OperationFailure(
            OperationAttempt('mutation'),
            'mutation',
            StateError('failed'),
            StackTrace.current,
            reason: FailureReason.writeRejected,
          );
        }
        return const Applied(null);
      },
    );

    Future<void> hide() async {
      await tester.tap(find.byKey(const ValueKey('manga-chapter-menu-0')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('manga-chapter-hide-action-0')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Hide'));
      await tester.pumpAndSettle();
    }

    await hide();
    expect(calls, 1);
    expect(
      find.byKey(const ValueKey('manga-chapter-sheet-title')),
      findsOneWidget,
    );
    expect(
      find.text('The operation could not be completed. Try again.'),
      findsOneWidget,
    );

    await hide();
    expect(calls, 2);
    expect(
      find.byKey(const ValueKey('manga-chapter-sheet-title')),
      findsNothing,
    );
  });
}
