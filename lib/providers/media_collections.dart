import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/media_status.dart';
import 'library_provider.dart';
import 'manga_provider.dart';
import 'media_library_mode.dart';

final animeCollectionViewProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(selectedSidebarIndexProvider) == 5 &&
      ref.watch(mediaLibraryModeProvider) == MediaLibraryMode.anime,
);

final sidebarCollectionsProvider = Provider.autoDispose<List<String>>(
  (ref) => ref.watch(animeCollectionViewProvider)
      ? ref.watch(mediaCollectionNamesProvider)
      : ref.watch(allCollectionsProvider),
);

/// Only collection pickers and collection views need both libraries.
final mediaCollectionNamesProvider = Provider.autoDispose<List<String>>((ref) {
  final anime = ref.watch(allCollectionsProvider);
  final manga = ref.watch(mangaLibraryProvider).value;
  return {
    ...anime,
    if (manga != null)
      for (final item in manga) ...item.customCollections,
  }.toList()..sort();
});

typedef ShelfFilter = ({MediaStatus? status, String? collection});

final mangaShelfProvider = NotifierProvider<MangaShelf, ShelfFilter>(
  MangaShelf.new,
);

class MangaShelf extends Notifier<ShelfFilter> {
  @override
  ShelfFilter build() => (status: null, collection: null);

  void select({MediaStatus? status, String? collection}) =>
      state = (status: status, collection: collection);
}
