import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/bulk_metadata_refresh_service.dart';
import 'package:nekaido_pre/data/services/metadata_request.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/providers/bulk_refresh_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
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

class _Source implements MetadataSource {
  _Source({required this.searchResults, required this.details});

  @override
  String get id => 'anilist';
  @override
  String get displayName => 'AniList';

  final Map<String, List<MetadataCandidate>> searchResults;
  final Map<String, MetadataDetails?> details;
  final queries = <String>[];
  final offline = <String>{};
  final fetched = <String>[];

  @override
  Future<List<MetadataCandidate>> search(
    MetadataKind kind,
    String query,
  ) async {
    queries.add(query);
    if (offline.contains(query)) {
      throw const MetadataFailure(MetadataReason.offline);
    }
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

class _FlakyAnime extends Anime {
  _FlakyAnime(String value) {
    title = value;
  }

  bool fail = true;

  @override
  bool get hasMetadata {
    if (fail) throw StateError('private database detail');
    return super.hasMetadata;
  }
}

class _Call {
  _Call({
    required this.scope,
    required this.mode,
    required this.sourceId,
    required this.isCancelled,
    required this.onProgress,
    required this.onRequest,
  });

  final BulkRefreshScope scope;
  final BulkRefreshMode mode;
  final String sourceId;
  final bool Function() isCancelled;
  final void Function(BulkRefreshProgress) onProgress;
  final void Function(MetadataRequest)? onRequest;
}

class _FakeService extends Fake implements BulkMetadataRefreshService {
  _FakeService(this.handler);

  final Future<BulkRefreshReport> Function(_Call call) handler;
  final calls = <_Call>[];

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
    final call = _Call(
      scope: scope,
      mode: mode,
      sourceId: sourceId,
      isCancelled: isCancelled,
      onProgress: onProgress,
      onRequest: onRequest,
    );
    calls.add(call);
    return handler(call);
  }
}

BulkMetadataRefreshService _realService({
  required _Source source,
  required List<Anime> animes,
  required Future<bool> Function(
    Anime anime,
    MetadataDetails details, {
    required bool replaceCover,
  })
  applyAnime,
  List<Manga> mangas = const [],
}) {
  return BulkMetadataRefreshService(
    animeRepository: _AnimeRepo(animes),
    mangaRepository: _MangaRepo(mangas),
    registry: MetadataRegistry(source, const []),
    applyAnime: applyAnime,
    applyManga: (manga, details, request) async {
      manga.metadataSource = details.source;
      manga.externalId = details.externalId;
      return (manga: manga, coverFailed: false);
    },
  );
}

_Source _sourceFor(List<String> titles) {
  return _Source(
    searchResults: {
      for (final title in titles)
        title: [
          MetadataCandidate(source: 'anilist', externalId: title, title: title),
        ],
    },
    details: {
      for (final title in titles)
        title: MetadataDetails(
          source: 'anilist',
          externalId: title,
          title: title,
        ),
    },
  );
}

Finder _byKey(String key) => find.byKey(ValueKey(key));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'initial read failure retains scope and retries the original source',
    () async {
      SharedPreferences.setMockInitialValues({
        PreferencesStore.metadataAnimeSourceKey: 'shikimori',
      });
      final prefs = await SharedPreferences.getInstance();
      var attempt = 0;
      final fake = _FakeService((call) async {
        attempt++;
        if (attempt == 1) throw StateError('private storage path');
        call.onProgress(const BulkRefreshProgress(processed: 0, total: 2));
        return const BulkRefreshReport(
          total: 2,
          updated: 0,
          skipped: 2,
          failed: 0,
          ambiguous: 0,
          cancelled: false,
        );
      });
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          bulkRefreshServiceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(bulkRefreshProvider.notifier)
          .start(
            scope: BulkRefreshScope.anime,
            mode: BulkRefreshMode.missingGenres,
          );
      var state = container.read(bulkRefreshProvider);
      expect(state.running, isFalse);
      expect(state.scope, BulkRefreshScope.anime);
      expect(state.mode, BulkRefreshMode.missingGenres);
      expect(state.sourceId, 'shikimori');
      expect(state.error, MetadataReason.unknown);
      expect(state.errorStage, BulkRefreshFailureStage.initialRead);
      expect(state.processed, 0);
      expect(state.total, 0);
      expect(state.canRetry, isTrue);
      expect(fake.calls, hasLength(1));
      expect(fake.calls.single.sourceId, 'shikimori');

      await container
          .read(settingsProvider.notifier)
          .updateAnimeMetadataSource('anilist');
      expect(container.read(settingsProvider).animeMetadataSource, 'anilist');

      await container.read(bulkRefreshProvider.notifier).retry();
      state = container.read(bulkRefreshProvider);
      expect(fake.calls, hasLength(2));
      expect(fake.calls.last.scope, BulkRefreshScope.anime);
      expect(fake.calls.last.mode, BulkRefreshMode.missingGenres);
      expect(fake.calls.last.sourceId, 'shikimori');
      expect(container.read(settingsProvider).animeMetadataSource, 'anilist');
      expect(state.error, isNull);
      expect(state.report?.skipped, 2);
      expect(state.hasFinished, isTrue);
    },
  );

  test(
    'outer failure retains counts and retry continues remaining titles',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final source = _sourceFor(['First', 'Second', 'Third']);
      final second = _FlakyAnime('Second')..id = 2;
      final animes = [
        Anime()
          ..id = 1
          ..title = 'First',
        second,
        Anime()
          ..id = 3
          ..title = 'Third',
      ];
      final applied = <int>[];
      final service = _realService(
        source: source,
        animes: animes,
        applyAnime: (anime, details, {required replaceCover}) async {
          applied.add(anime.id);
          return true;
        },
      );
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          bulkRefreshServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(bulkRefreshProvider.notifier)
          .start(scope: BulkRefreshScope.anime, mode: BulkRefreshMode.all);
      var state = container.read(bulkRefreshProvider);
      expect(state.running, isFalse);
      expect(state.error, MetadataReason.unknown);
      expect(state.errorStage, BulkRefreshFailureStage.refresh);
      expect(state.scope, BulkRefreshScope.anime);
      expect(state.mode, BulkRefreshMode.all);
      expect(state.sourceId, 'anilist');
      expect(state.processed, 1);
      expect(state.total, 3);
      expect(state.canRetry, isTrue);
      expect(source.queries, ['First']);
      expect(applied, [1]);

      second.fail = false;
      animes.insert(0, animes.removeLast());
      animes.add(
        Anime()
          ..id = 4
          ..title = 'Added later',
      );
      await container.read(bulkRefreshProvider.notifier).retry();
      state = container.read(bulkRefreshProvider);
      expect(state.error, isNull);
      expect(state.processed, 3);
      expect(state.total, 3);
      expect(state.report?.total, 3);
      expect(state.report?.updated, 3);
      expect(state.report?.cancelled, isFalse);
      expect(source.queries, ['First', 'Second', 'Third']);
      expect(applied, [1, 2, 3]);
    },
  );

  test(
    'offline manga retry skips removed and already updated titles',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final source = _sourceFor(['First', 'Second', 'Third'])
        ..offline.addAll(['Second', 'Third']);
      final mangas = [
        for (final (id, name) in [(1, 'First'), (2, 'Second'), (3, 'Third')])
          Manga()
            ..id = id
            ..title = name,
      ];
      final service = _realService(
        source: source,
        animes: [],
        mangas: mangas,
        applyAnime: (_, _, {required replaceCover}) async =>
            fail('wrong scope'),
      );
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          bulkRefreshServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);
      final controller = container.read(bulkRefreshProvider.notifier);
      await controller.start(
        scope: BulkRefreshScope.manga,
        mode: BulkRefreshMode.all,
      );
      final failed = container.read(bulkRefreshProvider);
      expect(failed.report?.issues, {MetadataReason.offline: 2});
      expect(failed.canRetry, isTrue);
      source.offline.clear();
      mangas.removeAt(1);
      await controller.retry();
      final done = container.read(bulkRefreshProvider);
      expect(source.queries, ['First', 'Second', 'Third', 'Third']);
      expect(done.canRetry, isFalse);
      expect(done.report?.updated, 2);
      expect(done.report?.skipped, 1);
      expect(done.report?.issues, isEmpty);
      expect(done.processed, 3);
    },
  );

  test(
    'cancelled refresh retry continues only remaining titles and merges counts',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final source = _sourceFor(['First', 'Second', 'Third']);
      final animes = [
        Anime()
          ..id = 1
          ..title = 'First',
        Anime()
          ..id = 2
          ..title = 'Second',
        Anime()
          ..id = 3
          ..title = 'Third',
      ];
      final applied = <int>[];
      late ProviderContainer container;
      final service = _realService(
        source: source,
        animes: animes,
        applyAnime: (anime, details, {required replaceCover}) async {
          applied.add(anime.id);
          if (anime.id == 1) {
            container.read(bulkRefreshProvider.notifier).cancel();
          }
          return true;
        },
      );
      container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          bulkRefreshServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(bulkRefreshProvider.notifier)
          .start(scope: BulkRefreshScope.anime, mode: BulkRefreshMode.all);
      var state = container.read(bulkRefreshProvider);
      expect(state.report?.cancelled, isTrue);
      expect(state.processed, 1);
      expect(state.total, 3);
      expect(state.canRetry, isTrue);
      expect(source.queries, ['First']);
      expect(applied, [1]);

      await container.read(bulkRefreshProvider.notifier).retry();
      state = container.read(bulkRefreshProvider);
      expect(state.error, isNull);
      expect(state.report?.cancelled, isFalse);
      expect(state.report?.total, 3);
      expect(state.report?.updated, 3);
      expect(state.processed, 3);
      expect(source.queries, ['First', 'Second', 'Third']);
      expect(applied, [1, 2, 3]);
    },
  );

  testWidgets(
    'sheet shows safe localized outer failure and retries original source',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final prefs = await SharedPreferences.getInstance();
      var attempt = 0;
      final fake = _FakeService((call) async {
        attempt++;
        if (attempt == 1) {
          call.onProgress(
            const BulkRefreshProgress(
              processed: 1,
              total: 3,
              currentTitle: 'First title',
            ),
          );
          throw StateError('private /data/token');
        }
        return const BulkRefreshReport(
          total: 3,
          updated: 3,
          skipped: 0,
          failed: 0,
          ambiguous: 0,
          cancelled: false,
        );
      });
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
              body: Builder(
                builder: (context) => Center(
                  child: FilledButton(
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
      await tester.tap(_byKey('open-bulk-refresh'));
      await tester.pumpAndSettle();
      await tester.tap(_byKey('bulk-refresh-start'));
      await tester.pumpAndSettle();

      expect(find.text('Metadata refresh stopped'), findsOneWidget);
      expect(find.text('Stopped after 1 of 3'), findsOneWidget);
      expect(find.text('Unable to fetch metadata'), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(find.textContaining('/data/token'), findsNothing);
      expect(_byKey('bulk-refresh-retry'), findsOneWidget);
      expect(
        find.text(
          'Retry uses the original source for failed and unfinished titles only.',
        ),
        findsOneWidget,
      );

      await tester.tap(_byKey('bulk-refresh-retry'));
      await tester.pumpAndSettle();
      expect(fake.calls, hasLength(2));
      expect(fake.calls.last.scope, BulkRefreshScope.anime);
      expect(fake.calls.last.sourceId, 'anilist');
      expect(find.text('Metadata refresh complete'), findsOneWidget);
      expect(find.text('Updated: 3'), findsOneWidget);
    },
  );

  testWidgets('sheet localizes initial read failure and partial issue counts', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final prefs = await SharedPreferences.getInstance();
    var attempt = 0;
    final fake = _FakeService((call) async {
      attempt++;
      if (attempt == 1) throw StateError('raw failure');
      return const BulkRefreshReport(
        total: 4,
        updated: 1,
        skipped: 0,
        failed: 1,
        ambiguous: 1,
        cancelled: false,
        issues: {MetadataReason.empty: 1, MetadataReason.writeRejected: 1},
      );
    });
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
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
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
    await tester.tap(_byKey('open-bulk-refresh'));
    await tester.pumpAndSettle();
    await tester.tap(_byKey('bulk-refresh-start'));
    await tester.pumpAndSettle();

    expect(find.text('Unable to start metadata refresh'), findsOneWidget);
    expect(
      find.text(
        'Couldn’t read the library. Check storage access and try again.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('raw failure'), findsNothing);

    await tester.tap(_byKey('bulk-refresh-retry'));
    await tester.pumpAndSettle();
    expect(find.text('Some titles couldn’t be updated'), findsOneWidget);
    expect(_byKey('bulk-refresh-retry'), findsOneWidget);
    expect(find.text('Updated: 1'), findsOneWidget);
    expect(find.text('Failed: 1'), findsOneWidget);
    expect(find.text('Left unchanged (ambiguous): 1'), findsOneWidget);
    expect(_byKey('bulk-refresh-issue-empty'), findsOneWidget);
    expect(find.text('1 · No matches found.'), findsOneWidget);
    expect(_byKey('bulk-refresh-issue-writeRejected'), findsOneWidget);
    expect(
      find.text('1 · Could not save metadata. Check the title and retry.'),
      findsOneWidget,
    );
  });
}
