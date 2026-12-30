import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/bulk_metadata_refresh_service.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/data/services/metadata_request.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/providers/bulk_refresh_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/bulk_refresh_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AnimeRepo extends Fake implements AnimeRepository {
  _AnimeRepo(this.items);
  final List<Anime> items;

  @override
  Future<List<Anime>> getAllAnimes() async => items;
}

class _MangaRepo extends Fake implements MangaRepository {
  _MangaRepo(this.items);
  final List<Manga> items;

  @override
  Future<List<Manga>> getAllMangas() async => items;
}

class _FakeSource implements MetadataSource {
  _FakeSource({
    required this.searchResults,
    required this.details,
    this.failSearch = const {},
  });

  @override
  String get id => 'anilist';
  @override
  String get displayName => 'AniList';

  final Map<String, List<MetadataCandidate>> searchResults;
  final Map<String, MetadataDetails?> details;
  final Set<String> failSearch;
  final queries = <String>[];
  final fetched = <String>[];

  @override
  Future<List<MetadataCandidate>> search(
    MetadataKind kind,
    String query,
  ) async {
    queries.add(query);
    if (failSearch.contains(query)) throw StateError('network');
    return searchResults[query] ?? const [];
  }

  @override
  Future<MetadataDetails?> fetchDetails(
    MetadataKind kind,
    String externalId,
  ) async {
    fetched.add(externalId);
    return details[externalId];
  }
}

BulkMetadataRefreshService _service({
  required _FakeSource source,
  required List<Anime> animes,
  List<Manga> mangas = const [],
  required Future<bool> Function(
    Anime anime,
    MetadataDetails details, {
    required bool replaceCover,
  })
  applyAnime,
  BulkMangaApplier? applyManga,
}) {
  return BulkMetadataRefreshService(
    animeRepository: _AnimeRepo(animes),
    mangaRepository: _MangaRepo(mangas),
    registry: MetadataRegistry(source, const []),
    applyAnime: applyAnime,
    applyManga:
        applyManga ??
        (manga, details, request) async {
          manga.metadataSource = details.source;
          manga.externalId = details.externalId;
          manga.metadataUpdatedAt = DateTime.now();
          return (manga: manga, coverFailed: false);
        },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'bulk refresh reuses a chosen ID within the active source for both kinds',
    () async {
      final source = _FakeSource(
        searchResults: {},
        details: {
          for (final id in ['12', '34'])
            id: MetadataDetails(
              source: 'anilist',
              externalId: id,
              title: 'Remote $id',
            ),
        },
      );
      final service = _service(
        source: source,
        animes: [
          Anime()
            ..id = 1
            ..title = 'Local show'
            ..metadataSource = source.id
            ..metadataExternalId = '12',
        ],
        mangas: [
          Manga()
            ..id = 1
            ..title = 'Local book'
            ..metadataSource = source.id
            ..externalId = '34',
        ],
        applyAnime: (_, _, {required replaceCover}) async => true,
      );
      for (final scope in [BulkRefreshScope.anime, BulkRefreshScope.manga]) {
        final report = await service.refresh(
          scope: scope,
          mode: BulkRefreshMode.all,
          sourceId: source.id,
          isCancelled: () => false,
          onProgress: (_) {},
        );
        expect(report.updated, 1);
      }
      expect(source.queries, isEmpty);
      expect(source.fetched, ['12', '34']);
    },
  );

  test(
    'bulk refresh missing metadata applies only a unique exact match',
    () async {
      final source = _FakeSource(
        searchResults: {
          'Unique': const [
            MetadataCandidate(
              source: 'anilist',
              externalId: '1',
              title: 'Unique',
            ),
          ],
          'Ambiguous': const [
            MetadataCandidate(
              source: 'anilist',
              externalId: '2',
              title: 'Ambiguous',
            ),
            MetadataCandidate(
              source: 'anilist',
              externalId: '3',
              title: 'Ambiguous',
            ),
          ],
        },
        details: {
          '1': const MetadataDetails(
            source: 'anilist',
            externalId: '1',
            title: 'Unique',
            genres: ['Action'],
          ),
        },
        failSearch: {'Broken'},
      );
      final animes = [
        Anime()
          ..id = 1
          ..title = 'Unique',
        Anime()
          ..id = 2
          ..title = 'Ambiguous',
        Anime()
          ..id = 3
          ..title = 'Nothing',
        Anime()
          ..id = 4
          ..title = 'Already'
          ..metadataSource = 'shikimori'
          ..metadataExternalId = '9',
        Anime()
          ..id = 5
          ..title = 'Broken',
      ];
      final applied = <(int, bool)>[];
      final service = _service(
        source: source,
        animes: animes,
        applyAnime: (anime, details, {required replaceCover}) async {
          applied.add((anime.id, replaceCover));
          return true;
        },
      );
      final report = await service.refresh(
        scope: BulkRefreshScope.anime,
        mode: BulkRefreshMode.missingMetadata,
        sourceId: 'anilist',
        isCancelled: () => false,
        onProgress: (_) {},
      );
      expect(report.total, 5);
      expect(report.updated, 1);
      expect(report.skipped, 1);
      expect(report.ambiguous, 1);
      expect(report.failed, 1);
      expect(report.issues[MetadataReason.empty], 1);
      expect(report.processed, 5);
      expect(report.cancelled, isFalse);
      expect(source.queries, ['Unique', 'Ambiguous', 'Nothing', 'Broken']);
      expect(applied, [(1, false)]);
      expect(animes[1].metadataSource, isNull);
      expect(animes[2].metadataSource, isNull);
    },
  );

  test(
    'bulk refresh missing genres and all modes select the right titles',
    () async {
      final source = _FakeSource(
        searchResults: {
          'Needs Genres': const [
            MetadataCandidate(
              source: 'anilist',
              externalId: '7',
              title: 'Needs Genres',
            ),
          ],
          'Has Genres': const [
            MetadataCandidate(
              source: 'anilist',
              externalId: '8',
              title: 'Has Genres',
            ),
          ],
          'No Metadata': const [
            MetadataCandidate(
              source: 'anilist',
              externalId: '9',
              title: 'No Metadata',
            ),
          ],
        },
        details: {
          '7': const MetadataDetails(
            source: 'anilist',
            externalId: '7',
            title: 'Needs Genres',
            genres: ['Drama'],
          ),
          '8': const MetadataDetails(
            source: 'anilist',
            externalId: '8',
            title: 'Has Genres',
            genres: ['Action'],
            coverUrl: 'new.png',
          ),
          '9': const MetadataDetails(
            source: 'anilist',
            externalId: '9',
            title: 'No Metadata',
            genres: ['Action'],
            coverUrl: 'new.png',
          ),
        },
      );
      final animes = [
        Anime()
          ..id = 1
          ..title = 'Needs Genres'
          ..metadataSource = 'shikimori'
          ..metadataExternalId = '1',
        Anime()
          ..id = 2
          ..title = 'Has Genres'
          ..metadataSource = 'shikimori'
          ..metadataExternalId = '2'
          ..genres = ['Action'],
        Anime()
          ..id = 3
          ..title = 'No Metadata',
      ];
      final applied = <(int, bool)>[];
      final service = _service(
        source: source,
        animes: animes,
        applyAnime: (anime, details, {required replaceCover}) async {
          applied.add((anime.id, replaceCover));
          return true;
        },
      );
      final missingGenres = await service.refresh(
        scope: BulkRefreshScope.anime,
        mode: BulkRefreshMode.missingGenres,
        sourceId: 'anilist',
        isCancelled: () => false,
        onProgress: (_) {},
      );
      expect(missingGenres.updated, 1);
      expect(missingGenres.skipped, 2);
      expect(source.queries, ['Needs Genres']);
      expect(applied, [(1, false)]);

      source.queries.clear();
      applied.clear();
      final all = await service.refresh(
        scope: BulkRefreshScope.anime,
        mode: BulkRefreshMode.all,
        sourceId: 'anilist',
        isCancelled: () => false,
        onProgress: (_) {},
      );
      expect(all.updated, 3);
      expect(all.skipped, 0);
      expect(source.queries, ['Needs Genres', 'Has Genres', 'No Metadata']);
      expect(applied, [(1, true), (2, true), (3, true)]);
    },
  );

  test(
    'bulk refresh manga handles ambiguity, empty results and cancellation',
    () async {
      final source = _FakeSource(
        searchResults: {
          'First': const [
            MetadataCandidate(
              source: 'anilist',
              externalId: '1',
              title: 'First',
            ),
          ],
          'Second': const [
            MetadataCandidate(
              source: 'anilist',
              externalId: '2',
              title: 'Other',
            ),
          ],
        },
        details: {
          '1': const MetadataDetails(
            source: 'anilist',
            externalId: '1',
            title: 'First',
            genres: ['Action'],
          ),
        },
      );
      final mangas = [
        Manga()
          ..id = 1
          ..sourceKey = '/library::First'
          ..title = 'First',
        Manga()
          ..id = 2
          ..sourceKey = '/library::Second'
          ..title = 'Second',
        Manga()
          ..id = 3
          ..sourceKey = '/library::Third'
          ..title = 'Third',
      ];
      final applied = <int>[];
      final service = _service(
        source: source,
        animes: const [],
        mangas: mangas,
        applyAnime: (_, _, {required replaceCover}) async => true,
        applyManga: (manga, details, request) async {
          applied.add(manga.id);
          manga.metadataSource = details.source;
          manga.externalId = details.externalId;
          return (manga: manga, coverFailed: false);
        },
      );
      var cancelled = false;
      final report = await service.refresh(
        scope: BulkRefreshScope.manga,
        mode: BulkRefreshMode.missingMetadata,
        sourceId: 'anilist',
        isCancelled: () => cancelled,
        onProgress: (progress) {
          if (progress.processed >= 1) cancelled = true;
        },
      );
      expect(report.cancelled, isTrue);
      expect(report.updated, 1);
      expect(report.processed, 1);
      expect(applied, [1]);
      expect(mangas[1].metadataSource, isNull);
      expect(source.queries, ['First']);
    },
  );

  testWidgets('bulk refresh sheet reports progress, cancellation and summary', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final fake = _FakeBulkService();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          bulkRefreshServiceProvider.overrideWithValue(fake),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => FilledButton(
                  key: const ValueKey('open-bulk-refresh'),
                  onPressed: () => showBulkRefreshSheet(
                    context,
                    scope: BulkRefreshScope.anime,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-bulk-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bulk-refresh-sheet')), findsOneWidget);
    expect(find.textContaining('AniList'), findsWidgets);
    expect(
      find.byKey(const ValueKey('bulk-refresh-mode-missing-metadata')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('bulk-refresh-mode-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('bulk-refresh-start')));
    await tester.pump();
    expect(fake.scopeSeen, BulkRefreshScope.anime);
    expect(fake.modeSeen, BulkRefreshMode.all);
    expect(fake.sourceIdSeen, 'anilist');
    expect(find.text('Refreshing 1 of 3'), findsOneWidget);
    expect(find.text('First title'), findsOneWidget);
    expect(find.byKey(const ValueKey('bulk-refresh-progress')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bulk-refresh-cancel')));
    await tester.pump();
    expect(fake.isCancelledFn(), isTrue);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<OutlinedButton>(
            find.byKey(const ValueKey('bulk-refresh-cancel')),
          )
          .onPressed,
      isNull,
    );
    fake.completer.complete(
      const BulkRefreshReport(
        total: 3,
        updated: 1,
        skipped: 0,
        failed: 1,
        ambiguous: 1,
        cancelled: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Metadata refresh cancelled'), findsOneWidget);
    expect(find.text('Updated: 1'), findsOneWidget);
    expect(find.text('Skipped: 0'), findsOneWidget);
    expect(find.text('Left unchanged (ambiguous): 1'), findsOneWidget);
    expect(find.text('Failed: 1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bulk-refresh-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bulk-refresh-sheet')), findsNothing);
  });
}

class _FakeBulkService extends Fake implements BulkMetadataRefreshService {
  final completer = Completer<BulkRefreshReport>();
  BulkRefreshScope? scopeSeen;
  BulkRefreshMode? modeSeen;
  String? sourceIdSeen;
  late bool Function() isCancelledFn;

  @override
  Future<BulkRefreshReport> refresh({
    required BulkRefreshScope scope,
    required BulkRefreshMode mode,
    required String sourceId,
    required bool Function() isCancelled,
    required void Function(BulkRefreshProgress) onProgress,
    void Function(MetadataRequest)? onRequest,
    BulkRefreshCheckpoint? checkpoint,
  }) {
    scopeSeen = scope;
    modeSeen = mode;
    sourceIdSeen = sourceId;
    isCancelledFn = isCancelled;
    onProgress(
      const BulkRefreshProgress(
        processed: 1,
        total: 3,
        currentTitle: 'First title',
      ),
    );
    return completer.future;
  }
}
