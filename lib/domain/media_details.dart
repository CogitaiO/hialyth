import 'anime.dart';
import 'manga.dart';
import 'media_status.dart';

/// Read-only projection. IDs are local to the corresponding library; metadata
/// IDs are local to a source. Neither is a cross-library key on its own.
class MediaDetails {
  MediaDetails.anime(Anime anime)
    : isManga = false,
      id = anime.id,
      title = anime.title,
      source = anime.boundSource,
      externalId = anime.boundExternalId,
      cover = anime.coverUrl,
      status = switch (anime.status) {
        AnimeStatus.planned => MediaStatus.planned,
        AnimeStatus.watching => MediaStatus.active,
        AnimeStatus.completed => MediaStatus.completed,
        AnimeStatus.dropped => MediaStatus.dropped,
      },
      collections = List.unmodifiable(anime.customCollections);

  MediaDetails.manga(Manga manga, {this.cover})
    : isManga = true,
      id = manga.id,
      title = manga.title,
      source = manga.metadataSource,
      externalId = manga.externalId,
      status = manga.libraryStatus,
      collections = List.unmodifiable(manga.customCollections);

  final bool isManga;
  final int id;
  final String title;
  final String? source;
  final String? externalId;
  final String? cover;
  final MediaStatus status;
  final List<String> collections;
}
