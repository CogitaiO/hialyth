import '../repositories/anime_repository.dart';
import '../repositories/manga_repository.dart';
import '../../domain/anime.dart';
import '../../domain/manga.dart';
import '../../domain/media_details.dart';
import 'genre_facets.dart';
import 'metadata_request.dart';
import 'metadata_source.dart';
import 'manga_metadata_service.dart';

enum BulkRefreshScope { anime, manga }

enum BulkRefreshMode { missingMetadata, missingGenres, all }

/// One refresh operation, including explicit retries. Keep identities and
/// acknowledged counts, never stale repository snapshots or list offsets.
class BulkRefreshCheckpoint {
  Set<int>? _pending;
  int _total = 0;
  int _updated = 0;
  int _skipped = 0;
  int _ambiguous = 0;
  final _issues = <MetadataReason, int>{};
}

class BulkRefreshProgress {
  const BulkRefreshProgress({
    required this.processed,
    required this.total,
    this.currentTitle,
  });

  final int processed;
  final int total;
  final String? currentTitle;
}

class BulkRefreshReport {
  const BulkRefreshReport({
    required this.total,
    required this.updated,
    required this.skipped,
    required this.failed,
    required this.ambiguous,
    required this.cancelled,
    this.issues = const {},
  });

  final int total;
  final int updated;
  final int skipped;
  final int failed;
  final int ambiguous;
  final bool cancelled;
  final Map<MetadataReason, int> issues;

  int get processed =>
      updated +
      skipped +
      failed +
      ambiguous +
      (issues[MetadataReason.empty] ?? 0);
}

typedef BulkMangaApplier = Future<MangaMetadataWrite> Function(
  Manga manga,
  MetadataDetails details,
  MetadataRequest request,
);
typedef BulkAnimeApplier = Future<bool> Function(
  Anime anime,
  MetadataDetails details, {
  required bool replaceCover,
});

class BulkMetadataRefreshService {
  const BulkMetadataRefreshService({
    required this.animeRepository,
    required this.mangaRepository,
    required this.registry,
    required this.applyAnime,
    required this.applyManga,
  });

  final AnimeRepository animeRepository;
  final MangaRepository mangaRepository;
  final MetadataRegistry registry;
  final BulkAnimeApplier applyAnime;
  final BulkMangaApplier applyManga;

  Future<BulkRefreshReport> refresh({
    required BulkRefreshScope scope,
    required BulkRefreshMode mode,
    required String sourceId,
    required bool Function() isCancelled,
    required void Function(BulkRefreshProgress) onProgress,
    void Function(MetadataRequest)? onRequest,
    BulkRefreshCheckpoint? checkpoint,
  }) async {
    final source = registry.resolve(sourceId);
    final kind = scope == BulkRefreshScope.anime
        ? MetadataKind.anime
        : MetadataKind.manga;
    final List<Object> items = switch (scope) {
      BulkRefreshScope.anime => await animeRepository.getAllAnimes(),
      BulkRefreshScope.manga => await mangaRepository.getAllMangas(),
    };
    final job = checkpoint ?? BulkRefreshCheckpoint();
    int itemId(Object item) => switch (item) {
      Anime a => a.id,
      Manga m => m.id,
      _ => throw StateError('Unknown media kind'),
    };
    final byId = {for (final item in items) itemId(item): item};
    if (job._pending == null) {
      job._pending = byId.keys.toSet();
      job._total = byId.length;
    }
    final pending = job._pending!;
    var processed = job._total - pending.length;
    var failed = 0;
    var cancelled = false;
    final failures = <MetadataReason, int>{};
    void count(MetadataReason reason) =>
        job._issues.update(reason, (n) => n + 1, ifAbsent: () => 1);
    void progress(String? title) => onProgress(
      BulkRefreshProgress(
        processed: processed,
        total: job._total,
        currentTitle: title,
      ),
    );

    progress(null);
    for (final id in pending.toList()) {
      if (isCancelled()) {
        cancelled = true;
        break;
      }
      final item = byId[id];
      if (item == null) {
        // Removed between attempts: never substitute a newly added title.
        job._skipped++;
        pending.remove(id);
        processed++;
        progress(null);
        continue;
      }
      final (media, query, aliases, bound, genres) = switch (item) {
        Anime a => (
          MediaDetails.anime(a),
          a.title,
          [if (a.scanTitle != null) a.scanTitle!],
          a.hasMetadata,
          a.genres,
        ),
        Manga m => (
          MediaDetails.manga(m),
          cleanMangaTitle(m.title),
          m.alternativeTitles.map(cleanMangaTitle),
          m.hasMetadata,
          m.genres,
        ),
        _ => throw StateError('Unknown media kind'),
      };
      final needed = switch (mode) {
        BulkRefreshMode.missingMetadata => !bound,
        BulkRefreshMode.missingGenres =>
          bound && savedTrimmedGenres(genres).isEmpty,
        BulkRefreshMode.all => true,
      };
      var retryable = false;
      if (!needed) {
        job._skipped++;
      } else {
        progress(media.title);
        final request = MetadataRequest(isCancelled: isCancelled);
        onRequest?.call(request);
        try {
          // A bulk update explicitly targets the selected source. Reuse an
          // existing ID only within that source, even if the title changed.
          final linkedId = media.externalId?.trim();
          final details =
              media.source == source.id &&
                  linkedId != null &&
                  linkedId.isNotEmpty
              ? await request.details(source, kind, linkedId)
              : await request.match(source, kind, query, aliases: aliases);
          request.check();
          if (details == null) {
            count(MetadataReason.empty);
          } else {
            switch (item) {
              case Anime():
                await saveMetadata(
                  source.id,
                  () => applyAnime(
                    item,
                    details,
                    replaceCover: mode == BulkRefreshMode.all,
                  ),
                );
              case Manga():
                final result = await applyManga(item, details, request);
                if (result.coverFailed) count(MetadataReason.coverUnavailable);
            }
            job._updated++;
          }
        } catch (error) {
          final reason = metadataFailure(error).reason;
          if (reason == MetadataReason.cancelled) {
            cancelled = true;
            break;
          } else if (reason == MetadataReason.ambiguous) {
            job._ambiguous++;
          } else {
            retryable = true;
            failures.update(reason, (n) => n + 1, ifAbsent: () => 1);
            failed++;
          }
        }
      }
      if (!retryable) pending.remove(id);
      processed++;
      progress(media.title);
    }
    return BulkRefreshReport(
      total: job._total,
      updated: job._updated,
      skipped: job._skipped,
      failed: failed,
      ambiguous: job._ambiguous,
      cancelled: cancelled || isCancelled(),
      issues: {...job._issues, ...failures},
    );
  }
}
