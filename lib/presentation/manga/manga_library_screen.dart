import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../core/localization/scan_messages.dart';
import '../../core/operation.dart';
import '../../data/services/manga_cover_cache.dart';
import '../../domain/manga.dart';
import '../../domain/media_status.dart';
import '../../providers/genre_filter_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/manga_provider.dart';
import '../../providers/media_collections.dart';
import '../../providers/media_library_mode.dart';
import '../../theme/app_breakpoints.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/artwork_theme_scope.dart';
import '../../widgets/custom_title_bar.dart';
import '../../widgets/genre_filter_sheet.dart' show showGenreFilterSheet;
import '../../widgets/library_card.dart';
import '../../widgets/manga_cover.dart';
import '../../widgets/media_action_sheet.dart';
import '../../widgets/media_card.dart';
import '../library/collection_titles.dart';
import '../library/genre_filter_button.dart';
import '../library/library_components.dart';
import '../library/library_destinations.dart';
import '../library/library_drawer.dart';
import '../library/library_drawer_host.dart';
import '../library/library_filters.dart';
import '../library/library_load_state.dart';
import '../library/library_toolbar.dart';
import '../library/media_folder_actions.dart';
import 'manga_chapter_sheet.dart';
import 'manga_details_screen.dart';
import 'manga_reader_host.dart';
import 'remove_manga_dialog.dart';
import 'reading_status.dart';

class MangaLibraryScreen extends ConsumerStatefulWidget {
  const MangaLibraryScreen({super.key});

  @override
  ConsumerState<MangaLibraryScreen> createState() => _MangaLibraryScreenState();

  void _openDetails(BuildContext context, Manga manga) {
    Navigator.of(context).push(
      AppMotion.pageRoute(
        context,
        builder: (_) => MangaDetailsScreen(mangaId: manga.id),
      ),
    );
  }

  String? _coverSource(Manga manga) {
    final state = MangaCoverCache.resolveState(manga);
    return state.isError ? null : state.path;
  }

  Future<void> _confirmRemoveManga(
    BuildContext context,
    WidgetRef ref,
    Manga manga, {
    Color? artworkColor,
    String? artworkSource,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => ArtworkThemeScope(
        artworkColor: artworkColor,
        artworkSource: artworkSource,
        builder: (_) => RemoveMangaDialog(manga.title),
      ),
    );
    if (result != true) return;
    final outcome = await ref
        .read(mangaScanProvider.notifier)
        .removeMangaFromLibrary(manga);
    if (context.mounted && outcome is! Applied<void>) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.l10n.commonOperationFailed)),
      );
    }
  }

  Future<void> _hideDuplicate(
    BuildContext context,
    WidgetRef ref,
    Manga manga,
  ) async {
    final outcome = await ref
        .read(mangaScanProvider.notifier)
        .hideDuplicateTitle(manga);
    if (context.mounted && outcome is! Applied<void>) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.l10n.commonOperationFailed)),
      );
    }
  }

  Future<void> _mergeDuplicate(
    BuildContext context,
    WidgetRef ref,
    Manga manga,
    List<Manga> library,
  ) async {
    final duplicates = library.where(
      (item) =>
          item.sourceKey != manga.sourceKey &&
          manga.duplicateSourceKeys.contains(item.sourceKey),
    );
    if (duplicates.isEmpty) return;
    final outcome = await ref
        .read(mangaScanProvider.notifier)
        .mergeDuplicateTitles(manga, duplicates.first);
    if (!context.mounted) return;
    if (outcome is Partial<void>) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(context.l10n.mangaMergedPartial)));
    } else if (outcome is OperationFailure) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.l10n.commonOperationFailed)),
      );
    }
  }

  Future<void> _showChapterPicker(
    BuildContext context,
    WidgetRef ref,
    Manga manga,
  ) async {
    final artworkSource = _coverSource(manga);
    final scan = ref.read(mangaScanProvider.notifier);
    final selected = await showMangaChapterSheet(
      context,
      manga,
      currentChapter: manga.resolvedChapterIndex ?? manga.clampedChapter,
      artworkSource: artworkSource,
      notice: manga.isProgressUnresolved
          ? context.l10n.mangaProgressUnavailableBody
          : null,
      onRemoveChapter: (item, chapter) =>
          scan.removeChapterFromLibrary(item, chapter),
      onMergeDuplicate: (item, chapter) => scan.mergeDuplicateChapters(
        item,
        chapter.duplicateGroup,
        contentHash: chapter.contentHash,
      ),
      onHideDuplicate: (item, chapter) =>
          scan.hideDuplicateChapter(item, chapter),
    );
    if (selected == null || !context.mounted) return;
    await openMangaReader(context, manga, chapterIndex: selected);
  }

  Future<void> _showMangaActionsSheet(
    BuildContext context,
    WidgetRef ref,
    Manga manga,
    List<Manga> library,
  ) {
    final l10n = context.l10n;
    final artworkSource = _coverSource(manga);
    return showMediaActionSheet(
      context,
      title: manga.title,
      artworkSource: artworkSource,
      cover: MangaCover(manga: manga),
      actions: [
        MediaActionSheetItem(
          key: ValueKey('manga-action-details-${manga.id}'),
          icon: AppIcons.info,
          label: l10n.mangaDetailsAction,
          onSelected: () => _openDetails(context, manga),
        ),
        MediaActionSheetItem(
          key: ValueKey('manga-action-chapters-${manga.id}'),
          icon: AppIcons.chapters,
          label: l10n.mangaChaptersButton,
          onSelected: () => _showChapterPicker(context, ref, manga),
        ),
        if (manga.isDuplicate) ...[
          MediaActionSheetItem(
            key: ValueKey('manga-action-merge-${manga.id}'),
            icon: AppIcons.doneAll,
            label: l10n.mangaMergeDuplicates,
            onSelected: () => _mergeDuplicate(context, ref, manga, library),
          ),
          MediaActionSheetItem(
            key: ValueKey('manga-action-hide-${manga.id}'),
            icon: AppIcons.close,
            label: l10n.mangaHideExtraCopy,
            onSelected: () => _hideDuplicate(context, ref, manga),
          ),
        ],
        MediaActionSheetItem(
          key: ValueKey('manga-action-remove-${manga.id}'),
          icon: AppIcons.delete,
          label: l10n.mangaRemoveFromLibrary,
          destructive: true,
          onSelected: () => _confirmRemoveManga(
            context,
            ref,
            manga,
            artworkSource: artworkSource,
          ),
        ),
      ],
    );
  }
}

class _MangaLibraryScreenState extends ConsumerState<MangaLibraryScreen> {
  AsyncValue<List<Manga>>? _lastLibrary;
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  bool _searchOpen = false;

  @override
  void initState() {
    super.initState();
    final query = ref.read(mangaSearchQueryProvider);
    _searchController.text = query;
    _searchOpen = query.isNotEmpty;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    final opening = !_searchOpen;
    setState(() => _searchOpen = opening);
    if (opening) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocusNode.requestFocus();
      });
    } else {
      _searchFocusNode.unfocus();
    }
  }

  void _resetMangaFilters() {
    _searchController.clear();
    ref.read(mangaSearchQueryProvider.notifier).clear();
    ref.read(selectedMangaGenresProvider.notifier).clear();
    ref.read(mangaShelfProvider.notifier).select();
    setState(() => _searchOpen = false);
    _searchFocusNode.unfocus();
  }

  AsyncValue<List<Manga>> _libraryFor({required bool active}) {
    if (!active) {
      return _lastLibrary ?? const AsyncValue<List<Manga>>.loading();
    }
    final live = ref.watch(mangaLibraryProvider);
    if (live.hasValue) {
      _lastLibrary = live;
    }
    return live;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final folders = ref.watch(mangaFoldersProvider);
    final scan = ref.watch(mangaScanProvider);
    final list = ref.watch(mangaLibraryListProvider);
    final routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final tabVisible = Visibility.of(context);
    final library = _libraryFor(active: routeCurrent && tabVisible);
    final searchQuery = ref.watch(mangaSearchQueryProvider);
    final selectedGenres = ref.watch(selectedMangaGenresProvider);
    final shelf = ref.watch(mangaShelfProvider);
    final filteredShelf = shelf.inCollections || shelf.status != null;
    final genreFacets = mangaGenreFacetsFrom(
      library.value ?? _lastLibrary?.value ?? const <Manga>[],
    );

    final showDesktopChrome = MediaQuery.sizeOf(context).width >= 600;
    final scaffold = Scaffold(
      backgroundColor: tokens.pageSurface,
      body: SafeArea(
        child: Column(
          children: [
            if (showDesktopChrome) const CustomTitleBar(),
            LibraryToolbar(
              showMenu: true,
              actions: [
                GenreFilterToolbarButton(
                  key: const ValueKey('manga-genre-filter-button'),
                  badgeKey: const ValueKey('manga-genre-filter-badge'),
                  activeCount: selectedGenres.activeCount,
                  onTap: () => showGenreFilterSheet(
                    context,
                    title: l10n.genreFilterTitle,
                    facets: genreFacets,
                    initialSelection: selectedGenres,
                    onChanged: ref
                        .read(selectedMangaGenresProvider.notifier)
                        .setSelection,
                  ),
                ),
                LibraryToolbarAction(
                  key: const ValueKey('manga-search-button'),
                  tooltip: l10n.librarySearch,
                  selected: _searchOpen,
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(AppIcons.search, size: 22),
                      if (searchQuery.isNotEmpty && !_searchOpen)
                        Positioned(
                          key: const ValueKey('manga-search-active-dot'),
                          top: -2,
                          right: -2,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                  onTap: _toggleSearch,
                ),
                LibraryToolbarAction(
                  key: const ValueKey('manga-view-toggle'),
                  tooltip: list ? l10n.libraryGrid : l10n.libraryList,
                  icon: Icon(list ? AppIcons.all : AppIcons.list),
                  onTap: () =>
                      ref.read(mangaLibraryListProvider.notifier).toggle(),
                ),
                LibraryToolbarAction(
                  key: const ValueKey('manga-toolbar-add-folder'),
                  tooltip: l10n.mangaAddFolder,
                  icon: const Icon(AppIcons.addFolder),
                  onTap: scan.running
                      ? null
                      : () => addMangaFolder(context, ref),
                ),
              ],
            ),
            if (_searchOpen)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: TextField(
                  key: const ValueKey('manga-search-field'),
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  textInputAction: TextInputAction.search,
                  onChanged: (value) => ref
                      .read(mangaSearchQueryProvider.notifier)
                      .setQuery(value),
                  style: Theme.of(context).textTheme.bodyLarge,
                  decoration: InputDecoration(
                    hintText: l10n.librarySearchHint,
                    prefixIcon: Icon(
                      AppIcons.search,
                      size: 21,
                      color: tokens.textMuted,
                    ),
                    filled: true,
                    fillColor: tokens.container,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.primary
                            .withValues(alpha: .7),
                        width: 1.5,
                      ),
                    ),
                    suffixIcon: searchQuery.isEmpty
                        ? null
                        : IconButton(
                            key: const ValueKey('manga-search-clear'),
                            tooltip: l10n.libraryClearSearch,
                            icon: const Icon(AppIcons.close),
                            onPressed: () {
                              _searchController.clear();
                              ref
                                  .read(mangaSearchQueryProvider.notifier)
                                  .clear();
                            },
                          ),
                  ),
                ),
              ),
            Expanded(
              child: LibraryViewport(
                notice: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (scan.running || scan.cancelling)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const LinearProgressIndicator(minHeight: 2),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.md,
                              AppSpacing.xs,
                              AppSpacing.xs,
                              AppSpacing.xs,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    scan.scanningRoot == null
                                        ? l10n.mangaScanning
                                        : '${l10n.mangaScanning} ${mangaDisplayName(scan.scanningRoot!)}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                                if (scan.canCancel || scan.cancelling)
                                  TextButton(
                                    key: const ValueKey('manga-scan-cancel'),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(64, 48),
                                    ),
                                    onPressed: scan.cancelling
                                        ? null
                                        : () => ref
                                              .read(mangaScanProvider.notifier)
                                              .cancel(),
                                    child: Text(
                                      MaterialLocalizations.of(context)
                                          .cancelButtonLabel,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    if (scan.error != null)
                      _StatusBanner(
                        icon: AppIcons.imageBroken,
                        color: scan.partial ? tokens.warning : tokens.danger,
                        title: l10n.scanProblem(
                          scan.failureReasons,
                          partial: scan.partial,
                        ),
                        detail: scan.skippedItem?.isNotEmpty == true
                            ? l10n.scanSkippedItem(
                                mangaDisplayName(scan.skippedItem!),
                              )
                            : null,
                        actionLabel:
                            scan.failureReasons.contains(
                              FailureReason.accessDenied,
                            )
                            ? l10n.folderReconnect
                            : l10n.commonRetry,
                        onAction: scan.running
                            ? null
                            : scan.failureReasons.contains(
                                FailureReason.accessDenied,
                              )
                            ? () => addMangaFolder(context, ref)
                            : () => ref
                                  .read(mangaScanProvider.notifier)
                                  .retryFailed(),
                      ),
                    if (scan.cancelled)
                      _StatusBanner(
                        icon: AppIcons.info,
                        color: tokens.textMuted,
                        title: l10n.libraryScanCancelled,
                      ),
                    if (scan.duplicateHintVisible)
                      _StatusBanner(
                        key: const ValueKey('manga-duplicate-hint'),
                        icon: AppIcons.info,
                        color: tokens.warning,
                        title: l10n.mangaDuplicateHintTitle,
                        detail: l10n.mangaDuplicateHintBody,
                        actionLabel: l10n.mangaDuplicateHintDismiss,
                        onAction: () => ref
                            .read(mangaScanProvider.notifier)
                            .dismissDuplicateHint(),
                      ),
                    if (scan.warnings.isNotEmpty)
                      _StatusBanner(
                        icon: AppIcons.shield,
                        color: tokens.warning,
                        title: l10n.mangaScanWarnings(scan.warnings.length),
                      ),
                  ],
                ),
                child: buildLibraryView(
                  context,
                  library,
                  lastLibrary: _lastLibrary?.value,
                  retry: () => ref.invalidate(mangaLibraryProvider),
                  data: (mangas) {
                    if (mangas.isEmpty && !filteredShelf) {
                      return _EmptyMangaState(
                        hasFolders: folders.isNotEmpty,
                        onAddFolder: scan.running
                            ? null
                            : () => addMangaFolder(context, ref),
                      );
                    }
                    final trimmedQuery = searchQuery.trim();
                    final hasFilters =
                        trimmedQuery.isNotEmpty ||
                        !selectedGenres.isEmpty ||
                        filteredShelf;
                    final normalizedQuery = trimmedQuery.toLowerCase();
                    final visible = hasFilters
                        ? [
                            for (final manga in mangas)
                              if ((normalizedQuery.isEmpty ||
                                      manga.title.toLowerCase().contains(
                                        normalizedQuery,
                                      )) &&
                                  selectedGenres.matches(manga.genres) &&
                                  (shelf.status == null ||
                                      manga.libraryStatus == shelf.status) &&
                                  (!shelf.inCollections ||
                                      manga.customCollections.contains(
                                        shelf.collection,
                                      )))
                                manga,
                          ]
                        : mangas;
                    final anime = shelf.collection == null
                        ? null
                        : ref
                              .watch(libraryProvider)
                              .value
                              ?.where(
                                (item) =>
                                    item.customCollections.contains(
                                      shelf.collection,
                                    ) &&
                                    item.title.toLowerCase().contains(
                                      normalizedQuery,
                                    ) &&
                                    selectedGenres.matches(item.genres),
                              )
                              .toList();
                    final animeCount = anime?.length ?? 0;
                    final collections = {
                      ...ref.watch(allCollectionsProvider),
                      for (final book in mangas) ...book.customCollections,
                    }.toList()..sort();
                    final resume = hasFilters
                        ? <Manga>[]
                        : resumableManga(mangas);
                    Widget card(BuildContext context, int index) {
                      final manga = visible[index];
                      return _MangaCard(
                        manga: manga,
                        list: list,
                        onTap: () => widget._openDetails(context, manga),
                        onShowActions: () => widget._showMangaActionsSheet(
                          context,
                          ref,
                          manga,
                          mangas,
                        ),
                      );
                    }

                    return Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1440),
                        child: CustomScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          slivers: [
                            if (resume.isNotEmpty)
                              SliverToBoxAdapter(
                                child: ResumeSection(
                                  title: l10n.mangaReadContinue,
                                  count: resume.length,
                                  itemBuilder: (_, index) {
                                    final book = resume[index];
                                    return ResumeCard(
                                      key: ValueKey('manga-resume-${book.id}'),
                                      title: book.title,
                                      cover: MangaCover(
                                        manga: book,
                                        lastScan: scan.lastScan,
                                      ),
                                      summary: l10n.mangaDetailsChapterCount(
                                        book.chapters.length,
                                      ),
                                      progress: book.progressFraction,
                                      label: l10n.mangaDetailsPosition(
                                        book.clampedChapter + 1,
                                        book.clampedPage + 1,
                                      ),
                                      tooltip: l10n.mangaReadContinue,
                                      icon: AppIcons.chapters,
                                      onTap: () =>
                                          widget._openDetails(context, book),
                                      onResume: () =>
                                          openMangaReader(context, book),
                                    );
                                  },
                                ),
                              ),
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  top: resume.isEmpty
                                      ? AppSpacing.xxs
                                      : AppSpacing.sm,
                                  bottom: AppSpacing.xxs,
                                ),
                                child: LibraryFilterStrip(
                                  prefix: 'manga',
                                  destinations: LibraryDestinations.manga(
                                    context,
                                    ref,
                                    mangas,
                                    collections,
                                  ),
                                  leading:
                                      trimmedQuery.isNotEmpty && !_searchOpen
                                      ? Center(
                                          child: InputChip(
                                            label: Text(trimmedQuery),
                                            onDeleted: () {
                                              _searchController.clear();
                                              ref
                                                  .read(
                                                    mangaSearchQueryProvider
                                                        .notifier,
                                                  )
                                                  .clear();
                                            },
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            if (shelf.inCollections) ...[
                              SliverToBoxAdapter(
                                child: CollectionChips(
                                  collections: collections,
                                  selected: shelf.collection,
                                  onSelect: (name) => ref
                                      .read(mangaShelfProvider.notifier)
                                      .select(collection: name),
                                ),
                              ),
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                  ),
                                  child: Text(
                                    l10n.libraryTitleCount(
                                      visible.length + animeCount,
                                    ),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                              ),
                            ] else if (hasFilters)
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                  ),
                                  child: Text(
                                    l10n.mangaTitleCount(visible.length),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                              ),
                            if (visible.isEmpty && animeCount == 0)
                              SliverToBoxAdapter(
                                child: _MangaFilteredEmptyState(
                                  query: trimmedQuery,
                                  onReset: _resetMangaFilters,
                                ),
                              )
                            else if (shelf.inCollections)
                              SliverList.builder(
                                itemCount: visible.length + animeCount,
                                itemBuilder: (_, index) =>
                                    index < visible.length
                                    ? CollectionTitle.manga(visible[index])
                                    : CollectionTitle.anime(
                                        anime![index - visible.length],
                                      ),
                              )
                            else if (list)
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  8,
                                  16,
                                  24,
                                ),
                                sliver: SliverList.builder(
                                  itemCount: visible.length,
                                  itemBuilder: card,
                                ),
                              )
                            else
                              LibraryGrid(
                                count: visible.length,
                                itemBuilder: card,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (LibraryDrawerHost.maybeOf(context) != null) return scaffold;
    return LayoutBuilder(
      builder: (context, constraints) => LibraryDrawerHost(
        drawer: const LibraryDrawer(mode: MediaLibraryMode.manga),
        edgeDragWidth: constraints.maxWidth < AppBreakpoints.compact
            ? constraints.maxWidth * .5
            : null,
        scrimColor: Colors.black.withValues(alpha: .62),
        onDrawerChanged: (open) =>
            ref.read(libraryDrawerOpenProvider.notifier).setOpen(open),
        child: scaffold,
      ),
    );
  }
}

class _MangaFilteredEmptyState extends StatelessWidget {
  const _MangaFilteredEmptyState({required this.query, required this.onReset});

  final String query;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    return Center(
      key: const ValueKey('manga-filtered-empty'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              query.isNotEmpty
                  ? l10n.libraryNoResultsTitle(query)
                  : l10n.libraryNothingFound,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton(
              key: const ValueKey('manga-reset-filters'),
              onPressed: onReset,
              child: Text(l10n.libraryResetFilters),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              l10n.libraryNoResultsBody,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: tokens.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyMangaState extends StatelessWidget {
  const _EmptyMangaState({required this.hasFolders, required this.onAddFolder});

  final bool hasFolders;
  final VoidCallback? onAddFolder;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.mangaEmptyTitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                hasFolders ? l10n.mangaNoMangaFound : l10n.mangaEmptyBody,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: tokens.textSecondary),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                key: const ValueKey('manga-empty-add-folder'),
                style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
                onPressed: onAddFolder,
                icon: const Icon(AppIcons.addFolder),
                label: Text(l10n.mangaAddFolder),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.detail,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Material(
        color: tokens.container,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          side: BorderSide(color: tokens.borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.labelLarge),
                    if (detail != null && detail!.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        detail!,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: tokens.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              if (actionLabel != null && onAction != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: TextButton(
                    onPressed: onAction,
                    child: Text(actionLabel!),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _mangaProgressText(BuildContext context, Manga manga) {
  if (manga.completed) return context.l10n.libraryCompleted;
  if (manga.isProgressUnresolved) {
    return context.l10n.mangaProgressUnavailable;
  }
  if (!manga.hasReadingProgress) return context.l10n.mangaNotStarted;
  final chapter = manga.resolvedChapterIndex ?? manga.clampedChapter;
  return context.l10n.mangaContinueProgress(chapter + 1, manga.clampedPage + 1);
}

List<Manga> resumableManga(List<Manga> books) {
  final active = [
    for (final book in books)
      if (book.libraryStatus == MediaStatus.active &&
          book.hasReadingProgress &&
          !book.completed &&
          !book.isProgressUnresolved &&
          book.currentPageData != null)
        book,
  ];
  active.sort((a, b) {
    final date = (b.lastReadAt?.microsecondsSinceEpoch ?? 0).compareTo(
      a.lastReadAt?.microsecondsSinceEpoch ?? 0,
    );
    return date != 0 ? date : a.id.compareTo(b.id);
  });
  return active.take(6).toList();
}

class _LibraryCover extends ConsumerWidget {
  const _LibraryCover(this.manga);

  final Manga manga;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MangaCover(
    key: ValueKey('manga-cover-${manga.id}'),
    manga: manga,
    lastScan: ref.watch(mangaScanProvider.select((scan) => scan.lastScan)),
  );
}

class _MangaCard extends StatelessWidget {
  const _MangaCard({
    required this.manga,
    required this.list,
    required this.onTap,
    required this.onShowActions,
  });
  final Manga manga;
  final bool list;
  final VoidCallback onTap, onShowActions;
  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final status = manga.libraryStatus;
    final color = switch (status) {
      MediaStatus.active => tokens.statusWatching,
      MediaStatus.planned => tokens.statusPlanned,
      MediaStatus.completed => tokens.statusCompleted,
      MediaStatus.dropped => tokens.statusDropped,
    };
    final progress = manga.hasReadingProgress && !manga.isProgressUnresolved
        ? manga.progressFraction
        : 0.0;
    final label = _mangaProgressText(context, manga);
    final short =
        manga.hasReadingProgress &&
            !manga.completed &&
            !manga.isProgressUnresolved
        ? context.l10n.mangaDetailsPosition(
            manga.clampedChapter + 1,
            manga.clampedPage + 1,
          )
        : label;
    final badge = _hasDuplicateMarker(manga)
        ? const _MangaDuplicateBadge()
        : null;
    if (list) {
      return MediaListTile(
        cardKey: ValueKey('manga-list-card-${manga.id}'),
        progressKey: ValueKey('manga-list-progress-${manga.id}'),
        title: manga.title,
        cover: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: _LibraryCover(manga),
        ),
        status: status.readingLabel(context),
        statusColor: color,
        info: short,
        progress: progress,
        progressInk: tokens.accentInk,
        percentage: '${(progress * 100).toInt()}%',
        onTap: onTap,
        onLongPress: onShowActions,
        badge: badge,
      );
    }
    return MediaGridCard(
      cardKey: ValueKey('manga-grid-card-${manga.id}'),
      progressKey: ValueKey('manga-grid-progress-${manga.id}'),
      title: manga.title,
      cover: _LibraryCover(manga),
      statusLabel: status.readingLabel(context),
      statusColor: color,
      progress: progress,
      progressInk: tokens.accentInk,
      progressLabel: short,
      progressSemantics: label,
      onTap: onTap,
      onLongPress: onShowActions,
      badge: badge,
    );
  }
}

bool _hasDuplicateMarker(Manga manga) =>
    manga.isDuplicate || manga.chapters.any((chapter) => chapter.isDuplicate);

class _MangaDuplicateBadge extends StatelessWidget {
  const _MangaDuplicateBadge();

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return LibraryCardBadge(
      label: context.l10n.mangaDuplicateBadge,
      textColor: tokens.textPrimary,
      backgroundColor: tokens.pageSurface.withValues(alpha: .82),
      borderColor: tokens.warning.withValues(alpha: .7),
      borderRadius: AppRadii.sm,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs + 1,
        vertical: 4,
      ),
    );
  }
}
