import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/anime_repository.dart';
import '../data/services/metadata_source.dart';
import '../domain/anime.dart';
import 'metadata_provider.dart';
import 'repositories_provider.dart';
import 'settings_provider.dart';

typedef AnimeMetadataFetcher = Future<MetadataDetails?> Function(String title);

/// Auto-match a title using the active Anime source. Failures return null so
/// callers keep already saved metadata.
final animeMetadataFetcherProvider = Provider<AnimeMetadataFetcher>((ref) {
  final registry = ref.watch(metadataRegistryProvider);
  final sourceId = ref.watch(
    settingsProvider.select((settings) => settings.animeMetadataSource),
  );
  return (title) async {
    try {
      final source = registry.resolve(sourceId);
      final candidates = await source.search(MetadataKind.anime, title);
      if (candidates.isEmpty) return null;
      final normalized = normalizeMetadataTitle(title);
      final best = candidates.firstWhere(
        (candidate) => [
          candidate.title,
          ...candidate.alternativeTitles,
        ].any((name) => normalizeMetadataTitle(name) == normalized),
        orElse: () => candidates.first,
      );
      return await source.fetchDetails(MetadataKind.anime, best.externalId);
    } catch (_) {
      return null;
    }
  };
});

class AnimeMetadataController {
  const AnimeMetadataController(this._repository, this._registry);

  final AnimeRepository _repository;
  final MetadataRegistry _registry;

  List<MetadataSource> get sources => _registry.sources.toList(growable: false);

  Future<List<MetadataCandidate>> search(
    String query, {
    required String sourceId,
  }) async {
    try {
      return await _registry
          .resolve(sourceId)
          .search(MetadataKind.anime, query);
    } catch (_) {
      return const [];
    }
  }

  Future<Anime?> selectCandidate(
    Anime anime,
    MetadataCandidate candidate,
  ) async {
    try {
      final details = await _registry
          .resolve(candidate.source)
          .fetchDetails(MetadataKind.anime, candidate.externalId);
      if (details == null) return null;
      final applied = await _repository.applyMetadata(
        anime.id,
        details,
        replaceCover: true,
      );
      if (!applied) return null;
      return await _repository.getAnimeById(anime.id);
    } catch (_) {
      return null;
    }
  }
}

final animeMetadataProvider = Provider<AnimeMetadataController>((ref) {
  return AnimeMetadataController(
    ref.watch(animeRepoProvider),
    ref.watch(metadataRegistryProvider),
  );
});
