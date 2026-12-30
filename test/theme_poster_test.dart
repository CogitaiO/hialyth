import 'package:nekaido_pre/widgets/details_actions.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/anime_details/dialogs/collection_dialog.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/left_control_panel.dart';
import 'package:nekaido_pre/presentation/manga/manga_chapter_sheet.dart';
import 'package:nekaido_pre/providers/color_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_palette.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/media_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends Fake implements AnimeRepository {
  final addedCollections = <(int, String)>[];

  @override
  Stream<List<Anime>> watchLibrary() =>
      Stream<List<Anime>>.value(const <Anime>[]);

  @override
  Future<OperationOutcome<bool>> addToCollection(int id, String name) async {
    addedCollections.add((id, name));
    return const Applied(true);
  }
}

double _contrast(Color a, Color b) {
  final high = a.computeLuminance() > b.computeLuminance()
      ? a.computeLuminance()
      : b.computeLuminance();
  final low = a.computeLuminance() > b.computeLuminance()
      ? b.computeLuminance()
      : a.computeLuminance();
  return (high + .05) / (low + .05);
}

Anime _anime(int id, {Color? poster, String? cover}) => Anime()
  ..id = id
  ..title = poster == null ? 'Neutral Title' : 'Poster Title'
  ..status = AnimeStatus.planned
  ..ambientColorValue = poster?.toARGB32()
  ..coverUrl = cover
  ..episodePaths = const ['/anime/ep1.mkv'];

Manga _manga() {
  final chapter = MangaChapter.from(
    title: 'Ch 1',
    source: '/library/Poster/Ch 1',
    stableKey: 'folder:Poster/Ch 1',
    pages: [MangaPage.image(source: '/library/Poster/Ch 1/01.png')],
  );
  return Manga()
    ..id = 1
    ..sourceKey = '/library::Poster'
    ..title = 'Poster Manga'
    ..rootPath = '/library'
    ..relativePath = 'Poster'
    ..currentChapterKey = chapter.stableKey
    ..currentPage = 0
    ..chapters = [chapter];
}

void _mockWindowManager() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('window_manager'),
    (call) async => false,
  );
  addTearDown(
    () => messenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      null,
    ),
  );
}

Future<SharedPreferences> _prefs() async {
  SharedPreferences.setMockInitialValues({
    'pref_discord': false,
    'has_seen_vpn_warning': true,
  });
  return SharedPreferences.getInstance();
}

Future<void> _mountDetails(
  WidgetTester tester,
  Anime anime,
  _Repo repo,
  SharedPreferences prefs, {
  Color appAccent = const Color(0xFF4ADE80),
}) async {
  _mockWindowManager();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        animeRepoProvider.overrideWithValue(repo),
        animeDetailsProvider(anime.id)
            .overrideWith((ref) => Stream.value(anime)),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(accent: appAccent),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AnimeDetailsScreen(animeId: anime.id, heroTag: 'theme-test'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _mountCard(
  WidgetTester tester,
  Anime anime,
  _Repo repo,
  SharedPreferences prefs, {
  Color appAccent = const Color(0xFF4ADE80),
  String? coverSource,
  Color? resolvedCoverColor,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      key: ValueKey(anime.id),
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        animeRepoProvider.overrideWithValue(repo),
        animeDetailsProvider(anime.id)
            .overrideWith((ref) => Stream.value(anime)),
        if (coverSource != null && resolvedCoverColor != null)
          artworkColorProvider(coverSource)
              .overrideWith((ref) async => resolvedCoverColor),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(accent: appAccent),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(child: AnimeCard(anime: anime)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('App artwork theme', () {
    test('uses poster color, neutral fallback and tinted menu surfaces', () {
      const poster = Color(0xFFD9383A);
      final posterTheme = AppTheme.artwork(poster);
      final neutralTheme = AppTheme.artwork(null);
      final base = AppThemeExtension.dark();

      expect(posterTheme.colorScheme.primary, poster);
      expect(neutralTheme.colorScheme.primary, AppPalette.neutralAccent);
      expect(
        neutralTheme.colorScheme.primary,
        isNot(AppPalette.fallbackAccent),
      );

      for (final theme in [posterTheme, neutralTheme]) {
        expect(theme.scaffoldBackgroundColor, AppSurfaces.base);
        expect(theme.appTheme.cardSurface, isNot(base.cardSurface));
        expect(theme.appTheme.container, isNot(base.container));
        expect(theme.appTheme.containerHigh, isNot(base.containerHigh));
        expect(
          theme.appTheme.container.computeLuminance(),
          greaterThan(base.container.computeLuminance()),
        );
        expect(
          theme.appTheme.containerHigh.computeLuminance(),
          greaterThan(base.containerHigh.computeLuminance()),
        );
        expect(theme.popupMenuTheme.color, theme.appTheme.containerHigh);
        expect(theme.dialogTheme.backgroundColor, theme.appTheme.containerHigh);
        expect(
          theme.bottomSheetTheme.modalBackgroundColor,
          theme.appTheme.containerHigh,
        );
        expect(
          theme.bottomSheetTheme.backgroundColor,
          theme.appTheme.containerHigh,
        );
        expect(
          _contrast(theme.appTheme.textPrimary, theme.appTheme.containerHigh),
          greaterThanOrEqualTo(4.5),
        );
      }
      expect(
        posterTheme.appTheme.containerHigh,
        isNot(neutralTheme.appTheme.containerHigh),
      );
      expect(
        posterTheme.appTheme.container,
        isNot(neutralTheme.appTheme.container),
      );
    });
  });

  testWidgets(
    'Anime Details menus and collection dialog inherit the poster theme',
    (tester) async {
      const poster = Color(0xFFD9383A);
      const appAccent = Color(0xFF4ADE80);
      final anime = _anime(1, poster: poster);
      final repo = _Repo();
      final prefs = await _prefs();
      await _mountDetails(tester, anime, repo, prefs, appAccent: appAccent);

      final posterTheme = AppTheme.artwork(poster);
      final detailsContext = tester.element(find.byType(LeftControlPanel));
      expect(Theme.of(detailsContext).colorScheme.primary, poster);
      expect(
        Theme.of(detailsContext).appTheme.containerHigh,
        posterTheme.appTheme.containerHigh,
      );
      expect(Theme.of(detailsContext).colorScheme.primary, isNot(appAccent));
      final menu = tester.widget<PopupMenuButton<DetailsOption>>(
        find.byKey(const ValueKey('anime-details-more')),
      );
      expect(menu.color, AppSurfaces.artworkMenu(poster));

      await tester.tap(find.byTooltip('Collection'));
      await tester.pumpAndSettle();
      final dialog = find.byType(CollectionDialog);
      expect(dialog, findsOneWidget);
      final dialogContext = tester.element(dialog);
      expect(Theme.of(dialogContext).colorScheme.primary, poster);
      expect(
        Theme.of(dialogContext).appTheme.containerHigh,
        posterTheme.appTheme.containerHigh,
      );
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
        posterTheme.appTheme.containerHigh,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'title surfaces without poster use the neutral theme and neutral dialog',
    (tester) async {
      final anime = _anime(2);
      final repo = _Repo();
      final prefs = await _prefs();
      await _mountDetails(tester, anime, repo, prefs);

      final neutralTheme = AppTheme.artwork(null);
      final detailsContext = tester.element(find.byType(LeftControlPanel));
      expect(
        Theme.of(detailsContext).colorScheme.primary,
        AppPalette.neutralAccent,
      );
      expect(
        Theme.of(detailsContext).appTheme.containerHigh,
        neutralTheme.appTheme.containerHigh,
      );

      await tester.tap(find.byTooltip('Collection'));
      await tester.pumpAndSettle();
      final dialogContext = tester.element(find.byType(CollectionDialog));
      expect(
        Theme.of(dialogContext).colorScheme.primary,
        AppPalette.neutralAccent,
      );
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
        neutralTheme.appTheme.containerHigh,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('anime poster has no buttons and opens details before playback', (
    tester,
  ) async {
    _mockWindowManager();
    final anime = _anime(1, poster: const Color(0xFF2B6CB0));
    await _mountCard(tester, anime, _Repo(), await _prefs());
    final card = find.byType(AnimeCard);
    expect(
      find.descendant(of: card, matching: find.byType(IconButton)),
      findsNothing,
    );
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byType(AnimeDetailsScreen), findsOneWidget);
    expect(
      find.byKey(const ValueKey('anime-details-continue')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('anime-details-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('anime-gallery-cover')), findsOneWidget);
    expect(find.byKey(const ValueKey('anime-metadata-action')), findsOneWidget);
  });

  testWidgets(
    'anime card action sheet and collection dialog take poster color and neutral fallback',
    (tester) async {
      const poster = Color(0xFF2B6CB0);
      final repo = _Repo();
      final prefs = await _prefs();
      final anime = _anime(3, poster: poster);
      await _mountCard(tester, anime, repo, prefs);
      final posterTheme = AppTheme.artwork(poster);

      await tester.longPress(find.byType(AnimeCard));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('media-action-sheet'));
      expect(sheet, findsOneWidget);
      final sheetContext = tester.element(sheet);
      expect(Theme.of(sheetContext).colorScheme.primary, poster);
      expect(
        tester
            .widget<Material>(
              find.byKey(const ValueKey('artwork-sheet-surface')),
            )
            .color,
        posterTheme.appTheme.containerHigh,
      );

      await tester.tap(find.byKey(const ValueKey('anime-action-collection')));
      await tester.pumpAndSettle();
      final dialog = find.byType(CollectionDialog);
      expect(dialog, findsOneWidget);
      final dialogContext = tester.element(dialog);
      expect(Theme.of(dialogContext).colorScheme.primary, poster);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
        posterTheme.appTheme.containerHigh,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Without cached poster color or cover, the sheet and dialog go neutral.
      final neutralRepo = _Repo();
      final neutralAnime = _anime(4);
      await _mountCard(tester, neutralAnime, neutralRepo, prefs);
      await tester.longPress(find.byType(AnimeCard));
      await tester.pumpAndSettle();
      final neutralSheet = find.byKey(const ValueKey('media-action-sheet'));
      expect(
        Theme.of(tester.element(neutralSheet)).colorScheme.primary,
        AppPalette.neutralAccent,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'uncached anime card cover source resolves action sheet and collection theme',
    (tester) async {
      const poster = Color(0xFFD9383A);
      final repo = _Repo();
      final prefs = await _prefs();
      final anime = _anime(5, cover: '/cover.png');
      await _mountCard(
        tester,
        anime,
        repo,
        prefs,
        coverSource: '/cover.png',
        resolvedCoverColor: poster,
      );
      final posterTheme = AppTheme.artwork(poster);

      await tester.longPress(find.byType(AnimeCard));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('media-action-sheet'));
      expect(sheet, findsOneWidget);
      expect(Theme.of(tester.element(sheet)).colorScheme.primary, poster);
      expect(
        tester
            .widget<Material>(
              find.byKey(const ValueKey('artwork-sheet-surface')),
            )
            .color,
        posterTheme.appTheme.containerHigh,
      );

      await tester.tap(find.byKey(const ValueKey('anime-action-collection')));
      await tester.pumpAndSettle();
      final dialogContext = tester.element(find.byType(CollectionDialog));
      expect(Theme.of(dialogContext).colorScheme.primary, poster);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
        posterTheme.appTheme.containerHigh,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('manga chapter sheet uses cover accent and neutral fallback', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const poster = Color(0xFF7C3AED);
    final manga = _manga();
    Color? accent = poster;
    String? source;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          artworkColorProvider('/dynamic.cover')
              .overrideWith((ref) async => poster),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(accent: const Color(0xFF4ADE80)),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showMangaChapterSheet(
                  context,
                  manga,
                  artworkColor: accent,
                  artworkSource: source,
                ),
                child: const Text('Open chapters'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open chapters'));
    await tester.pumpAndSettle();

    final title = find.byKey(const ValueKey('manga-chapter-sheet-title'));
    expect(title, findsOneWidget);
    final posterTheme = AppTheme.artwork(poster);
    final sheetContext = tester.element(title);
    expect(Theme.of(sheetContext).colorScheme.primary, poster);
    expect(
      Theme.of(sheetContext).appTheme.containerHigh,
      posterTheme.appTheme.containerHigh,
    );
    expect(
      tester
          .widget<Material>(find.byKey(const ValueKey('artwork-sheet-surface')))
          .color,
      posterTheme.appTheme.containerHigh,
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(title, findsNothing);

    accent = null;
    await tester.tap(find.text('Open chapters'));
    await tester.pumpAndSettle();
    final neutralTheme = AppTheme.artwork(null);
    final neutralContext = tester.element(
      find.byKey(const ValueKey('manga-chapter-sheet-title')),
    );
    expect(
      Theme.of(neutralContext).colorScheme.primary,
      AppPalette.neutralAccent,
    );
    expect(
      Theme.of(neutralContext).appTheme.containerHigh,
      neutralTheme.appTheme.containerHigh,
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    source = '/dynamic.cover';
    await tester.tap(find.text('Open chapters'));
    await tester.pumpAndSettle();
    final dynamicContext = tester.element(
      find.byKey(const ValueKey('manga-chapter-sheet-title')),
    );
    expect(Theme.of(dynamicContext).colorScheme.primary, poster);
    expect(
      tester
          .widget<Material>(find.byKey(const ValueKey('artwork-sheet-surface')))
          .color,
      posterTheme.appTheme.containerHigh,
    );
    expect(tester.takeException(), isNull);
  });
}
