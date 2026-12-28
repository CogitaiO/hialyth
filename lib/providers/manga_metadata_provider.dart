import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/manga_repository.dart';
import '../data/services/manga_cover_cache.dart';
import '../data/services/manga_image_limits.dart';
import '../data/services/manga_metadata_service.dart';
import '../data/services/metadata_source.dart';
import '../data/services/metadata_request.dart';
import '../domain/manga.dart';
import 'manga_provider.dart';
import 'metadata_provider.dart';
import 'settings_provider.dart';

export '../data/services/manga_metadata_service.dart' show cleanMangaTitle;

final mangaMetadataServiceProvider = Provider<MangaMetadataService>((ref) {
  final service = MangaMetadataService(
    registry: ref.watch(metadataRegistryProvider),
    client: ref.watch(metadataHttpClientProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Outcome of [MangaMetadataController.lookup].
class MangaLookupResult {
  const MangaLookupResult({
    required this.query,
    this.manga,
    this.issue,
    this.candidates = const [],
  });

  /// Cleaned local title used for lookup and manual search fallback.
  final String query;

  /// Applied manga when a unique exact result was selected.
  final Manga? manga;
  final MetadataFailure? issue;

  /// Candidates waiting for manual selection when [manga] is null.
  final List<MangaMetadataCandidate> candidates;

  bool get applied => manga != null;

  bool get needsManualSelection => manga == null && candidates.isNotEmpty;

  bool get failed => manga == null && candidates.isEmpty;
}

final mangaMetadataProvider = Provider<MangaMetadataController>((ref) {
  return MangaMetadataController(
    repository: ref.watch(mangaRepoProvider),
    service: ref.watch(mangaMetadataServiceProvider),
    coverCache: MangaCoverCache(ref.watch(mangaCoverDirectoryProvider)),
    sourceId: ref.watch(
      settingsProvider.select((settings) => settings.mangaMetadataSource),
    ),
  );
});

/// Coordinates optional metadata enrichment with local caching. Failures never
/// clear already cached metadata, and local files/cover.* are never touched.
class MangaMetadataController {
  MangaMetadataController({
    required this._repository,
    required MangaMetadataService service,
    required this._coverCache,
    String sourceId = 'shikimori',
  }) : _service = service,
       sourceId = service.preferredSource(sourceId);

  final MangaRepository _repository;
  final MangaMetadataService _service;
  final MangaCoverCache _coverCache;
  final String sourceId;

  List<MetadataSource> get sources => _service.sources;

  Future<List<MangaMetadataCandidate>> search(
    String query, {
    String? sourceId,
    MetadataRequest? request,
  }) => _service.search(
    query,
    sourceId: sourceId ?? this.sourceId,
    request: request,
  );

  /// Searches by the local title and applies a single exact/high-confidence
  /// result. Ambiguous or missing matches return null so the UI can open manual
  /// search and selection.
  Future<Manga?> autoLookup(Manga manga) async {
    final result = await lookup(manga);
    return result.manga;
  }

  Future<MangaLookupResult> lookup(
    Manga manga, {
    MetadataRequest? request,
  }) async {
    final query = cleanMangaTitle(manga.title);
    final job = request ?? MetadataRequest();
    try {
      final candidates = await search(query, request: job);
      if (candidates.isEmpty) {
        return MangaLookupResult(
          query: query,
          issue: const MetadataFailure(MetadataReason.empty),
        );
      }
      final exact = exactMetadataMatches(candidates, [
        query,
        ...manga.alternativeTitles.map(cleanMangaTitle),
      ]);
      if (exact.length != 1 ||
          (manga.hasMetadata &&
              (manga.metadataSource != exact.single.source ||
                  manga.externalId != exact.single.externalId))) {
        return MangaLookupResult(query: query, candidates: candidates);
      }
      return await selectCandidate(manga, exact.single, request: job);
    } catch (error) {
      return MangaLookupResult(query: query, issue: metadataFailure(error));
    }
  }

  Future<MangaLookupResult> selectCandidate(
    Manga manga,
    MangaMetadataCandidate candidate, {
    MetadataRequest? request,
  }) async {
    final query = cleanMangaTitle(manga.title);
    final job = request ?? MetadataRequest();
    try {
      final metadata = await _service.fetchDetails(
        candidate.externalId,
        sourceId: candidate.source,
        request: job,
      );
      final result = await applyMetadata(manga, metadata, job);
      return MangaLookupResult(
        query: query,
        manga: result.manga,
        issue: result.coverFailed
            ? const MetadataFailure(MetadataReason.coverUnavailable)
            : null,
      );
    } catch (error) {
      return MangaLookupResult(query: query, issue: metadataFailure(error));
    }
  }

  Future<MangaMetadataWrite> applyMetadata(
    Manga manga,
    MangaMetadata metadata,
    MetadataRequest request,
  ) async {
    String? cachedCoverPath;
    var url = metadata.coverUrl;
    var coverFailed = false;
    if (url != null && url.isNotEmpty) {
      final bytes = await request.read(() => _service.downloadCover(url));
      if (bytes != null && await _decodes(bytes)) {
        request.check();
        // The same URL can serve new artwork. A rejected DB update must
        // leave the bytes referenced by the previous record intact.
        final key = '${_coverKey(metadata)}|${bytes.length}|${getCrc32(bytes)}';
        cachedCoverPath = await _coverCache.store(key, bytes);
      }
      coverFailed = cachedCoverPath == null;
    }
    final previous = manga.metadataCoverCachePath;
    if (cachedCoverPath == null &&
        previous != null &&
        manga.metadataSource == metadata.source &&
        manga.externalId == metadata.externalId &&
        File(previous).parent.path == _coverCache.directory.path) {
      try {
        if (await _decodes(await readMangaFile(File(previous)))) {
          cachedCoverPath = previous;
          url = manga.metadataCoverUrl;
        }
      } on MangaImageException {
        // A previous cache entry may predate the current byte limit.
      } on FileSystemException {
        // A missing old cache file cannot be used as a fallback.
      }
    }
    request.check();
    final updated = await saveMetadata(
      metadata.source,
      () => _repository.updateMetadata(
        manga.id,
        expected: manga,
        description: metadata.description.isEmpty ? null : metadata.description,
        genres: metadata.genres,
        alternativeTitles: metadata.alternativeTitles,
        author: metadata.author,
        status: metadata.status.isEmpty ? null : metadata.status,
        year: metadata.year,
        metadataSource: metadata.source,
        externalId: metadata.externalId,
        metadataCoverUrl: url,
        metadataCoverCachePath: cachedCoverPath,
        metadataUpdatedAt: DateTime.now(),
      ),
    );
    if (coverFailed) {
      reportMetadataIssue(
        metadata.source,
        'cover',
        MetadataReason.coverUnavailable,
      );
    }
    return (manga: updated!, coverFailed: coverFailed);
  }

  Future<bool> _decodes(Uint8List bytes) async {
    try {
      checkMangaImage(bytes);
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 1,
        targetHeight: 1,
      );
      try {
        (await codec.getNextFrame()).image.dispose();
        return true;
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return false;
    }
  }

  String _coverKey(MangaMetadata metadata) =>
      'metadata|${metadata.source}|${metadata.externalId}|${metadata.coverUrl ?? ''}';
}
