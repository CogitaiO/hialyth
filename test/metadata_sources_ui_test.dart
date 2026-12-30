import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_metadata_service.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_metadata_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/providers/metadata_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/media_card.dart';
import 'package:nekaido_pre/widgets/metadata_search_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _AnimeRepo extends Fake implements AnimeRepository {
  _AnimeRepo(this.items);

  final List<Anime> items;
  final applied = <MetadataDetails>[];

  @override
  Stream<List<Anime>> watchLibrary() => Stream.value(items);

  @override
  Future<Anime?> getAnimeById(int id) async =>
      items.where((item) => item.id == id).firstOrNull;

  @override
  Future<bool> applyMetadata(
    int id,
    MetadataDetails details, {
    Anime? expected,
    bool onlyIfMissing = false,
    bool replaceCover = false,
  }) async {
    applied.add(details);
    return true;
  }
}

class _MangaRepo extends Fake implements MangaRepository {
  _MangaRepo(this.items);

  final List<Manga> items;
  bool unavailable = false;

  @override
  Stream<List<Manga>> watchLibrary() => unavailable
      ? Stream.error(StateError('private database details'))
      : Stream.value(items);
}

class _FakeMetadataSource implements MetadataSource {
  _FakeMetadataSource(
    this.id,
    this.displayName, {
    this.candidates = const [],
    this.details,
  });

  @override
  final String id;
  @override
  final String displayName;
  final List<MetadataCandidate> candidates;
  final MetadataDetails? details;
  int searchCalls = 0;
  int fetchCalls = 0;
  final queries = <String>[];
  Completer<void>? gate;
  Object? failure;

  @override
  Future<List<MetadataCandidate>> search(
    MetadataKind kind,
    String query,
  ) async {
    searchCalls++;
    queries.add(query);
    if (gate != null) await gate!.future;
    if (failure case final error?) throw error;
    return candidates;
  }

  @override
  Future<MetadataDetails?> fetchDetails(
    MetadataKind kind,
    String externalId,
  ) async {
    fetchCalls++;
    return details?.externalId == externalId ? details : null;
  }
}

MetadataRegistry _fakeRegistry({
  required _FakeMetadataSource shikimori,
  required _FakeMetadataSource anilist,
}) => MetadataRegistry(shikimori, [anilist]);

Future<void> _setDesktopSize(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'source and query changes discard late replies and failures can retry',
    (tester) async {
      await _setDesktopSize(tester, const Size(320, 640));
      final first = _FakeMetadataSource(
        'a',
        'First',
        candidates: const [
          MetadataCandidate(source: 'a', externalId: '1', title: 'Old result'),
        ],
      )..gate = Completer<void>();
      final second = _FakeMetadataSource(
        'b',
        'Second',
        candidates: const [
          MetadataCandidate(
            source: 'b',
            externalId: '2',
            title: 'Current result',
          ),
        ],
      )..gate = Completer<void>();
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.3),
              ),
              child: MetadataSearchDialog(
                idPrefix: 'test',
                initialQuery: 'Test',
                searchHint: 'Title',
                sources: [first, second],
                defaultSourceId: 'a',
                kind: MetadataKind.anime,
              ),
            ),
          ),
        ),
      );
      final submit = find.byKey(const ValueKey('test-search-submit'));
      await tester.tap(submit);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('test-source')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Second').last);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pump();
      first.gate!.complete();
      await tester.pump();
      expect(find.text('Old result'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'New');
      second.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Current result'), findsNothing);
      second.failure = const SocketException('private');
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.textContaining('Check your connection'), findsOneWidget);
      expect(find.textContaining('Nothing found'), findsNothing);
      second.failure = null;
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Current result'), findsOneWidget);
      expect(second.queries, ['Test', 'New', 'New']);
    },
  );

  test(
    'metadata source defaults preserve legacy installs and reset lineage',
    () async {
      SharedPreferences.setMockInitialValues({});
      var prefs = await SharedPreferences.getInstance();
      var store = PreferencesStore(prefs);
      expect(store.readAnimeMetadataSource(), 'anilist');
      expect(store.readMangaMetadataSource(), 'anilist');
      await store.ensureMetadataSourceDefaults();
      expect(
        prefs.getString(PreferencesStore.metadataAnimeSourceKey),
        'anilist',
      );
      expect(
        prefs.getString(PreferencesStore.metadataMangaSourceKey),
        'anilist',
      );
      expect(
        prefs.getString(PreferencesStore.metadataDefaultSourceKey),
        'anilist',
      );
      await store.writeAnimeMetadataSource('jikan');
      expect(store.readAnimeMetadataSource(), 'jikan');
      await store.resetCategory(PreferenceCategory.integrations);
      expect(store.readAnimeMetadataSource(), 'anilist');

      SharedPreferences.setMockInitialValues({
        PreferencesStore.discordRpcKey: true,
      });
      prefs = await SharedPreferences.getInstance();
      store = PreferencesStore(prefs);
      expect(store.readAnimeMetadataSource(), 'shikimori');
      expect(store.readMangaMetadataSource(), 'shikimori');
      await store.ensureMetadataSourceDefaults();
      expect(
        prefs.getString(PreferencesStore.metadataDefaultSourceKey),
        'shikimori',
      );
      expect(
        prefs.getString(PreferencesStore.metadataAnimeSourceKey),
        'shikimori',
      );
      expect(
        prefs.getString(PreferencesStore.metadataMangaSourceKey),
        'shikimori',
      );
      await prefs.setString(PreferencesStore.metadataAnimeSourceKey, 'unknown');
      expect(store.readAnimeMetadataSource(), 'shikimori');
      await store.resetCategory(PreferenceCategory.integrations);
      expect(store.readMangaMetadataSource(), 'shikimori');
    },
  );

  testWidgets(
    'Integrations switches sources after confirming and never refreshes titles',
    (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('window_manager'), (
            call,
          ) async {
            return [
                  'isMaximized',
                  'isFullScreen',
                  'isAlwaysOnTop',
                ].contains(call.method)
                ? false
                : null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('window_manager'),
              null,
            ),
      );
      await _setDesktopSize(tester, const Size(1280, 720));
      SharedPreferences.setMockInitialValues({
        PreferencesStore.seenVpnWarningKey: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final a1 = Anime()
        ..id = 1
        ..title = 'One'
        ..metadataSource = 'shikimori'
        ..metadataExternalId = '1';
      final a2 = Anime()
        ..id = 2
        ..title = 'Two'
        ..shikimoriId = 2;
      final a3 = Anime()
        ..id = 3
        ..title = 'Three';
      final animeRepo = _AnimeRepo([a1, a2, a3]);
      final mangaRepo = _MangaRepo([]);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            animeRepoProvider.overrideWithValue(animeRepo),
            mangaRepoProvider.overrideWithValue(mangaRepo),
          ],
          child: _app(const SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Integrations').first);
      await tester.pumpAndSettle();

      expect(find.text('Metadata sources'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-tabs-strip')), findsNothing);
      expect(
        find.byKey(const ValueKey('metadata-source-anime')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('metadata-source-manga')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('metadata-sources-note')),
        findsOneWidget,
      );

      Future<void> pickSource(String fieldKey, String sourceName) async {
        await tester.tap(find.byKey(ValueKey(fieldKey)));
        await tester.pumpAndSettle();
        await tester.tap(find.text(sourceName).last);
        await tester.pumpAndSettle();
      }

      await pickSource('metadata-source-anime', 'AniList');
      expect(find.text('Switch Anime metadata source?'), findsOneWidget);
      expect(
        find.textContaining('2 titles keep their current metadata sources'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(prefs.getString(PreferencesStore.metadataAnimeSourceKey), isNull);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('metadata-source-anime')),
          matching: find.text('Shikimori'),
        ),
        findsOneWidget,
      );

      await pickSource('metadata-source-anime', 'AniList');
      await tester.tap(
        find.byKey(const ValueKey('metadata-source-switch-confirm')),
      );
      await tester.pumpAndSettle();
      expect(
        prefs.getString(PreferencesStore.metadataAnimeSourceKey),
        'anilist',
      );
      expect(animeRepo.applied, isEmpty);
      expect(a1.metadataSource, 'shikimori');
      expect(a2.shikimoriId, 2);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('metadata-source-anime')),
          matching: find.text('AniList'),
        ),
        findsOneWidget,
      );

      await pickSource('metadata-source-manga', 'Jikan');
      expect(
        find.byKey(const ValueKey('metadata-source-switch-dialog')),
        findsNothing,
      );
      expect(prefs.getString(PreferencesStore.metadataMangaSourceKey), 'jikan');
      mangaRepo.unavailable = true;
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SettingsScreen)),
        listen: false,
      );
      container.invalidate(mangaLibraryProvider);
      await pickSource('metadata-source-manga', 'AniList');
      expect(
        find.textContaining('Could not check the library'),
        findsOneWidget,
      );
      expect(find.textContaining('private database details'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(prefs.getString(PreferencesStore.metadataMangaSourceKey), 'jikan');
    },
  );

  testWidgets('Anime manual search can switch source and apply that source', (
    tester,
  ) async {
    await _setDesktopSize(tester, const Size(390, 800));
    SharedPreferences.setMockInitialValues({
      PreferencesStore.seenVpnWarningKey: true,
    });
    final prefs = await SharedPreferences.getInstance();
    final anime = Anime()
      ..id = 7
      ..title = 'Local Test'
      ..coverUrl = 'old.png'
      ..episodePaths = ['/anime/1.mkv'];
    final repo = _AnimeRepo([anime]);
    final shikimori = _FakeMetadataSource(
      'shikimori',
      'Shikimori',
      candidates: const [
        MetadataCandidate(
          source: 'shikimori',
          externalId: '55',
          title: 'Shikimori Match',
        ),
      ],
    );
    final anilistDetails = const MetadataDetails(
      source: 'anilist',
      externalId: '101',
      malId: 101,
      title: 'AniList Match',
      genres: ['Drama'],
      description: 'Clean summary',
      coverUrl: 'new.png',
    );
    final anilist = _FakeMetadataSource(
      'anilist',
      'AniList',
      candidates: const [
        MetadataCandidate(
          source: 'anilist',
          externalId: '101',
          title: 'AniList Match',
        ),
      ],
      details: anilistDetails,
    );
    final registry = _fakeRegistry(shikimori: shikimori, anilist: anilist);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          animeRepoProvider.overrideWithValue(repo),
          metadataRegistryProvider.overrideWithValue(registry),
        ],
        child: _app(
          Scaffold(
            body: Center(
              child: SizedBox(width: 170, child: AnimeCard(anime: anime)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(AnimeCard));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('anime-action-metadata-search')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Search Shikimori'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('anime-metadata-source-hint')),
      findsNothing,
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey('anime-metadata-search-field')),
          )
          .decoration
          ?.hintText,
      'Anime title',
    );
    await tester.tap(
      find.byKey(const ValueKey('anime-metadata-search-submit')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('anime-metadata-candidate-55')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('anime-metadata-source')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AniList').last);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('anime-metadata-source-hint')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('anime-metadata-candidate-55')),
      findsNothing,
    );
    await tester.tap(
      find.byKey(const ValueKey('anime-metadata-search-submit')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('anime-metadata-candidate-101')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Metadata updated'), findsOneWidget);
    expect(repo.applied.single.source, 'anilist');
    expect(repo.applied.single.genres, ['Drama']);
    expect(repo.applied.single.coverUrl, 'new.png');
    expect(prefs.getString(PreferencesStore.metadataAnimeSourceKey), isNull);
  });

  test('Manga applies a manual candidate from its selected source', () async {
    final temp = Directory.systemTemp.createTempSync('hialyth_m1_manual_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final repository = MemoryMangaRepository();
    final saved = (await repository.reconcileScan('/library', [
      Manga()
        ..sourceKey = '/library::Picked'
        ..title = 'Picked'
        ..rootPath = '/library'
        ..relativePath = 'Picked'
        ..chapters = [
          MangaChapter.from(
            title: 'Ch 1',
            source: '/library/Picked/Ch 1',
            stableKey: 'folder:Picked/Ch 1',
            pages: [MangaPage.image(source: '/library/Picked/Ch 1/1.jpg')],
          ),
        ],
    ])).single;
    final shikimori = _FakeMetadataSource(
      'shikimori',
      'Shikimori',
      candidates: const [
        MetadataCandidate(
          source: 'shikimori',
          externalId: '1',
          title: 'Shikimori Pick',
        ),
      ],
    );
    final anilist = _FakeMetadataSource(
      'anilist',
      'AniList',
      candidates: const [
        MetadataCandidate(
          source: 'anilist',
          externalId: '2',
          title: 'AniList Pick',
        ),
      ],
      details: const MetadataDetails(
        source: 'anilist',
        externalId: '2',
        title: 'AniList Pick',
        genres: ['Drama'],
      ),
    );
    final registry = _fakeRegistry(shikimori: shikimori, anilist: anilist);
    final service = MangaMetadataService(registry: registry);
    addTearDown(service.dispose);
    final controller = MangaMetadataController(
      repository: repository,
      service: service,
      coverCache: MangaCoverCache(Directory('${temp.path}/covers')),
      sourceId: 'shikimori',
    );
    final candidates = await controller.search('Picked', sourceId: 'anilist');
    final updated = (await controller.selectCandidate(
      saved,
      candidates.single,
    )).manga;
    expect(anilist.fetchCalls, 1);
    expect(shikimori.fetchCalls, 0);
    expect(updated!.metadataSource, 'anilist');
    expect(updated.externalId, '2');
    expect(updated.genres, ['Drama']);
  });
}
