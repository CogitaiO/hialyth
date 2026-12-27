import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories/anime_repository.dart';
import '../data/services/metadata_request.dart';
import '../data/services/metadata_source.dart';
import '../domain/anime.dart';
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

class AnimeMetadataController {
  const AnimeMetadataController(this._repository, this._registry);

  final AnimeRepository _repository;
  final MetadataRegistry _registry;

  List<MetadataSource> get sources => _registry.sources.toList(growable: false);

  Future<List<MetadataCandidate>> search(
    String query, {
    required String sourceId,
  }) => MetadataRequest().search(
    _registry.require(sourceId),
    MetadataKind.anime,
    query,
  );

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
  );
});
