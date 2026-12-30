import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/services/genre_facets.dart';
import '../domain/manga.dart';

@immutable
class GenreSelection {
  const GenreSelection({this.genres = const {}, this.noGenres = false});

  final Set<String> genres;
  final bool noGenres;

  bool get isEmpty => genres.isEmpty && !noGenres;
  int get activeCount => genres.length + (noGenres ? 1 : 0);

  bool matches(Iterable<String> rawGenres) {
    if (isEmpty) return true;
    final saved = savedTrimmedGenres(rawGenres);
    if (noGenres && saved.isEmpty) return true;
    if (genres.isEmpty) return false;
    return saved.any(genres.contains);
  }

  @override
  bool operator ==(Object other) =>
      other is GenreSelection &&
      setEquals(genres, other.genres) &&
      noGenres == other.noGenres;

  @override
  int get hashCode => Object.hash(noGenres, Object.hashAllUnordered(genres));
}

class GenreSelectionNotifier extends Notifier<GenreSelection> {
  @override
  GenreSelection build() => const GenreSelection();

  void setSelection(GenreSelection selection) {
    state = selection;
  }

  void toggleGenre(String genre) {
    final next = {...state.genres};
    if (!next.remove(genre)) next.add(genre);
    state = GenreSelection(
      genres: Set.unmodifiable(next),
      noGenres: state.noGenres,
    );
  }

  void toggleNoGenres() {
    state = GenreSelection(genres: state.genres, noGenres: !state.noGenres);
  }

  void clear() {
    state = const GenreSelection();
  }
}

final selectedAnimeGenresProvider =
    NotifierProvider<GenreSelectionNotifier, GenreSelection>(
      GenreSelectionNotifier.new,
    );

final selectedMangaGenresProvider =
    NotifierProvider<GenreSelectionNotifier, GenreSelection>(
      GenreSelectionNotifier.new,
    );

GenreFacetData mangaGenreFacetsFrom(List<Manga> items) => buildGenreFacets(
  items.map(
    (manga) =>
        GenreFacetItem(genres: manga.genres, source: manga.metadataSource),
  ),
);

final mangaSearchQueryProvider =
    NotifierProvider<MangaSearchQueryNotifier, String>(
      MangaSearchQueryNotifier.new,
    );

class MangaSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) {
    state = value;
  }

  void clear() {
    state = '';
  }
}
