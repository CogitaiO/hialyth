import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/left_control_panel.dart';
import 'package:nekaido_pre/providers/anime_metadata_provider.dart';
import 'package:nekaido_pre/providers/metadata_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/artwork_monogram.dart';
import 'package:nekaido_pre/widgets/cover_image.dart';
import 'package:nekaido_pre/widgets/media_metadata_actions.dart';
import 'package:nekaido_pre/widgets/metadata_search_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _AnimeRepo extends Fake implements AnimeRepository {
  final applied =
      <
        ({int id, MetadataDetails details, Anime? expected, bool replaceCover})
      >[];

  @override
  Future<bool> applyMetadata(
    int id,
    MetadataDetails details, {
    Anime? expected,
    bool onlyIfMissing = false,
    bool replaceCover = false,
  }) async {
    applied.add((
      id: id,
      details: details,
      expected: expected,
      replaceCover: replaceCover,
    ));
    return true;
  }
}

class _FakeMetadataSource implements MetadataSource {
  _FakeMetadataSource(
    this.id,
    this.displayName, {
    this.candidates = const [],
    this.details = const [],
  });

  @override
  final String id;
  @override
  final String displayName;
  final List<MetadataCandidate> candidates;
  final List<MetadataDetails> details;
  final searches = <(MetadataKind, String)>[];
  final fetched = <(MetadataKind, String)>[];

  @override
  Future<List<MetadataCandidate>> search(
    MetadataKind kind,
    String query,
  ) async {
    searches.add((kind, query));
    return candidates;
  }

  @override
  Future<MetadataDetails?> fetchDetails(
    MetadataKind kind,
    String externalId,
  ) async {
    fetched.add((kind, externalId));
    for (final detail in details) {
      if (detail.externalId == externalId) return detail;
    }
    return null;
  }
}

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

Future<void> _setSurface(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shared metadata actions preserve id-prefixed keys', (
    tester,
  ) async {
    await _setSurface(tester, const Size(390, 800));
    for (final prefix in ['manga-metadata', 'anime-metadata']) {
      MediaMetadataAction? result;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: ValueKey('open-$prefix'),
                onPressed: () async {
                  result = await showMediaMetadataActions(
                    context,
                    idPrefix: prefix,
                    sourceName: 'Shikimori',
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(ValueKey('open-$prefix')));
      await tester.pumpAndSettle();
      final fetch = find.byKey(ValueKey('$prefix-fetch'));
      final search = find.byKey(ValueKey('$prefix-search'));
      expect(fetch, findsOneWidget);
      expect(search, findsOneWidget);
      expect(
        find.descendant(of: fetch, matching: find.byIcon(AppIcons.rescan)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: search, matching: find.byIcon(AppIcons.search)),
        findsOneWidget,
      );
      expect(find.text('Fetch automatically'), findsOneWidget);
      expect(find.text('Search manually'), findsOneWidget);
      await tester.tap(fetch);
      await tester.pumpAndSettle();
      expect(result, MediaMetadataAction.fetch);
    }
  });

  for (final kind in MetadataKind.values) {
    testWidgets(
      '${kind.name} search dialog selects sources and previews thumbnails',
      (tester) async {
        await _setSurface(tester, const Size(390, 800));
        final prefix = kind == MetadataKind.anime
            ? 'anime-metadata'
            : 'manga-metadata';
        final first = _FakeMetadataSource(
          'shikimori',
          'Shikimori',
          candidates: const [
            MetadataCandidate(
              source: 'shikimori',
              externalId: 'a1',
              title: 'Alpha Cover',
              coverUrl: 'https://shikimori.one/cover.png',
            ),
          ],
        );
        final second = _FakeMetadataSource(
          'anilist',
          'AniList',
          candidates: const [
            MetadataCandidate(
              source: 'anilist',
              externalId: 'b2',
              title: 'Beta Fallback',
            ),
          ],
        );
        final registry = MetadataRegistry(first, [second]);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              metadataRegistryProvider.overrideWithValue(registry),
              metadataPreviewProvider('https://shikimori.one/cover.png')
                  .overrideWith((ref) async => buildPng(width: 8, height: 12)),
            ],
            child: _app(
              Scaffold(
                body: MetadataSearchDialog(
                  idPrefix: prefix,
                  initialQuery: 'Local Title',
                  searchHint: kind == MetadataKind.anime
                      ? 'Anime title'
                      : 'Manga title',
                  sources: [first, second],
                  defaultSourceId: 'shikimori',
                  kind: kind,
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byKey(ValueKey('$prefix-search-submit')));
        await tester.pumpAndSettle();
        final firstTile = find.byKey(ValueKey('$prefix-candidate-a1'));
        expect(firstTile, findsOneWidget);
        final firstThumb = find.byKey(
          ValueKey('$prefix-candidate-thumbnail-a1'),
        );
        expect(firstThumb, findsOneWidget);
        expect(
          find.descendant(of: firstTile, matching: find.byType(CoverImage)),
          findsOneWidget,
        );

        await tester.tap(find.byKey(ValueKey('$prefix-source')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('AniList').last);
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('$prefix-source-hint')), findsOneWidget);
        expect(firstTile, findsNothing);
        expect(first.searches, [(kind, 'Local Title')]);

        await tester.tap(find.byKey(ValueKey('$prefix-search-submit')));
        await tester.pumpAndSettle();
        final secondTile = find.byKey(ValueKey('$prefix-candidate-b2'));
        expect(secondTile, findsOneWidget);
        final secondThumb = find.byKey(
          ValueKey('$prefix-candidate-thumbnail-b2'),
        );
        expect(secondThumb, findsOneWidget);
        expect(
          find.descendant(
            of: secondTile,
            matching: find.byType(ArtworkMonogram),
          ),
          findsOneWidget,
        );
        expect(second.searches, [(kind, 'Local Title')]);
      },
    );
  }

  test(
    'anime lookup refreshes linked source and id without searching',
    () async {
      final anime = Anime()
        ..id = 7
        ..title = 'Linked Anime'
        ..metadataSource = 'anilist'
        ..metadataExternalId = '101'
        ..coverUrl = 'manual.png'
        ..manualCover = true;
      final repo = _AnimeRepo();
      final shikimori = _FakeMetadataSource(
        'shikimori',
        'Shikimori',
        candidates: const [
          MetadataCandidate(
            source: 'shikimori',
            externalId: '1',
            title: 'Linked Anime',
          ),
        ],
      );
      final details = const MetadataDetails(
        source: 'anilist',
        externalId: '101',
        malId: 101,
        title: 'Linked Anime',
        genres: ['Drama'],
        description: 'Refreshed',
        coverUrl: 'source.png',
      );
      final anilist = _FakeMetadataSource(
        'anilist',
        'AniList',
        details: [details],
      );
      final controller = AnimeMetadataController(
        repo,
        MetadataRegistry(shikimori, [anilist]),
        defaultSourceId: 'shikimori',
      );
      final result = await controller.lookup(anime);
      expect(result.applied, isTrue);
      expect(shikimori.searches, isEmpty);
      expect(shikimori.fetched, isEmpty);
      expect(anilist.fetched, [(MetadataKind.anime, '101')]);
      expect(repo.applied.single.id, 7);
      expect(repo.applied.single.details, same(details));
      expect(repo.applied.single.expected, same(anime));
      expect(repo.applied.single.replaceCover, isTrue);
    },
  );

  test('anime lookup never replaces a binding automatically', () async {
    final anime = Anime()
      ..id = 8
      ..title = 'Bound Elsewhere'
      ..metadataSource = 'removed-source'
      ..metadataExternalId = '9';
    final repo = _AnimeRepo();
    final shikimori = _FakeMetadataSource(
      'shikimori',
      'Shikimori',
      candidates: const [
        MetadataCandidate(
          source: 'shikimori',
          externalId: '10',
          title: 'Bound Elsewhere',
        ),
      ],
      details: const [
        MetadataDetails(
          source: 'shikimori',
          externalId: '10',
          title: 'Bound Elsewhere',
        ),
      ],
    );
    final controller = AnimeMetadataController(
      repo,
      MetadataRegistry(shikimori, const []),
      defaultSourceId: 'shikimori',
    );
    final result = await controller.lookup(anime);
    expect(result.applied, isFalse);
    expect(result.needsManualSelection, isTrue);
    expect(result.candidates.single.externalId, '10');
    expect(shikimori.fetched, isEmpty);
    expect(repo.applied, isEmpty);
  });

  test(
    'anime lookup returns ambiguous candidates for manual selection',
    () async {
      final anime = Anime()
        ..id = 9
        ..title = 'Ambiguous';
      final repo = _AnimeRepo();
      final source = _FakeMetadataSource(
        'shikimori',
        'Shikimori',
        candidates: const [
          MetadataCandidate(
            source: 'shikimori',
            externalId: '1',
            title: 'Ambiguous',
          ),
          MetadataCandidate(
            source: 'shikimori',
            externalId: '2',
            title: 'Ambiguous',
          ),
        ],
      );
      final controller = AnimeMetadataController(
        repo,
        MetadataRegistry(source, const []),
        defaultSourceId: 'shikimori',
      );
      final result = await controller.lookup(anime);
      expect(result.applied, isFalse);
      expect(result.needsManualSelection, isTrue);
      expect(result.candidates.map((item) => item.externalId), ['1', '2']);
      expect(source.fetched, isEmpty);
      expect(repo.applied, isEmpty);
    },
  );

  testWidgets(
    'anime details menu opens shared metadata actions at all widths',
    (tester) async {
      await _setSurface(tester, const Size(500, 800));
      SharedPreferences.setMockInitialValues({
        PreferencesStore.seenVpnWarningKey: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final repo = _AnimeRepo();
      final shikimori = _FakeMetadataSource('shikimori', 'Shikimori');
      const selected = MetadataDetails(
        source: 'anilist',
        externalId: '51',
        title: 'The chosen title',
      );
      final anilist = _FakeMetadataSource(
        'anilist',
        'AniList',
        candidates: [selected],
        details: [selected],
      );
      final registry = MetadataRegistry(shikimori, [anilist]);
      for (final width in [200.0, 280.0]) {
        final anime = Anime()
          ..id = 11
          ..title = 'Details Anime'
          ..episodePaths = ['/anime/01.mkv'];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              animeRepoProvider.overrideWithValue(repo),
              metadataRegistryProvider.overrideWithValue(registry),
            ],
            child: _app(
              Scaffold(
                body: SingleChildScrollView(
                  child: SizedBox(
                    width: width,
                    child: LeftControlPanel(
                      anime: anime,
                      heroTag: 'poster',
                      showPoster: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(AppIcons.more));
        await tester.pumpAndSettle();
        final metadataItem = find.byKey(
          const ValueKey('anime-metadata-action'),
        );
        expect(metadataItem, findsOneWidget);
        await tester.tap(metadataItem);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('anime-metadata-fetch')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('anime-metadata-search')),
          findsOneWidget,
        );
        if (width == 200) {
          await tester.tapAt(const Offset(4, 4));
          await tester.pumpAndSettle();
          expect(repo.applied, isEmpty);
          continue;
        }
        await tester.tap(find.byKey(const ValueKey('anime-metadata-search')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('anime-metadata-source')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('AniList').last);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('anime-metadata-search-submit')),
        );
        await tester.pumpAndSettle();
        expect(repo.applied, isEmpty);
        await tester.tap(
          find.byKey(const ValueKey('anime-metadata-candidate-51')),
        );
        await tester.pumpAndSettle();
        expect(repo.applied.single.details, same(selected));
        expect(repo.applied.single.id, anime.id);
        expect(shikimori.searches, isEmpty);
      }
    },
  );
}
