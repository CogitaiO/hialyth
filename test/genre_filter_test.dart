import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/services/genre_facets.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/library/genre_filter_button.dart';
import 'package:nekaido_pre/providers/genre_filter_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'genre facets keep exact trimmed labels, counts and source coverage',
    () {
      final data = buildGenreFacets(const [
        GenreFacetItem(
          genres: [' Action ', 'Drama', 'Action', '', '  '],
          source: 'shikimori',
        ),
        GenreFacetItem(genres: ['action', 'Action'], source: 'anilist'),
        GenreFacetItem(genres: [], source: 'jikan'),
        GenreFacetItem(genres: ['Drama'], source: 'anilist'),
      ]);
      expect(data.genres.map((entry) => (entry.label, entry.count)).toList(), [
        ('Action', 2),
        ('Drama', 2),
        ('action', 1),
      ]);
      expect(data.noGenresCount, 1);
      expect(data.sources, ['shikimori', 'anilist']);
      expect(data.hasMixedSources, isTrue);

      const selection = GenreSelection(genres: {'action'}, noGenres: true);
      expect(selection.matches(['Action']), isFalse);
      expect(selection.matches(['action']), isTrue);
      expect(selection.matches([]), isTrue);
      expect(const GenreSelection().matches(['']), isTrue);
      expect(
        const GenreSelection(genres: {'Drama'}).matches(['Action']),
        isFalse,
      );
    },
  );

  test(
    'anime genre selection filters alongside search and stays independent',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final animes = [
        Anime()
          ..id = 1
          ..title = 'Action One'
          ..genres = ['Action']
          ..status = AnimeStatus.watching
          ..customCollections = ['Fav'],
        Anime()
          ..id = 2
          ..title = 'Drama Two'
          ..genres = ['Drama', 'Action']
          ..status = AnimeStatus.watching,
        Anime()
          ..id = 3
          ..title = 'Plain Three'
          ..status = AnimeStatus.planned,
        Anime()
          ..id = 4
          ..title = 'Action Four'
          ..genres = ['Action']
          ..status = AnimeStatus.completed,
      ];
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          libraryProvider.overrideWith((ref) => Stream.value(animes)),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(filteredAnimeProvider, (_, _) {});
      addTearDown(sub.close);
      await container.read(libraryProvider.future);

      expect(container.read(filteredAnimeProvider).map((a) => a.id), [
        4,
        1,
        2,
        3,
      ]);

      container
          .read(selectedAnimeGenresProvider.notifier)
          .toggleGenre('Action');
      expect(container.read(filteredAnimeProvider).map((a) => a.id), [4, 1, 2]);
      expect(container.read(selectedMangaGenresProvider).isEmpty, isTrue);

      container.read(selectedSidebarIndexProvider.notifier).select(1);
      expect(container.read(filteredAnimeProvider).map((a) => a.id), [1, 2]);

      container.read(searchQueryProvider.notifier).setQuery('two');
      expect(container.read(filteredAnimeProvider).map((a) => a.id), [2]);

      container.read(searchQueryProvider.notifier).setQuery('');
      container.read(selectedSidebarIndexProvider.notifier).select(0);
      container.read(selectedAnimeGenresProvider.notifier).toggleGenre('Drama');
      expect(container.read(filteredAnimeProvider).map((a) => a.id), [4, 1, 2]);
      container.read(selectedAnimeGenresProvider.notifier).clear();
      container.read(selectedAnimeGenresProvider.notifier).toggleNoGenres();
      expect(container.read(filteredAnimeProvider).map((a) => a.id), [3]);

      container.read(selectedSidebarIndexProvider.notifier).select(5);
      container.read(selectedCollectionProvider.notifier).select('Fav');
      container.read(selectedAnimeGenresProvider.notifier).clear();
      expect(container.read(filteredAnimeProvider).map((a) => a.id), [1]);
    },
  );

  testWidgets(
    'anime toolbar filter opens shared sheet and drives badge state',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final animes = [
        Anime()
          ..id = 1
          ..title = 'One'
          ..genres = ['Action', 'Drama']
          ..metadataSource = 'shikimori',
        Anime()
          ..id = 2
          ..title = 'Two'
          ..genres = ['Action']
          ..metadataSource = 'anilist',
        Anime()
          ..id = 3
          ..title = 'Three',
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            libraryProvider.overrideWith((ref) => Stream.value(animes)),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Center(child: AnimeGenreFilterButton())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('library-genre-filter-badge')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey('library-genre-filter-button')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('genre-filter-sheet')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('genre-filter-mixed-warning')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('genre-filter-Action')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('genre-filter-no-genres')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('genre-filter-close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('library-genre-filter-badge')),
        findsOneWidget,
      );
      expect(find.text('2'), findsOneWidget);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(
        tester.getSemantics(find.byType(IconButton)).tooltip,
        '2 genre filters active',
      );
      semantics.dispose();
    },
  );
}
