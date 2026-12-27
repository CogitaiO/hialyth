import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/localization/l10n.dart';
import '../data/services/genre_facets.dart';
import '../providers/genre_filter_provider.dart';
import '../providers/metadata_provider.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme_extension.dart';
import 'app_sheet.dart';

Future<void> showGenreFilterSheet(
  BuildContext context, {
  required String title,
  required GenreFacetData facets,
  required GenreSelection initialSelection,
  required ValueChanged<GenreSelection> onChanged,
}) {
  return showAppSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => GenreFilterSheet(
      title: title,
      facets: facets,
      initialSelection: initialSelection,
      onChanged: onChanged,
    ),
  );
}

/// Shared multi-select genre filter for Anime and Manga libraries.
class GenreFilterSheet extends ConsumerStatefulWidget {
  const GenreFilterSheet({
    super.key,
    required this.title,
    required this.facets,
    required this.initialSelection,
    required this.onChanged,
  });

  final String title;
  final GenreFacetData facets;
  final GenreSelection initialSelection;
  final ValueChanged<GenreSelection> onChanged;

  @override
  ConsumerState<GenreFilterSheet> createState() => _GenreFilterSheetState();
}

class _GenreFilterSheetState extends ConsumerState<GenreFilterSheet> {
  late GenreSelection _selection;

  @override
  void initState() {
    super.initState();
    _selection = widget.initialSelection;
  }

  void _apply(GenreSelection next) {
    setState(() => _selection = next);
    widget.onChanged(next);
  }

  void _toggleGenre(String genre) {
    final next = {..._selection.genres};
    if (!next.remove(genre)) next.add(genre);
    _apply(
      GenreSelection(
        genres: Set.unmodifiable(next),
        noGenres: _selection.noGenres,
      ),
    );
  }

  void _toggleNoGenres() {
    _apply(
      GenreSelection(genres: _selection.genres, noGenres: !_selection.noGenres),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    final registry = ref.watch(metadataRegistryProvider);
    final sourceNames = [
      for (final source in widget.facets.sources)
        registry.byId(source)?.displayName ?? source,
    ].join(', ');
    final typography = Theme.of(context).textTheme;
    return SheetWithHeader(
      key: const ValueKey('genre-filter-sheet'),
      heightFactor: .78,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: typography.titleLarge?.copyWith(
                      color: tokens.textPrimary,
                    ),
                  ),
                ),
                if (!_selection.isEmpty)
                  TextButton(
                    key: const ValueKey('genre-filter-clear'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(64, 48),
                    ),
                    onPressed: () => _apply(const GenreSelection()),
                    child: Text(l10n.genreFilterClear),
                  ),
                IconButton(
                  key: const ValueKey('genre-filter-close'),
                  tooltip: l10n.dialogClose,
                  icon: const Icon(AppIcons.close),
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          if (widget.facets.hasMixedSources)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.container,
                  borderRadius: BorderRadius.circular(AppRadii.md),
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(AppIcons.info, size: 18, color: tokens.warning),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          l10n.genreFilterMixedSources(sourceNames),
                          key: const ValueKey('genre-filter-mixed-warning'),
                          style: typography.bodySmall?.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      list: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm,
          0,
          AppSpacing.sm,
          AppSpacing.md,
        ),
        children: [
          for (final entry in widget.facets.genres)
            _FacetRow(
              key: ValueKey('genre-filter-${entry.label}'),
              label: entry.label,
              count: entry.count,
              selected: _selection.genres.contains(entry.label),
              onTap: () => _toggleGenre(entry.label),
            ),
          _FacetRow(
            key: const ValueKey('genre-filter-no-genres'),
            label: l10n.genreFilterNoGenres,
            count: widget.facets.noGenresCount,
            selected: _selection.noGenres,
            onTap: _toggleNoGenres,
          ),
        ],
      ),
    );
  }
}

class _FacetRow extends StatelessWidget {
  const _FacetRow({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      minTileHeight: 48,
      selected: selected,
      selectedColor: scheme.primary,
      selectedTileColor: tokens.selectedCardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      title: Text(
        label,
        style: TextStyle(
          color: selected ? tokens.textPrimary : tokens.textSecondary,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$count',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: tokens.textMuted),
          ),
          const SizedBox(width: AppSpacing.sm),
          Icon(
            selected ? AppIcons.checkCircle : AppIcons.circleOutline,
            size: 22,
            color: selected ? scheme.primary : tokens.textMuted,
          ),
        ],
      ),
      onTap: onTap,
    );
  }
}
