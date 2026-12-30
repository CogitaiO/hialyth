import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/anime_repository.dart';
import '../data/services/media_metadata_lookup.dart';
import '../data/services/metadata_request.dart';
import '../data/services/metadata_source.dart';
import '../domain/anime.dart';
import '../domain/media_details.dart';
import 'metadata_provider.dart';
import 'repositories_provider.dart';
import 'settings_provider.dart';

typedef AnimeMetadataFetcher = Future<MetadataDetails?> Function(
  String title,
  MetadataRequest request,
);

/// A null match means the site returned no results.
final animeMetadataFetcherProvider = Provider<AnimeMetadataFetcher>((ref) {
  final registry = ref.watch(metadataRegistryProvider);
  final sourceId = ref.watch(
    settingsProvider.select((settings) => settings.animeMetadataSource),
  );
  final active = <MetadataRequest>{};
  ref.onDispose(() {
    for (final request in active) {
      request.cancel();
    }
  });
  return (title, request) async {
    active.add(request);
    try {
      return await request.match(
        registry.resolve(sourceId),
        MetadataKind.anime,
        title,
      );
    } finally {
      active.remove(request);
    }
  };
});

/// Outcome of [AnimeMetadataController.lookup].
class AnimeLookupResult {
  const AnimeLookupResult({
    required this.query,
    this.anime,
    this.issue,
    this.candidates = const [],
  });

  /// Local title used for lookup and manual search fallback.
  final String query;

  /// Target of the successful write. The live library supplies updated fields.
  final Anime? anime;
  final MetadataFailure? issue;

  /// Candidates waiting for manual selection when [anime] is null.
  final List<MetadataCandidate> candidates;

  bool get applied => anime != null;

  bool get needsManualSelection => anime == null && candidates.isNotEmpty;

  bool get failed => anime == null && candidates.isEmpty;
}

class AnimeMetadataController {
  const AnimeMetadataController(
    this._repository,
    this._registry, {
    this.defaultSourceId,
  });

  final AnimeRepository _repository;
  final MetadataRegistry _registry;
  final String? defaultSourceId;

  String get sourceId => _registry.resolve(defaultSourceId).id;

  List<MetadataSource> get sources => _registry.sources.toList(growable: false);

  Future<List<MetadataCandidate>> search(
    String query, {
    required String sourceId,
    MetadataRequest? request,
  }) => (request ?? MetadataRequest()).search(
    _registry.require(sourceId),
    MetadataKind.anime,
    query,
  );

  /// Refreshes the linked source entry by its source and external ID when
  /// possible. Existing bindings are never replaced automatically: when a
  /// title is linked elsewhere or the result is ambiguous, candidates are
  /// returned so the UI can ask for manual selection.
  Future<AnimeLookupResult> lookup(
    Anime anime, {
    MetadataRequest? request,
  }) async {
    final job = request ?? MetadataRequest();
    final query = anime.title.trim();
    try {
      final result = await resolveMediaMetadata(
        media: MediaDetails.anime(anime),
        query: query,
        aliases: [if (anime.scanTitle != null) anime.scanTitle!],
        sources: sources,
        search: () => search(query, sourceId: sourceId, request: job),
      );
      final match = result.match;
      if (match == null) {
        return AnimeLookupResult(query: query, candidates: result.choices);
      }
      await selectCandidate(anime, match, job);
      return AnimeLookupResult(query: query, anime: anime);
    } catch (error) {
      return AnimeLookupResult(query: query, issue: metadataFailure(error));
    }
  }

  Future<void> selectCandidate(
    Anime anime,
    MetadataCandidate candidate,
    MetadataRequest request,
  ) async {
    final details = await request.details(
      _registry.require(candidate.source),
      MetadataKind.anime,
      candidate.externalId,
    );
    request.check();
    await saveMetadata(
      details.source,
      () => _repository.applyMetadata(
        anime.id,
        details,
        expected: anime,
        replaceCover: true,
      ),
    );
  }
}

final animeMetadataProvider = Provider<AnimeMetadataController>((ref) {
  return AnimeMetadataController(
    ref.watch(animeRepoProvider),
    ref.watch(metadataRegistryProvider),
    defaultSourceId: ref.watch(
      settingsProvider.select((settings) => settings.animeMetadataSource),
    ),
  );
});
