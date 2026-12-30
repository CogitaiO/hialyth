import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../domain/anime.dart';
import '../../domain/manga.dart';
import '../../domain/media_status.dart';
import '../../providers/library_provider.dart';
import '../../providers/media_collections.dart';
import '../../theme/app_icons.dart';
import '../manga/reading_status.dart';

/// Drawer and quick filters share ordering, counts and selection semantics.
class LibraryDestinations {
  const LibraryDestinations(this.items, this.selected, this.select);

  final List<(String, IconData, int)> items;
  final int selected;
  final ValueChanged<int> select;

  static const collectionsIndex = 5;
  static const _readingOrder = [
    MediaStatus.active,
    MediaStatus.planned,
    MediaStatus.completed,
    MediaStatus.dropped,
  ];

  factory LibraryDestinations.anime(
    BuildContext context,
    WidgetRef ref,
    List<String> collections,
  ) {
    final counts = ref.watch(libraryStatusCountsProvider);
    final l = context.l10n;
    return LibraryDestinations(
      [
        (l.libraryAllTitles, AppIcons.all, counts.total),
        (
          l.libraryWatching,
          AppIcons.watching,
          counts.countFor(AnimeStatus.watching),
        ),
        (
          l.libraryPlanned,
          AppIcons.planned,
          counts.countFor(AnimeStatus.planned),
        ),
        (
          l.libraryCompleted,
          AppIcons.completed,
          counts.countFor(AnimeStatus.completed),
        ),
        (
          l.libraryDropped,
          AppIcons.dropped,
          counts.countFor(AnimeStatus.dropped),
        ),
        (l.libraryCollections, AppIcons.collections, collections.length),
      ],
      ref.watch(selectedSidebarIndexProvider),
      (index) {
        ref.read(selectedSidebarIndexProvider.notifier).select(index);
        if (index == collectionsIndex &&
            !collections.contains(ref.read(selectedCollectionProvider))) {
          ref
              .read(selectedCollectionProvider.notifier)
              .select(collections.firstOrNull);
        }
      },
    );
  }

  factory LibraryDestinations.manga(
    BuildContext context,
    WidgetRef ref,
    List<Manga> books,
    List<String> collections,
  ) {
    final counts = <MediaStatus, int>{};
    for (final book in books) {
      counts.update(book.libraryStatus, (n) => n + 1, ifAbsent: () => 1);
    }
    final shelf = ref.watch(mangaShelfProvider);
    return LibraryDestinations(
      [
        (context.l10n.libraryAllTitles, AppIcons.all, books.length),
        for (final status in _readingOrder)
          (
            status.readingLabel(context),
            status.readingIcon,
            counts[status] ?? 0,
          ),
        (
          context.l10n.libraryCollections,
          AppIcons.collections,
          collections.length,
        ),
      ],
      shelf.inCollections
          ? collectionsIndex
          : shelf.status == null
          ? 0
          : _readingOrder.indexOf(shelf.status!) + 1,
      (index) {
        final notifier = ref.read(mangaShelfProvider.notifier);
        if (index == collectionsIndex) {
          notifier.select(
            inCollections: true,
            collection: collections.contains(shelf.collection)
                ? shelf.collection
                : collections.firstOrNull,
          );
        } else {
          notifier.select(status: index == 0 ? null : _readingOrder[index - 1]);
        }
      },
    );
  }
}
