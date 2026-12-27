import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../providers/genre_filter_provider.dart';
import '../../providers/library_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/genre_filter_sheet.dart';
import 'library_toolbar.dart';

/// Compact toolbar action with an active-selection badge.
class GenreFilterToolbarButton extends StatelessWidget {
  const GenreFilterToolbarButton({
    super.key,
    required this.badgeKey,
    required this.activeCount,
    required this.onTap,
  });

  final Key badgeKey;
  final int activeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final active = activeCount > 0;
    return LibraryToolbarAction(
      tooltip: active
          ? l10n.libraryFilterGenresActive(activeCount)
          : l10n.libraryFilterGenres,
      selected: active,
      onTap: onTap,
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(AppIcons.filter, size: 22),
          if (active)
            Positioned(
              key: badgeKey,
              top: -6,
              right: -8,
              child: Container(
                constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
                child: ExcludeSemantics(
                  child: Text(
                    '$activeCount',
                    style: TextStyle(
                      color: scheme.onPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Anime toolbar filter action. Manga builds the same button from the paused
/// library snapshot so A5 tab-pause behavior stays intact.
class AnimeGenreFilterButton extends ConsumerWidget {
  const AnimeGenreFilterButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final facets = ref.watch(animeGenreFacetsProvider);
    final selection = ref.watch(selectedAnimeGenresProvider);
    return GenreFilterToolbarButton(
      key: const ValueKey('library-genre-filter-button'),
      badgeKey: const ValueKey('library-genre-filter-badge'),
      activeCount: selection.activeCount,
      onTap: () => showGenreFilterSheet(
        context,
        title: context.l10n.genreFilterTitle,
        facets: facets,
        initialSelection: selection,
        onChanged: ref.read(selectedAnimeGenresProvider.notifier).setSelection,
      ),
    );
  }
}
