import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/manga_repository.dart';
import '../data/services/manga_cover_cache.dart';
import '../data/services/manga_metadata_service.dart';
import '../data/services/metadata_source.dart';
import '../domain/manga.dart';
import 'manga_provider.dart';
import 'metadata_provider.dart';
import 'settings_provider.dart';

final mangaMetadataServiceProvider = Provider<MangaMetadataService>((ref) {
  final service = MangaMetadataService(
    registry: ref.watch(metadataRegistryProvider),
    client: ref.watch(metadataHttpClientProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Cleans a local folder-derived title for metadata search and exact matching:
/// drops bracketed release/noise tags, normalizes separators, and collapses
/// whitespace. Legitimate punctuation inside the series name is preserved.
String cleanMangaTitle(String value) {
  final cleaned = value
      .replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)'), ' ')
      .replaceAll(RegExp(r'[_]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return cleaned.isEmpty ? value.trim() : cleaned;
}

/// Outcome of [MangaMetadataController.lookup].
class MangaLookupResult {
  const MangaLookupResult({
    required this.query,
    this.manga,
    this.candidates = const [],
  });

  /// Cleaned local title used for lookup and manual search fallback.
  final String query;

  /// Applied manga when a unique exact result was selected.
  final Manga? manga;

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
    required this._service,
    required this._coverCache,
    this.sourceId = 'shikimori',
  });

  final MangaRepository _repository;
  final MangaMetadataService _service;
  final MangaCoverCache _coverCache;
  final String sourceId;

  List<MetadataSource> get sources => _service.sources;

  Future<List<MangaMetadataCandidate>> search(
    String query, {
    String? sourceId,
  }) async {
    try {
      return await _service.search(query, sourceId: sourceId ?? this.sourceId);
    } catch (_) {
      return const [];
    }
  }

  Future<MangaMetadata?> fetchBestMatch(
    String title, {
    String? sourceId,
  }) async {
    try {
      return await _service.fetchBestMatch(
        title,
        sourceId: sourceId ?? this.sourceId,
      );
    } catch (_) {
      return null;
    }
  }

  /// Searches by the local title and applies a single exact/high-confidence
  /// result. Ambiguous or missing matches return null so the UI can open manual
  /// search and selection.
  Future<Manga?> autoLookup(Manga manga) async {
    final result = await lookup(manga);
    return result.manga;
  }

  /// Resolves [manga] against Shikimori once for both automatic lookup and the
  /// details screen. Exact normalized title/alternative matches are applied
  /// automatically; ambiguity is returned so the UI can open manual selection
  /// with the cleaned local title already filled in.
  Future<MangaLookupResult> lookup(Manga manga) async {
    final query = cleanMangaTitle(manga.title);
    final candidates = await search(query);
    if (candidates.isEmpty) {
      return MangaLookupResult(query: query);
    }
    final exact = _exactMatches(manga, query, candidates);
    if (exact.length != 1) {
      return MangaLookupResult(query: query, candidates: candidates);
    }
    final updated = await selectCandidate(manga, exact.single);
    if (updated == null) {
      return MangaLookupResult(query: query);
    }
    return MangaLookupResult(query: query, manga: updated);
  }

  List<MangaMetadataCandidate> _exactMatches(
    Manga manga,
    String query,
    List<MangaMetadataCandidate> candidates,
  ) {
    final localNames = <String>{
      query,
      ...manga.alternativeTitles.map(cleanMangaTitle),
    }.map(_normalize).where((name) => name.isNotEmpty).toSet();
    if (localNames.isEmpty) return const [];
    return candidates.where((candidate) {
      final names = {
        candidate.title,
        ...candidate.alternativeTitles,
      }.map(_normalize);
      return names.any(localNames.contains);
    }).toList();
  }

  String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  Future<Manga?> selectCandidate(
    Manga manga,
    MangaMetadataCandidate candidate,
  ) async {
    MangaMetadata? metadata;
    try {
      metadata = await _service.fetchDetails(
        candidate.externalId,
        sourceId: candidate.source,
      );
    } catch (_) {
      metadata = null;
    }
    if (metadata == null) return null;
    return applyMetadata(manga, metadata);
  }

  Future<Manga?> applyMetadata(Manga manga, MangaMetadata metadata) async {
    String? cachedCoverPath;
    if (metadata.coverUrl != null && metadata.coverUrl!.isNotEmpty) {
      final bytes = await _service.downloadCover(metadata.coverUrl);
      if (bytes != null && bytes.isNotEmpty) {
        await _storeCover(metadata, bytes);
        cachedCoverPath = _coverCache.pathFor(_coverKey(metadata));
      } else if (manga.metadataCoverUrl == metadata.coverUrl) {
        cachedCoverPath = manga.metadataCoverCachePath;
      }
    } else {
      cachedCoverPath = manga.metadataCoverCachePath;
    }
    return _repository.updateMetadata(
      manga.id,
      description: metadata.description.isEmpty ? null : metadata.description,
      genres: metadata.genres,
      alternativeTitles: metadata.alternativeTitles,
      author: metadata.author,
      status: metadata.status.isEmpty ? null : metadata.status,
      year: metadata.year,
      metadataSource: metadata.source,
      externalId: metadata.externalId,
      metadataCoverUrl: metadata.coverUrl,
      metadataCoverCachePath: cachedCoverPath,
      metadataUpdatedAt: DateTime.now(),
    );
  }

  Future<void> _storeCover(MangaMetadata metadata, Uint8List bytes) async {
    await _coverCache.store(_coverKey(metadata), bytes);
  }

  String _coverKey(MangaMetadata metadata) =>
      'metadata|${metadata.source}|${metadata.externalId}|${metadata.coverUrl ?? ''}';
}
