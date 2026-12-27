class GenreFacetItem {
  const GenreFacetItem({required this.genres, this.source});

  final List<String> genres;
  final String? source;
}

class GenreFacetEntry {
  const GenreFacetEntry({required this.label, required this.count});

  final String label;
  final int count;
}

class GenreFacetData {
  const GenreFacetData({
    required this.genres,
    required this.noGenresCount,
    required this.sources,
  });

  final List<GenreFacetEntry> genres;
  final int noGenresCount;
  final List<String> sources;

  bool get hasMixedSources => sources.length > 1;
}

/// Keeps saved genre labels verbatim (apart from trimming) and removes
/// duplicates within one title. No case folding or translation is applied.
List<String> savedTrimmedGenres(Iterable<String> genres) {
  final seen = <String>{};
  for (final raw in genres) {
    final trimmed = raw.trim();
    if (trimmed.isNotEmpty) seen.add(trimmed);
  }
  return seen.toList(growable: false);
}

GenreFacetData buildGenreFacets(Iterable<GenreFacetItem> items) {
  final counts = <String, int>{};
  final sources = <String>{};
  var noGenresCount = 0;
  for (final item in items) {
    final genres = savedTrimmedGenres(item.genres);
    if (genres.isEmpty) {
      noGenresCount++;
      continue;
    }
    for (final genre in genres) {
      counts[genre] = (counts[genre] ?? 0) + 1;
    }
    final source = item.source?.trim();
    if (source != null && source.isNotEmpty) sources.add(source);
  }
  final ordered =
      [
        for (final entry in counts.entries)
          GenreFacetEntry(label: entry.key, count: entry.value),
      ]..sort((a, b) {
        final byCount = b.count.compareTo(a.count);
        if (byCount != 0) return byCount;
        return a.label.toLowerCase().compareTo(b.label.toLowerCase());
      });
  return GenreFacetData(
    genres: List.unmodifiable(ordered),
    noGenresCount: noGenresCount,
    sources: List.unmodifiable(sources),
  );
}
