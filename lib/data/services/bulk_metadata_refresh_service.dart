import '../repositories/anime_repository.dart';
import '../repositories/manga_repository.dart';
import '../../domain/anime.dart';
import '../../domain/manga.dart';
import 'genre_facets.dart';
import 'metadata_source.dart';
import 'manga_metadata_service.dart';

enum BulkRefreshScope { anime, manga }

enum BulkRefreshMode { missingMetadata, missingGenres, all }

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
  });

  final int total;
  final int updated;
  final int skipped;
  final int failed;
  final int ambiguous;
  final bool cancelled;

  int get processed => updated + skipped + failed + ambiguous;
}

typedef BulkMangaApplier = Future<Manga?> Function(
  Manga manga,
  MetadataDetails details,
);
typedef BulkAnimeApplier = Future<bool> Function(
  Anime anime,
  MetadataDetails details, {
  required bool replaceCover,
});

/// Explicit bulk metadata refresh with cooperative cancellation. Ambiguous or
/// unmatched titles are never written; existing saved metadata stays intact.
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
  }) => switch (scope) {
    BulkRefreshScope.anime => _refreshAnime(
      mode: mode,
      sourceId: sourceId,
      isCancelled: isCancelled,
      onProgress: onProgress,
    ),
    BulkRefreshScope.manga => _refreshManga(
      mode: mode,
      sourceId: sourceId,
      isCancelled: isCancelled,
      onProgress: onProgress,
    ),
  };

  Future<BulkRefreshReport> _refreshAnime({
    required BulkRefreshMode mode,
    required String sourceId,
    required bool Function() isCancelled,
    required void Function(BulkRefreshProgress) onProgress,
  }) async {
    final items = await animeRepository.getAllAnimes();
    final source = registry.resolve(sourceId);
    var updated = 0, skipped = 0, failed = 0, ambiguous = 0;
    var processed = 0;
    var cancelled = false;
    onProgress(BulkRefreshProgress(processed: 0, total: items.length));
    for (final anime in items) {
      if (isCancelled()) {
        cancelled = true;
        break;
      }
      if (!_animeNeedsRefresh(anime, mode)) {
        skipped++;
        processed++;
        onProgress(
          BulkRefreshProgress(
            processed: processed,
            total: items.length,
            currentTitle: anime.title,
          ),
        );
        continue;
      }
      onProgress(
        BulkRefreshProgress(
          processed: processed,
          total: items.length,
          currentTitle: anime.title,
        ),
      );
      try {
        final candidates = await source.search(MetadataKind.anime, anime.title);
        if (isCancelled()) {
          cancelled = true;
          break;
        }
        if (candidates.isEmpty) {
          failed++;
        } else {
          final exact = _exactMatches(candidates, {
            anime.title,
            if (anime.scanTitle?.trim().isNotEmpty ?? false)
              anime.scanTitle!.trim(),
          });
          if (exact.length != 1) {
            ambiguous++;
          } else {
            final details = await source.fetchDetails(
              MetadataKind.anime,
              exact.single.externalId,
            );
            if (isCancelled()) {
              cancelled = true;
              break;
            }
            if (details == null) {
              failed++;
            } else {
              final applied = await applyAnime(
                anime,
                details,
                replaceCover: mode == BulkRefreshMode.all,
              );
              if (applied) {
                updated++;
              } else {
                failed++;
              }
            }
          }
        }
      } catch (_) {
        failed++;
      }
      processed++;
      onProgress(
        BulkRefreshProgress(
          processed: processed,
          total: items.length,
          currentTitle: anime.title,
        ),
      );
    }
    return BulkRefreshReport(
      total: items.length,
      updated: updated,
      skipped: skipped,
      failed: failed,
      ambiguous: ambiguous,
      cancelled: cancelled,
    );
  }

  Future<BulkRefreshReport> _refreshManga({
    required BulkRefreshMode mode,
    required String sourceId,
    required bool Function() isCancelled,
    required void Function(BulkRefreshProgress) onProgress,
  }) async {
    final items = await mangaRepository.getAllMangas();
    final source = registry.resolve(sourceId);
    var updated = 0, skipped = 0, failed = 0, ambiguous = 0;
    var processed = 0;
    var cancelled = false;
    onProgress(BulkRefreshProgress(processed: 0, total: items.length));
    for (final manga in items) {
      if (isCancelled()) {
        cancelled = true;
        break;
      }
      if (!_mangaNeedsRefresh(manga, mode)) {
        skipped++;
        processed++;
        onProgress(
          BulkRefreshProgress(
            processed: processed,
            total: items.length,
            currentTitle: manga.title,
          ),
        );
        continue;
      }
      onProgress(
        BulkRefreshProgress(
          processed: processed,
          total: items.length,
          currentTitle: manga.title,
        ),
      );
      try {
        final query = cleanMangaTitle(manga.title);
        final candidates = await source.search(MetadataKind.manga, query);
        if (isCancelled()) {
          cancelled = true;
          break;
        }
        if (candidates.isEmpty) {
          failed++;
        } else {
          final exact = _exactMatches(candidates, {
            query,
            ...manga.alternativeTitles.map(cleanMangaTitle),
          });
          if (exact.length != 1) {
            ambiguous++;
          } else {
            final details = await source.fetchDetails(
              MetadataKind.manga,
              exact.single.externalId,
            );
            if (isCancelled()) {
              cancelled = true;
              break;
            }
            if (details == null) {
              failed++;
            } else {
              final applied = await applyManga(manga, details);
              if (applied != null) {
                updated++;
              } else {
                failed++;
              }
            }
          }
        }
      } catch (_) {
        failed++;
      }
      processed++;
      onProgress(
        BulkRefreshProgress(
          processed: processed,
          total: items.length,
          currentTitle: manga.title,
        ),
      );
    }
    return BulkRefreshReport(
      total: items.length,
      updated: updated,
      skipped: skipped,
      failed: failed,
      ambiguous: ambiguous,
      cancelled: cancelled,
    );
  }

  bool _animeNeedsRefresh(Anime anime, BulkRefreshMode mode) => switch (mode) {
    BulkRefreshMode.missingMetadata => !anime.hasMetadata,
    BulkRefreshMode.missingGenres =>
      anime.hasMetadata && savedTrimmedGenres(anime.genres).isEmpty,
    BulkRefreshMode.all => true,
  };

  bool _mangaNeedsRefresh(Manga manga, BulkRefreshMode mode) => switch (mode) {
    BulkRefreshMode.missingMetadata => !manga.hasMetadata,
    BulkRefreshMode.missingGenres =>
      manga.hasMetadata && savedTrimmedGenres(manga.genres).isEmpty,
    BulkRefreshMode.all => true,
  };

  List<MetadataCandidate> _exactMatches(
    List<MetadataCandidate> candidates,
    Set<String> localNames,
  ) {
    final normalizedLocal = localNames
        .map(normalizeMetadataTitle)
        .where((name) => name.isNotEmpty)
        .toSet();
    if (normalizedLocal.isEmpty) return const [];
    return [
      for (final candidate in candidates)
        if ({
          candidate.title,
          ...candidate.alternativeTitles,
        }.map(normalizeMetadataTitle).any(normalizedLocal.contains))
          candidate,
    ];
  }
}
