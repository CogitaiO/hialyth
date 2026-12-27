import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';
import 'package:collection/collection.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/debouncer.dart';
import '../core/persisted_value.dart';
import '../data/services/preferences_store.dart';
import 'anime_metadata_provider.dart';
import 'repositories_provider.dart';
import 'standalone_notifier.dart';
import '../data/services/genre_facets.dart';
import '../domain/anime.dart';
import 'genre_filter_provider.dart';

final libraryProvider = StreamProvider<List<Anime>>((ref) {
  final repo = ref.watch(animeRepoProvider);
  return repo.watchLibrary();
});

final animeGenreFacetsProvider = Provider<GenreFacetData>((ref) {
  final items = ref.watch(libraryProvider).value ?? const <Anime>[];
  return buildGenreFacets(
    items.map(
      (anime) =>
          GenreFacetItem(genres: anime.genres, source: anime.boundSource),
    ),
  );
});

final searchQueryProvider = NotifierProvider<SearchQueryNotifier, String>(
  SearchQueryNotifier.new,
);

class SearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) {
    state = value;
  }
}

/// Whether the Anime library search field is expanded under the toolbar.
final librarySearchOpenProvider =
    NotifierProvider<LibrarySearchOpenNotifier, bool>(
      LibrarySearchOpenNotifier.new,
    );

class LibrarySearchOpenNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setOpen(bool open) {
    state = open;
  }

  void close() => state = false;
}

/// True while the compact Library drawer is open. The drawer carries its own
/// scan status; the pinned header banner yields until the drawer is dismissed.
final libraryDrawerOpenProvider =
    NotifierProvider.autoDispose<LibraryDrawerOpenNotifier, bool>(
      LibraryDrawerOpenNotifier.new,
    );

class LibraryDrawerOpenNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setOpen(bool open) {
    state = open;
  }
}

/// Sidebar category: 0 = all, 1 = watching, 2 = planned, 3 = completed,
/// 4 = dropped, 5 = collections.
final selectedSidebarIndexProvider =
    NotifierProvider<SelectedSidebarIndexNotifier, int>(
      SelectedSidebarIndexNotifier.new,
    );

class SelectedSidebarIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) {
    state = index;
  }
}

final selectedCollectionProvider =
    NotifierProvider<SelectedCollectionNotifier, String?>(
      SelectedCollectionNotifier.new,
    );

class SelectedCollectionNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? collection) {
    state = collection;
  }
}

final allCollectionsProvider = Provider<List<String>>((ref) {
  final allAnime = ref.watch(libraryProvider).value ?? [];
  final Set<String> uniqueCollections = {};

  for (var anime in allAnime) {
    uniqueCollections.addAll(anime.customCollections);
  }

  final list = uniqueCollections.toList();
  list.sort();
  return list;
});

typedef _OrderEntry = ({
  int id,
  String title,
  DateTime? date,
  double? progress,
});

class _OrderEntries {
  const _OrderEntries(this.entries);
  final List<_OrderEntry> entries;

  @override
  bool operator ==(Object other) =>
      other is _OrderEntries &&
      const ListEquality<_OrderEntry>().equals(entries, other.entries);

  @override
  int get hashCode => const ListEquality<_OrderEntry>().hash(entries);
}

final _sortedAnimeIdsProvider = Provider<List<int>>((ref) {
  final query = ref.watch(searchQueryProvider).toLowerCase();
  final index = ref.watch(selectedSidebarIndexProvider);
  final selectedCollection = ref.watch(selectedCollectionProvider);
  final selectedGenres = ref.watch(selectedAnimeGenresProvider);
  final sort = ref.watch(libraryViewProvider).sort;
  bool matches(Anime anime) {
    if (query.isNotEmpty && !anime.title.toLowerCase().contains(query)) {
      return false;
    }
    if (!selectedGenres.matches(anime.genres)) return false;

    switch (index) {
      case 1:
        return anime.status == AnimeStatus.watching;
      case 2:
        return anime.status == AnimeStatus.planned;
      case 3:
        return anime.status == AnimeStatus.completed;
      case 4:
        return anime.status == AnimeStatus.dropped;
      case 5:
        if (selectedCollection == null) return false;
        return anime.customCollections.contains(selectedCollection);
      case 0:
      default:
        return true;
    }
  }

  final entries = ref.watch(
    libraryProvider.select(
      (library) => _OrderEntries([
        for (final anime in library.value ?? <Anime>[])
          if (matches(anime))
            (
              id: anime.id,
              title: anime.title,
              date: switch (sort) {
                LibrarySort.dateAdded => anime.dateAdded,
                LibrarySort.lastWatched => anime.lastWatchedAt,
                _ => null,
              },
              progress: sort == LibrarySort.progress
                  ? anime.watchProgress
                  : null,
            ),
      ]),
    ),
  );
  final result = entries.entries.toList();
  final epoch = DateTime(1970);
  result.sort((a, b) {
    final comparison = switch (sort) {
      LibrarySort.title => a.title.toLowerCase().compareTo(
        b.title.toLowerCase(),
      ),
      LibrarySort.dateAdded ||
      LibrarySort.lastWatched => (b.date ?? epoch).compareTo(a.date ?? epoch),
      LibrarySort.progress => b.progress!.compareTo(a.progress!),
    };
    return comparison == 0 ? a.title.compareTo(b.title) : comparison;
  });
  return [for (final entry in result) entry.id];
});

final filteredAnimeProvider = Provider<List<Anime>>((ref) {
  final allAnime = ref.watch(libraryProvider).value ?? [];
  final ids = ref.watch(_sortedAnimeIdsProvider);
  final byId = {for (final anime in allAnime) anime.id: anime};
  return [
    for (final id in ids)
      if (byId[id] case final Anime anime) anime,
  ];
});

class LibraryStatusCounts {
  const LibraryStatusCounts({required this.total, required this.byStatus});

  final int total;
  final Map<AnimeStatus, int> byStatus;

  int countFor(AnimeStatus status) => byStatus[status] ?? 0;
}

/// Single source for sidebar, drawer, and filter-strip counts so they always
/// match the filtered library lists.
final libraryStatusCountsProvider = Provider<LibraryStatusCounts>((ref) {
  final allAnime = ref.watch(libraryProvider).value ?? const <Anime>[];
  final byStatus = <AnimeStatus, int>{
    for (final status in AnimeStatus.values) status: 0,
  };
  for (final anime in allAnime) {
    byStatus[anime.status] = byStatus[anime.status]! + 1;
  }
  return LibraryStatusCounts(
    total: allAnime.length,
    byStatus: Map.unmodifiable(byStatus),
  );
});

final continueWatchingProvider = Provider<List<Anime>>((ref) {
  final allAnime = ref.watch(libraryProvider).value ?? [];
  final epoch = DateTime(1970);
  return allAnime
      .where(
        (anime) =>
            anime.episodePaths.isNotEmpty &&
            (anime.lastWatchedAt != null ||
                anime.watchedEpisodes.isNotEmpty ||
                anime.playbackPositions.any(
                  (entry) => (entry.position ?? 0) > 0,
                )) &&
            anime.watchProgress < 1,
      )
      .toList()
    ..sort(
      (a, b) => (b.lastWatchedAt ?? epoch).compareTo(a.lastWatchedAt ?? epoch),
    );
});

final animeDetailsProvider = StreamProvider.autoDispose.family<Anime?, int>((
  ref,
  id,
) {
  final repo = ref.watch(animeRepoProvider);
  return repo.watchAnimeById(id);
});

final scannerProvider = Provider<FileDiscoveryService>((ref) {
  final repo = ref.watch(animeRepoProvider);
  return FileDiscoveryService(
    repo,
    metadataLookup: (title, request) =>
        ref.read(animeMetadataFetcherProvider)(title, request),
  );
});

final sharedPrefsProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError();
});

enum LibrarySort { title, dateAdded, lastWatched, progress }

class LibraryView {
  const LibraryView({this.sort = LibrarySort.title, this.list = false});
  final LibrarySort sort;
  final bool list;
}

final libraryViewProvider =
    NotifierProvider<LibraryViewController, LibraryView>(
      LibraryViewController.fromProvider,
    );

class LibraryViewController extends StandaloneNotifier<LibraryView> {
  LibraryViewController(SharedPreferences prefs)
    : _store = PreferencesStore(prefs) {
    final initial = _viewFrom(_store);
    initDetached(initial);
    _bind(initial);
  }

  LibraryViewController.fromProvider();

  late PreferencesStore _store;
  int _generation = 0;
  late PersistedValue<LibrarySort> _sort;
  late PersistedValue<bool> _list;

  static LibraryView _viewFrom(PreferencesStore store) => LibraryView(
    sort:
        LibrarySort.values
            .where((s) => s.name == store.readLibrarySort())
            .firstOrNull ??
        LibrarySort.title,
    list: store.readLibraryList(),
  );

  void _bind(LibraryView initial) {
    if (_generation > 0) {
      _sort.dispose();
      _list.dispose();
    }
    final generation = ++_generation;
    PersistedValue<T> field<T>({
      required T initialValue,
      required Future<bool> Function(T value) write,
      required void Function(T value) publish,
    }) => PersistedValue<T>(
      initial: initialValue,
      write: write,
      publish: (value) {
        if (mounted && generation == _generation) publish(value);
      },
      isAlive: () => mounted && generation == _generation,
      onFailure: (error, stack) => logPreferenceWriteFailure(
        error,
        stack,
        source: 'library_view',
        stage: 'library',
      ),
    );
    _sort = field<LibrarySort>(
      initialValue: initial.sort,
      write: (value) => _store.writeLibrarySort(value.name),
      publish: (value) => state = LibraryView(sort: value, list: state.list),
    );
    _list = field<bool>(
      initialValue: initial.list,
      write: _store.writeLibraryList,
      publish: (value) => state = LibraryView(sort: state.sort, list: value),
    );
  }

  @override
  LibraryView build() {
    _store = PreferencesStore(ref.watch(sharedPrefsProvider));
    final initial = _viewFrom(_store);
    _bind(initial);
    return attach(initial);
  }

  Future<bool> sortBy(LibrarySort value) => _sort.set(value);

  Future<bool> showList(bool value) => _list.set(value);
}

final librarySearchFocusProvider = Provider.autoDispose<FocusNode>((ref) {
  final focus = FocusNode();
  ref.onDispose(focus.dispose);
  return focus;
});

/// Owns the library search draft across layout changes.
///
/// The phone header and the wide top bar used to keep separate controllers and
/// debouncers, so a resize could replace the field with an empty one and lose
/// the edit. One controller, one debouncer and one focus node now survive the
/// layout swap while the committed [searchQueryProvider] still filters results.
class LibrarySearchEditing {
  LibrarySearchEditing({
    required this.controller,
    required this.focusNode,
    required this._commit,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final void Function(String query) _commit;
  final Debouncer _debouncer = Debouncer(milliseconds: 300);

  void onChanged(String value) {
    _debouncer.run(() {
      // A newer edit, a clear or Reset filters may have replaced this draft.
      if (controller.text == value) _commit(value);
    });
  }

  void clear() {
    _debouncer.cancel();
    if (controller.text.isNotEmpty) controller.clear();
    _commit('');
  }

  void sync(String value) {
    if (controller.text == value) return;
    _debouncer.cancel();
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void dispose() {
    _debouncer.cancel();
    controller.dispose();
  }
}

final librarySearchEditingProvider = Provider<LibrarySearchEditing>((ref) {
  final editing = LibrarySearchEditing(
    controller: TextEditingController(text: ref.read(searchQueryProvider)),
    focusNode: ref.watch(librarySearchFocusProvider),
    commit: (value) => ref.read(searchQueryProvider.notifier).setQuery(value),
  );
  ref.listen<String>(searchQueryProvider, (_, next) => editing.sync(next));
  ref.onDispose(editing.dispose);
  return editing;
});
