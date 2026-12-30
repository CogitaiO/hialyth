import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../providers/library_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import 'library_destinations.dart';
import 'library_toolbar.dart';

class LibrarySortMenu extends ConsumerWidget {
  const LibrarySortMenu({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(libraryViewProvider);
    return SizedBox(
      width: 48,
      height: 48,
      child: PopupMenuButton<LibrarySort>(
        popUpAnimationStyle: AppMotion.popup(context),
        tooltip: context.l10n.librarySort,
        initialValue: view.sort,
        padding: EdgeInsets.zero,
        onSelected: ref.read(libraryViewProvider.notifier).sortBy,
        itemBuilder: (_) => [
          for (final sort in LibrarySort.values)
            PopupMenuItem(
              value: sort,
              child: Text(switch (sort) {
                LibrarySort.title => context.l10n.librarySortTitle,
                LibrarySort.dateAdded => context.l10n.librarySortAdded,
                LibrarySort.lastWatched => context.l10n.librarySortWatched,
                LibrarySort.progress => context.l10n.librarySortProgress,
              }),
            ),
        ],
        icon: const Icon(AppIcons.sort, size: 22),
      ),
    );
  }
}

class LibraryFilterStrip extends StatelessWidget {
  const LibraryFilterStrip({
    super.key,
    required this.destinations,
    this.prefix = 'library',
    this.leading,
  });
  final LibraryDestinations destinations;
  final String prefix;
  final Widget? leading;
  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    final showQuery = leading != null;
    final offset = showQuery ? 1 : 0;
    return SizedBox(
      height: 48,
      child: ListView.separated(
        key: ValueKey('$prefix-filter-strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        itemCount: destinations.items.length + offset,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (context, itemIndex) {
          if (showQuery && itemIndex == 0) {
            return leading!;
          }
          final index = itemIndex - offset;
          final active = destinations.selected == index;
          return Semantics(
            key: ValueKey('$prefix-filter-chip-$index'),
            button: true,
            selected: active,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.pill),
                onTap: () => destinations.select(index),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: active
                            ? Color.alphaBlend(
                                scheme.primary.withValues(alpha: .28),
                                tokens.containerHigh,
                              )
                            : tokens.container,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 36),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (active) ...[
                                Icon(
                                  AppIcons.check,
                                  size: 15,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: AppSpacing.s6),
                              ],
                              Text(
                                destinations.items[index].$1,
                                style: Theme.of(context).textTheme.labelLarge!
                                    .copyWith(
                                      color: active
                                          ? tokens.textPrimary
                                          : tokens.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                              const SizedBox(width: AppSpacing.s6),
                              Text(
                                '${destinations.items[index].$3}',
                                style: Theme.of(context).textTheme.labelSmall!
                                    .copyWith(
                                      color: active
                                          ? tokens.textSecondary
                                          : tokens.textMuted,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class ActiveQueryChip extends ConsumerWidget {
  const ActiveQueryChip({super.key, required this.query});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('library-active-search-chip'),
      color: Color.alphaBlend(
        scheme.primary.withValues(alpha: .18),
        tokens.container,
      ),
      borderRadius: BorderRadius.circular(AppRadii.pill),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openLibrarySearch(context, ref),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: AppSpacing.sm),
              Icon(AppIcons.search, size: 16, color: scheme.primary),
              const SizedBox(width: AppSpacing.s6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  query,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge!
                      .copyWith(color: tokens.textPrimary),
                ),
              ),
              const SizedBox(width: AppSpacing.xxs),
              IconButton(
                key: const ValueKey('library-active-search-clear'),
                tooltip: context.l10n.libraryClearSearch,
                icon: const Icon(AppIcons.close, size: 16),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                padding: EdgeInsets.zero,
                onPressed: () => ref.read(librarySearchEditingProvider).clear(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CollectionChips extends ConsumerWidget {
  const CollectionChips({
    super.key,
    required this.collections,
    required this.selected,
    this.onSelect,
  });
  final ValueChanged<String>? onSelect;

  final List<String> collections;
  final String? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        itemCount: collections.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (context, index) {
          final name = collections[index];
          final isSelected = selected == name;
          return Center(
            child: ChoiceChip(
              label: Text(name),
              selected: isSelected,
              selectedColor: tokens.selectedCardSurface,
              backgroundColor: tokens.surfaceSubtle,
              labelStyle: TextStyle(
                color: isSelected ? tokens.accentInk : tokens.textSecondary,
              ),
              side: BorderSide(
                color: isSelected
                    ? Theme.of(context).colorScheme.primary
                    : Colors.transparent,
              ),
              onSelected: (value) {
                if (onSelect != null) {
                  onSelect!(name);
                  return;
                }
                ref
                    .read(selectedCollectionProvider.notifier)
                    .select(value ? name : null);
              },
            ),
          );
        },
      ),
    );
  }
}
