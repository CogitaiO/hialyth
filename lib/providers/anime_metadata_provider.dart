import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/services/shikimori_service.dart';
import '../data/services/metadata_source.dart';

typedef AnimeMetadataFetcher = Future<MetadataDetails?> Function(String title);

/// Network client used by Anime UI metadata actions. Tests override the
/// fetcher or service instead of instantiating HTTP clients in widgets.
final shikimoriServiceProvider = Provider<ShikimoriService>(
  (ref) => ShikimoriService(),
);

final animeMetadataFetcherProvider = Provider<AnimeMetadataFetcher>((ref) {
  final service = ref.watch(shikimoriServiceProvider);
  return service.fetchAnimeDetails;
});
