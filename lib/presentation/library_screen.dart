import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'library/genre_filter_button.dart';
import 'library/collection_titles.dart';
import 'library/library_components.dart';
import 'library/library_drawer.dart';
import 'library/library_drawer_host.dart';
import 'library/library_folder_actions.dart';
import 'library/library_load_state.dart';
import 'library/library_toolbar.dart';
import 'library/scan_status_banner.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/presentation/debug/showcase_console_screen.dart';

import '../../data/services/preferences_store.dart';
import '../../providers/library_provider.dart';
import '../../providers/genre_filter_provider.dart';
import '../../providers/media_library_mode.dart';
import '../providers/media_collections.dart';
import '../providers/manga_provider.dart';
import '../domain/manga.dart';
import '../../providers/settings_provider.dart';
import '../../providers/scan_provider.dart';
import '../../core/localization/l10n.dart';
import '../widgets/library_card.dart';
import '../widgets/media_card.dart';
import '../widgets/custom_title_bar.dart';
import '../theme/app_icons.dart';
import '../theme/app_breakpoints.dart';
import '../domain/anime.dart';
import '../theme/app_theme_extension.dart';
import '../theme/app_motion.dart';
import '../widgets/animated_state_icon.dart';

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key, this.showcaseMode = false});
  final bool showcaseMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void revealSearch() {
      openLibrarySearch(context, ref);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            revealSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            revealSearch,
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < AppBreakpoints.compact;
            final searchOpen = ref.watch(librarySearchOpenProvider);
            final drawerOpen = ref.watch(libraryDrawerOpenProvider);
            final mode = ref.watch(mediaLibraryModeProvider);
            final searchBackActive =
                mode == MediaLibraryMode.anime && searchOpen && !drawerOpen;
            final view = ref.watch(libraryViewProvider);

            Widget content = Scaffold(
              body: SafeArea(
                child: Column(
                  children: [
                    CustomTitleBar(
                      appName: showcaseMode ? 'Hialyth Showcase' : null,
                    ),
                    Expanded(
                      child: Row(
                        children: [
                          if (!compact)
                            LibraryNavigation(
                              expanded: constraints.maxWidth >= 1200,
                              showcaseMode: showcaseMode,
                            ),
                          Expanded(
                            child: Column(
                              children: [
                                LibraryToolbar(
                                  showMenu: compact,
                                  actions: [
                                    SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: PopupMenuButton<LibrarySort>(
                                        popUpAnimationStyle: AppMotion.popup(
                                          context,
                                        ),
                                        tooltip: context.l10n.librarySort,
                                        initialValue: view.sort,
                                        padding: EdgeInsets.zero,
                                        onSelected: ref
                                            .read(libraryViewProvider.notifier)
                                            .sortBy,
                                        itemBuilder: (_) => [
                                          for (final sort in LibrarySort.values)
                                            PopupMenuItem(
                                              value: sort,
                                              child: Text(switch (sort) {
                                                LibrarySort.title =>
                                                  context.l10n.librarySortTitle,
                                                LibrarySort.dateAdded =>
                                                  context.l10n.librarySortAdded,
                                                LibrarySort.lastWatched =>
                                                  context
                                                      .l10n
                                                      .librarySortWatched,
                                                LibrarySort.progress =>
                                                  context
                                                      .l10n
                                                      .librarySortProgress,
                                              }),
                                            ),
                                        ],
                                        icon: const Icon(
                                          AppIcons.sort,
                                          size: 22,
                                        ),
                                      ),
                                    ),
                                    const AnimeGenreFilterButton(),
                                    LibraryToolbarAction(
                                      key: const ValueKey(
                                        'library-view-toggle',
                                      ),
                                      tooltip: view.list
                                          ? context.l10n.libraryGrid
                                          : context.l10n.libraryList,
                                      icon: AnimatedStateIcon(
                                        view.list
                                            ? AppIcons.all
                                            : AppIcons.list,
                                      ),
                                      onTap: () => ref
                                          .read(libraryViewProvider.notifier)
                                          .showList(!view.list),
                                    ),
                                    const LibrarySearchButton(),
                                  ],
                                ),
                                AnimatedSize(
                                  duration: AppMotion.resolveDuration(
                                    context,
                                    const Duration(milliseconds: 280),
                                  ),
                                  curve: AppMotion.enter,
                                  alignment: Alignment.topCenter,
                                  child: searchOpen
                                      ? const LibrarySearchField()
                                      : const SizedBox(
                                          width: double.infinity,
                                          height: 0,
                                        ),
                                ),
                                const Expanded(child: _ContentGrid()),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );

            content = PopScope(
              canPop: !searchBackActive,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop && searchBackActive) closeLibrarySearch(ref);
              },
              child: content,
            );

            final hasHost = LibraryDrawerHost.maybeOf(context) != null;
            if (hasHost) return content;
            return LibraryDrawerHost(
              drawer: compact
                  ? LibraryDrawer(showcaseMode: showcaseMode)
                  : null,
              edgeDragWidth: compact ? constraints.maxWidth * .5 : null,
              scrimColor: Colors.black.withValues(alpha: .62),
              onDrawerChanged: (open) =>
                  ref.read(libraryDrawerOpenProvider.notifier).setOpen(open),
              child: content,
            );
          },
        ),
      ),
    );
  }
}

class LibraryNavigation extends ConsumerWidget {
  final bool expanded;
  final VoidCallback? onLibrarySelected;
  final VoidCallback? onSettingsSelected;
  final bool showcaseMode;
  const LibraryNavigation({
    super.key,
    required this.expanded,
    this.onLibrarySelected,
    this.onSettingsSelected,
    this.showcaseMode = false,
  });

  void _openLibrary(BuildContext context) {
    if (onLibrarySelected case final callback?) {
      callback();
    } else {
      LibraryDrawerHost.close(context);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    final selected = ref.watch(selectedSidebarIndexProvider);
    final statusCounts = ref.watch(libraryStatusCountsProvider);
    final destinations = [
      (context.l10n.libraryAllTitles, AppIcons.all),
      (context.l10n.libraryWatching, AppIcons.watching),
      (context.l10n.libraryPlanned, AppIcons.planned),
      (context.l10n.libraryCompleted, AppIcons.completed),
      (context.l10n.libraryDropped, AppIcons.dropped),
      (context.l10n.libraryCollections, AppIcons.collections),
    ];
    final counts = [
      statusCounts.total,
      statusCounts.countFor(AnimeStatus.watching),
      statusCounts.countFor(AnimeStatus.planned),
      statusCounts.countFor(AnimeStatus.completed),
      statusCounts.countFor(AnimeStatus.dropped),
      ref.watch(sidebarCollectionsProvider).length,
    ];
    return Container(
      width: expanded
          ? (MediaQuery.sizeOf(context).width >= 1600 ? 240 : 220)
          : 72,
      decoration: BoxDecoration(
        color: colors.titleBarSurface,
        border: Border(right: BorderSide(color: colors.borderSubtle)),
      ),
      child: Material(
        color: Colors.transparent,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 28,
                  horizontal: 16,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(AppIcons.appLogo, color: scheme.primary, size: 28),
                    if (expanded) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          context.l10n.appTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (var i = 0; i < destinations.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Tooltip(
                          message: expanded ? '' : destinations[i].$1,
                          child: AnimatedContainer(
                            duration: AppMotion.resolveDuration(
                              context,
                              AppMotion.medium,
                            ),
                            curve: AppMotion.enter,
                            decoration: BoxDecoration(
                              color: selected == i
                                  ? scheme.primaryContainer
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(AppRadii.lg),
                            ),
                            child: Material(
                              type: MaterialType.transparency,
                              child: ListTile(
                                selected: selected == i,
                                selectedColor: scheme.primary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: expanded ? 12 : 10,
                                ),
                                leading: Icon(destinations[i].$2, size: 24),
                                title: expanded
                                    ? Text(destinations[i].$1)
                                    : null,
                                trailing: expanded
                                    ? Text(
                                        '${counts[i]}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium,
                                      )
                                    : null,
                                onTap: () {
                                  ref
                                      .read(
                                        selectedSidebarIndexProvider.notifier,
                                      )
                                      .select(i);
                                  if (i == 5 &&
                                      ref.read(selectedCollectionProvider) ==
                                          null) {
                                    final collections = ref.read(
                                      sidebarCollectionsProvider,
                                    );
                                    if (collections.isNotEmpty) {
                                      ref
                                          .read(
                                            selectedCollectionProvider.notifier,
                                          )
                                          .select(collections.first);
                                    }
                                  }
                                  _openLibrary(context);
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (expanded && selected == 5)
                      for (final collection in ref.watch(
                        sidebarCollectionsProvider,
                      ))
                        ListTile(
                          dense: true,
                          leading: const Icon(AppIcons.folder, size: 18),
                          title: Text(
                            collection,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          selected:
                              ref.watch(selectedCollectionProvider) ==
                              collection,
                          onTap: () {
                            ref
                                .read(selectedCollectionProvider.notifier)
                                .select(collection);
                            _openLibrary(context);
                          },
                        ),
                  ],
                ),
              ),
              const Divider(indent: 16, endIndent: 16),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Builder(
                      builder: (context) {
                        final running = ref.watch(scanProvider).running;
                        final folders = ref.watch(savedFoldersProvider);
                        return Column(
                          children: [
                            Tooltip(
                              message: expanded
                                  ? ''
                                  : context.l10n.libraryAddFolder,
                              child: ListTile(
                                key: const ValueKey('sidebar-add-folder'),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                leading: const Icon(
                                  AppIcons.addFolder,
                                  size: 24,
                                ),
                                title: expanded
                                    ? Text(context.l10n.libraryAddFolder)
                                    : null,
                                onTap: running
                                    ? null
                                    : () => addLibraryFolder(context, ref),
                              ),
                            ),
                            Tooltip(
                              message: expanded
                                  ? ''
                                  : context.l10n.settingsRescanLibrary,
                              child: ListTile(
                                key: const ValueKey('sidebar-rescan'),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                leading: const Icon(AppIcons.rescan, size: 24),
                                title: expanded
                                    ? Text(context.l10n.settingsRescanLibrary)
                                    : null,
                                onTap: running || folders.isEmpty
                                    ? null
                                    : () => ref
                                          .read(scanProvider.notifier)
                                          .scan(folders),
                              ),
                            ),
                            if (showcaseMode)
                              Tooltip(
                                message: expanded
                                    ? ''
                                    : 'Showcase developer console',
                                child: ListTile(
                                  key: const ValueKey(
                                    'sidebar-showcase-console',
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  leading: const Icon(
                                    AppIcons.fileFormat,
                                    size: 24,
                                  ),
                                  title: expanded
                                      ? const Text('Showcase developer console')
                                      : null,
                                  onTap: () => Navigator.push(
                                    context,
                                    AppMotion.pageRoute(
                                      context,
                                      builder: (_) =>
                                          const ShowcaseConsoleScreen(),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    Tooltip(
                      message: expanded ? '' : context.l10n.settingsTitle,
                      child: ListTile(
                        key: const ValueKey('sidebar-settings'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                        ),
                        leading: const Icon(AppIcons.settings, size: 24),
                        title: expanded
                            ? Text(context.l10n.settingsTitle)
                            : null,
                        onTap:
                            onSettingsSelected ??
                            () {
                              LibraryDrawerHost.close(context);
                              Navigator.push(
                                context,
                                AppMotion.pageRoute(
                                  context,
                                  builder: (_) => const SettingsScreen(),
                                ),
                              );
                            },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContentGrid extends ConsumerStatefulWidget {
  const _ContentGrid();

  @override
  ConsumerState<_ContentGrid> createState() => _ContentGridState();
}

class _ContentGridState extends ConsumerState<_ContentGrid> {
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkAndShowVpnWarning();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _checkAndShowVpnWarning() async {
    final prefs = PreferencesStore(ref.read(sharedPrefsProvider));
    final hasSeenWarning = prefs.readSeenVpnWarning();

    if (!hasSeenWarning) {
      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false, // Require an explicit dismissal.
        builder: (ctx) => AlertDialog(
          scrollable: true,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          backgroundColor: context.appTheme.cardSurface,
          title: Row(
            children: [
              Icon(AppIcons.shield, color: context.appTheme.warning, size: 28),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  context.l10n.networkRecommendationTitle,
                  style: TextStyle(color: context.appTheme.textPrimary),
                ),
              ),
            ],
          ),
          content: Text(
            context.l10n.networkRecommendationBody,
            style: TextStyle(
              color: context.appTheme.textSecondary,
              height: 1.7,
            ),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              onPressed: () {
                prefs.writeSeenVpnWarning(true);
                Navigator.pop(ctx);
              },
              child: Text(
                context.l10n.networkRecommendationGotIt,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < AppBreakpoints.compact;
    final scan = ref.watch(scanProvider);
    final drawerOpen = ref.watch(libraryDrawerOpenProvider);
    final showScanBanner = !drawerOpen && scan.outcome != ScanOutcome.idle;
    final libraryAsync = ref.watch(libraryProvider);
    return buildLibraryView(
      context,
      libraryAsync,
      retry: () => ref.invalidate(libraryProvider),
      data: (allAnimes) {
        final filteredList = ref.watch(filteredAnimeProvider);
        final collection = ref.watch(selectedCollectionProvider);
        final inCollections = ref.watch(animeCollectionViewProvider);
        final collections = ref.watch(sidebarCollectionsProvider);
        var manga = const <Manga>[];
        if (inCollections && collection != null) {
          final genres = ref.watch(selectedAnimeGenresProvider);
          final query = ref.watch(searchQueryProvider).trim().toLowerCase();
          manga = [
            for (final item
                in ref.watch(mangaLibraryProvider).value ?? const <Manga>[])
              if (item.customCollections.contains(collection) &&
                  item.title.toLowerCase().contains(query) &&
                  genres.matches(item.genres))
                item,
          ];
        }
        final slivers = <Widget>[
          if (showScanBanner)
            SliverPersistentHeader(
              pinned: true,
              delegate: ScanBannerHeaderDelegate(
                extent: scanStatusBannerExtent(context, scan),
                child: const ScanStatusBanner(
                  margin: EdgeInsets.fromLTRB(16, 0, 16, 8),
                ),
              ),
            ),
        ];

        if (filteredList.isEmpty && manga.isEmpty) {
          if (inCollections && collections.isNotEmpty && width < 1200) {
            slivers.add(
              SliverToBoxAdapter(
                child: _CollectionChips(
                  collections: collections,
                  selected: collection,
                ),
              ),
            );
          }
          final emptyLibrary = allAnimes.isEmpty && !inCollections;
          final noFiles =
              emptyLibrary && ref.watch(savedFoldersProvider).isNotEmpty;
          final activeQuery = ref.watch(searchQueryProvider).trim();
          final message = emptyLibrary
              ? (noFiles
                    ? context.l10n.libraryNoFilesTitle
                    : context.l10n.libraryEmptyTitle)
              : (activeQuery.isNotEmpty
                    ? context.l10n.libraryNoResultsTitle(activeQuery)
                    : context.l10n.libraryNothingFound);
          slivers.add(
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          message,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        if (emptyLibrary)
                          FilledButton.icon(
                            onPressed: ref.watch(scanProvider).running
                                ? null
                                : () => addLibraryFolder(context, ref),
                            icon: const Icon(AppIcons.addFolder),
                            label: Text(context.l10n.libraryAddFolder),
                          )
                        else
                          OutlinedButton(
                            onPressed: () {
                              ref.read(librarySearchEditingProvider).clear();
                              ref
                                  .read(selectedSidebarIndexProvider.notifier)
                                  .select(0);
                              ref
                                  .read(selectedCollectionProvider.notifier)
                                  .select(null);
                              ref
                                  .read(selectedAnimeGenresProvider.notifier)
                                  .clear();
                            },
                            child: Text(context.l10n.libraryResetFilters),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        } else {
          final view = ref.watch(libraryViewProvider);
          final selectedIndex = ref.watch(selectedSidebarIndexProvider);
          final selectedCollection = collection;
          final canShowResume =
              selectedIndex == 0 && ref.watch(searchQueryProvider).isEmpty;
          final resumable = canShowResume
              ? ref.watch(continueWatchingProvider)
              : const <Anime>[];
          final showResume = canShowResume && resumable.isNotEmpty;
          if (showResume) {
            slivers.add(
              SliverToBoxAdapter(
                child: ContinueWatchingSection(
                  anime: resumable.take(6).toList(),
                ),
              ),
            );
          }
          if (compact) {
            slivers.add(
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(
                    top: showResume ? AppSpacing.sm : AppSpacing.xxs,
                    bottom: AppSpacing.xxs,
                  ),
                  child: const _LibraryFilterStrip(),
                ),
              ),
            );
          }
          if (selectedIndex == 5 && collections.isNotEmpty && width < 1200) {
            slivers.add(
              SliverToBoxAdapter(
                child: _CollectionChips(
                  collections: collections,
                  selected: selectedCollection,
                ),
              ),
            );
          }
          final activeQuery = ref.watch(searchQueryProvider).trim();
          if (!compact &&
              activeQuery.isNotEmpty &&
              !ref.watch(librarySearchOpenProvider)) {
            slivers.add(
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _ActiveQueryChip(query: activeQuery),
                  ),
                ),
              ),
            );
          }
          final sectionTitle = switch (selectedIndex) {
            1 => context.l10n.libraryWatching,
            2 => context.l10n.libraryPlanned,
            3 => context.l10n.libraryCompleted,
            4 => context.l10n.libraryDropped,
            5 => selectedCollection ?? context.l10n.libraryCollections,
            _ => context.l10n.libraryAllTitles,
          };
          if (!compact) {
            slivers.add(
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    showResume ? 20 : 8,
                    16,
                    AppSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          sectionTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      Text(
                        '${filteredList.length + manga.length}',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          if (manga.isNotEmpty) {
            slivers.add(
              SliverList.builder(
                itemCount: manga.length,
                itemBuilder: (_, index) => CollectionTitle.manga(manga[index]),
              ),
            );
          }
          if (view.list) {
            slivers.add(
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                sliver: SliverList.builder(
                  itemCount: filteredList.length,
                  itemBuilder: (context, index) =>
                      AnimeListTile(anime: filteredList[index]),
                ),
              ),
            );
          } else {
            slivers.add(
              SliverLayoutBuilder(
                builder: (context, constraints) {
                  final cross = constraints.crossAxisExtent;
                  final columns = libraryGridColumns(cross);
                  const inset = AppSpacing.md;
                  const gap = AppSpacing.xs;
                  final cardWidth =
                      (cross - inset * 2 - gap * (columns - 1)) / columns;
                  final coverHeight = cardWidth * 1.5;
                  final extent =
                      coverHeight + animeCardTextBlockHeight(context);
                  return SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      inset,
                      AppSpacing.xs,
                      inset,
                      AppSpacing.lg,
                    ),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: gap,
                        mainAxisSpacing: AppSpacing.sm,
                        mainAxisExtent: extent,
                      ),
                      itemCount: filteredList.length,
                      itemBuilder: (context, index) =>
                          AnimeCard(anime: filteredList[index]),
                    ),
                  );
                },
              ),
            );
          }
        }

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1440),
            child: CustomScrollView(
              controller: _scrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: slivers,
            ),
          ),
        );
      },
    );
  }
}

class _LibraryFilterStrip extends ConsumerWidget {
  const _LibraryFilterStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    final selected = ref.watch(selectedSidebarIndexProvider);
    final collections = ref.watch(sidebarCollectionsProvider);
    final statusCounts = ref.watch(libraryStatusCountsProvider);
    final query = ref.watch(searchQueryProvider).trim();
    final searchOpen = ref.watch(librarySearchOpenProvider);
    final showQuery = query.isNotEmpty && !searchOpen;
    final destinations = [
      context.l10n.libraryAllTitles,
      context.l10n.libraryWatching,
      context.l10n.libraryPlanned,
      context.l10n.libraryCompleted,
      context.l10n.libraryDropped,
      context.l10n.libraryCollections,
    ];
    final counts = [
      statusCounts.total,
      statusCounts.countFor(AnimeStatus.watching),
      statusCounts.countFor(AnimeStatus.planned),
      statusCounts.countFor(AnimeStatus.completed),
      statusCounts.countFor(AnimeStatus.dropped),
      collections.length,
    ];
    final offset = showQuery ? 1 : 0;
    return SizedBox(
      height: 48,
      child: ListView.separated(
        key: const ValueKey('library-filter-strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        itemCount: destinations.length + offset,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (context, itemIndex) {
          if (showQuery && itemIndex == 0) {
            return _ActiveQueryChip(query: query);
          }
          final index = itemIndex - offset;
          final active = selected == index;
          return Semantics(
            key: ValueKey('library-filter-chip-$index'),
            button: true,
            selected: active,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.pill),
                onTap: () {
                  ref.read(selectedSidebarIndexProvider.notifier).select(index);
                  if (index == 5 &&
                      ref.read(selectedCollectionProvider) == null &&
                      collections.isNotEmpty) {
                    ref
                        .read(selectedCollectionProvider.notifier)
                        .select(collections.first);
                  }
                },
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
                                destinations[index],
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
                                '${counts[index]}',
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

class _ActiveQueryChip extends ConsumerWidget {
  const _ActiveQueryChip({required this.query});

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

class _CollectionChips extends ConsumerWidget {
  const _CollectionChips({required this.collections, required this.selected});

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
