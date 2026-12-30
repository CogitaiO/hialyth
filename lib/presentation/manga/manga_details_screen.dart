import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../core/localization/metadata_messages.dart';
import '../../data/services/metadata_request.dart';
import '../../core/operation.dart';
import '../../data/services/manga_cover_cache.dart';
import '../../data/services/manga_metadata_service.dart';
import '../../data/services/metadata_sanitizer.dart';
import '../../data/services/metadata_source.dart';
import '../../data/services/manga_page_loader.dart';
import '../../domain/manga.dart';
import '../../domain/media_details.dart';
import '../../domain/media_status.dart';
import '../../providers/manga_metadata_provider.dart';
import '../../providers/manga_provider.dart';
import '../../providers/metadata_provider.dart';
import '../../theme/app_breakpoints.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/app_back_button.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/artwork_theme_scope.dart';
import '../../widgets/details_progress.dart';
import '../../widgets/dialog_cancel_button.dart';
import '../../widgets/expandable_description.dart';
import '../../widgets/manga_cover.dart';
import '../../widgets/media_metadata_actions.dart';
import '../../widgets/metadata_search_dialog.dart';
import '../../widgets/metadata_tags.dart';
import '../../widgets/primary_action_button.dart';
import '../anime_details/dialogs/collection_dialog.dart';
import '../anime_details/widgets/ambient_background.dart';
import 'reading_status.dart';
import '../library/library_load_state.dart';
import 'manga_chapter_sheet.dart';
import 'manga_reader_host.dart';
import 'remove_manga_dialog.dart';

class MangaDetailsScreen extends ConsumerStatefulWidget {
  const MangaDetailsScreen({super.key, required this.mangaId});

  final int mangaId;

  @override
  ConsumerState<MangaDetailsScreen> createState() => _MangaDetailsScreenState();
}

class _MangaDetailsScreenState extends ConsumerState<MangaDetailsScreen> {
  bool _busy = false;
  MetadataRequest? _metadataRequest;

  @override
  void dispose() {
    _metadataRequest?.cancel();
    super.dispose();
  }

  List<Manga>? _lastLibrary;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirmRemoveTitle(BuildContext context, Manga manga) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => inheritAppTheme(context, RemoveMangaDialog(manga.title)),
    );
    return result ?? false;
  }

  Future<void> _removeFromLibrary(BuildContext context, Manga manga) async {
    if (_busy || !await _confirmRemoveTitle(context, manga)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    final outcome = await ref
        .read(mangaScanProvider.notifier)
        .removeMangaFromLibrary(manga);
    if (!mounted || !context.mounted) return;
    setState(() => _busy = false);
    if (outcome is Applied<void>) {
      Navigator.of(this.context).maybePop();
    } else {
      _showMessage(context.l10n.commonOperationFailed);
    }
  }

  Future<void> _fetchMetadata(BuildContext context, Manga manga) async {
    await _runMetadata(context, manga);
  }

  Future<void> _runMetadata(
    BuildContext context,
    Manga manga, {
    MetadataCandidate? candidate,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    late final MangaLookupResult result;
    try {
      final controller = ref.read(mangaMetadataProvider);
      final usesDefaultSource =
          candidate == null &&
          !(manga.hasMetadata &&
              controller.sources.any(
                (site) => site.id == manga.metadataSource,
              ));
      final job = _metadataRequest = MetadataRequest(
        isCancelled: () =>
            !mounted ||
            widget.mangaId != manga.id ||
            (usesDefaultSource &&
                ref.read(mangaMetadataProvider).sourceId !=
                    controller.sourceId),
      );
      result = candidate == null
          ? await controller.lookup(manga, request: job)
          : await controller.selectCandidate(manga, candidate, request: job);
    } catch (error) {
      if (mounted && context.mounted) {
        _showMessage(context.l10n.mangaMetadataFailed);
      }
      return;
    } finally {
      _metadataRequest = null;
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || !context.mounted) return;
    if (result.issue case final issue?) {
      if (issue.reason != MetadataReason.cancelled) {
        _showMessage(
          context.l10n.metadataMessage(
            issue.reason,
            retryAfter: issue.retryAfter,
          ),
        );
      }
      return;
    }
    if (result.applied) {
      _showMessage(context.l10n.mangaMetadataUpdated);
      return;
    }
    if (!result.needsManualSelection) {
      _showMessage(context.l10n.mangaMetadataFailed);
      return;
    }
    await _openSearchDialog(
      context,
      manga,
      initialQuery: result.query,
      initialCandidates: result.candidates,
    );
  }

  Future<void> _openSearchDialog(
    BuildContext context,
    Manga manga, {
    String? initialQuery,
    List<MangaMetadataCandidate>? initialCandidates,
  }) async {
    final controller = ref.read(mangaMetadataProvider);
    final candidate = await showDialog<MangaMetadataCandidate>(
      context: context,
      builder: (_) => inheritAppTheme(
        context,
        MetadataSearchDialog(
          idPrefix: 'manga-metadata',
          initialQuery: initialQuery ?? cleanMangaTitle(manga.title),
          searchHint: context.l10n.mangaMetadataSearchHint,
          initialCandidates: initialCandidates,
          sources: controller.sources,
          defaultSourceId: controller.sourceId,
          kind: MetadataKind.manga,
        ),
      ),
    );
    if (candidate == null || !mounted || !context.mounted) return;
    await _runMetadata(context, manga, candidate: candidate);
  }

  Future<void> _openCoverDialog(BuildContext context, Manga manga) async {
    if (_busy || !manga.chapters.any((chapter) => chapter.pages.isNotEmpty)) {
      return;
    }
    final selection = await showDialog<_MangaCoverSelection>(
      context: context,
      builder: (_) => inheritAppTheme(context, _MangaCoverDialog(manga: manga)),
    );
    if (selection == null || !mounted) return;
    if (selection.reset) {
      await _resetManualCover(manga);
      return;
    }
    final chapter = manga.chapters[selection.chapter];
    final page = chapter.pages[selection.page];
    await _applyManualCover(
      manga,
      chapter,
      page,
      selection.page,
      selection.focus,
    );
  }

  Future<void> _openMetadataOptions(BuildContext context, Manga manga) async {
    if (_busy) return;
    final controller = ref.read(mangaMetadataProvider);
    final defaultSource = controller.sources.firstWhere(
      (source) => source.id == controller.sourceId,
      orElse: () => controller.sources.first,
    );
    final action = await showMediaMetadataActions(
      context,
      idPrefix: 'manga-metadata',
      sourceName: defaultSource.displayName,
    );
    if (!mounted || !context.mounted || action == null) return;
    switch (action) {
      case MediaMetadataAction.fetch:
        await _fetchMetadata(context, manga);
      case MediaMetadataAction.search:
        await _openSearchDialog(context, manga);
    }
  }

  Future<void> _changeStatus(BuildContext context, MediaDetails item) async {
    final l10n = context.l10n;
    final status = await showAppSheet<MediaStatus>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => inheritAppTheme(
        context,
        SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(title: Text(l10n.mangaReadingStatus)),
                for (final choice in MediaStatus.values)
                  ListTile(
                    key: ValueKey('manga-status-${choice.name}'),
                    selected: choice == item.status,
                    leading: Icon(choice.readingIcon),
                    title: Text(choice.readingLabel(context)),
                    trailing: choice == item.status
                        ? const Icon(AppIcons.checkCircle)
                        : null,
                    onTap: () => Navigator.pop(sheet, choice),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (status == null || !mounted || widget.mangaId != item.id) return;
    try {
      final saved = await ref
          .read(mangaRepoProvider)
          .updateReadingStatus(item.id, status);
      if (!saved) _showMessage(l10n.commonOperationFailed);
    } catch (_) {
      _showMessage(l10n.commonOperationFailed);
    }
  }

  void _showStatistics(BuildContext context, Manga manga) {
    final l10n = context.l10n;
    final dates = MaterialLocalizations.of(context);
    final rows = {
      l10n.detailsAdded: dates.formatMediumDate(manga.dateAdded),
      l10n.mangaChapterSheetTitle: '${manga.chapters.length}',
      l10n.mangaTotalPages: '${manga.totalPages}',
      l10n.detailsProgressLabel: manga.isProgressUnresolved
          ? l10n.mangaProgressUnavailable
          : manga.hasReadingProgress
          ? '${(manga.progressFraction * 100).floor()}%'
          : l10n.mangaNotStarted,
      if (manga.lastReadAt case final date?)
        l10n.mangaLastRead: dates.formatMediumDate(date),
      if (manga.customCollections.isNotEmpty)
        l10n.libraryCollections: manga.customCollections.join(', '),
    };
    showDialog<void>(
      context: context,
      builder: (dialog) => inheritAppTheme(
        context,
        AlertDialog(
          scrollable: true,
          title: Text(l10n.detailsStatistics),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final row in rows.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text('${row.key}: ${row.value}'),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(l10n.dialogClose),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _applyManualCover(
    Manga manga,
    MangaChapter chapter,
    MangaPage page,
    int pageIndex,
    MangaCoverFocus focus,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final loadErrorMessage = context.l10n.mangaCoverError;
    final saveErrorMessage = context.l10n.mangaCoverSaveFailed;
    final coverDirectory = ref.read(mangaCoverDirectoryProvider);
    final repository = ref.read(mangaRepoProvider);
    MangaPageLoader? loader;
    String? message;
    try {
      loader = MangaPageLoader();
      final bytes = await loader.prepareChapter([page], page);
      try {
        final coverCache = MangaCoverCache(coverDirectory);
        final key =
            'manual|${manga.sourceKey}|${chapter.stableKey}|$pageIndex|'
            '${page.archiveEntry ?? page.source}|${focus.name}';
        final path = await coverCache.store(key, bytes);
        if (path == null) {
          throw StateError('Could not cache cover');
        }
        await repository.setManualCover(manga.id, path, focus: focus);
      } catch (_) {
        message = saveErrorMessage;
      }
    } catch (_) {
      message = loadErrorMessage;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (message != null) _showMessage(message);
      }
      await loader?.dispose();
    }
  }

  Future<void> _resetManualCover(Manga manga) async {
    if (_busy) return;
    setState(() => _busy = true);
    final errorMessage = context.l10n.mangaCoverSaveFailed;
    String? message;
    try {
      await ref.read(mangaRepoProvider).setManualCover(manga.id, null);
    } catch (_) {
      message = errorMessage;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (message != null) _showMessage(message);
      }
    }
  }

  Future<void> _showChapters(
    BuildContext context,
    Manga manga, {
    Color? artworkColor,
    String? artworkSource,
  }) async {
    final scan = ref.read(mangaScanProvider.notifier);
    final selected = await showMangaChapterSheet(
      context,
      manga,
      currentChapter: manga.resolvedChapterIndex ?? manga.clampedChapter,
      artworkColor: artworkColor,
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
    if (selected == null || !mounted || !context.mounted) return;
    await openMangaReader(context, manga, chapterIndex: selected);
  }

  Future<void> _mergeDuplicate(Manga manga, Manga duplicate) async {
    if (_busy) return;
    setState(() => _busy = true);
    final outcome = await ref
        .read(mangaScanProvider.notifier)
        .mergeDuplicateTitles(manga, duplicate);
    if (!mounted) return;
    setState(() => _busy = false);
    if (outcome is Partial<void>) {
      _showMessage(context.l10n.mangaMergedPartial);
    } else if (outcome is OperationFailure) {
      _showMessage(context.l10n.commonOperationFailed);
    }
  }

  Future<void> _hideDuplicate(Manga duplicate) async {
    if (_busy) return;
    setState(() => _busy = true);
    final outcome = await ref
        .read(mangaScanProvider.notifier)
        .hideDuplicateTitle(duplicate);
    if (!mounted) return;
    setState(() => _busy = false);
    if (outcome is Applied<void>) {
      Navigator.of(context).maybePop();
    } else {
      _showMessage(context.l10n.commonOperationFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stream = ref.watch(mangaByIdProvider(widget.mangaId));
    return Scaffold(
      backgroundColor: context.appTheme.pageSurface,
      body: SafeArea(
        child: buildLibraryView(
          context,
          stream,
          details: true,
          retry: () => ref.invalidate(mangaByIdProvider(widget.mangaId)),
          data: (manga) {
            final metadataRegistry = ref.watch(metadataRegistryProvider);
            final coverState = MangaCoverCache.resolveState(manga);
            final coverPath = coverState.isError ? null : coverState.path;
            void coverChanged(MangaCoverState state) {
              if (!mounted || !state.isReady || state.path == coverPath) return;
              // A truncated image can pass the header probe. The widget has
              // recorded that failure; resolve the accent from its fallback.
              if (MangaCoverCache.resolveState(manga).path == state.path) {
                setState(() {});
              }
            }

            final metadataController = ref.watch(mangaMetadataProvider);
            final defaultMetadataSourceName = metadataController.sources
                .firstWhere(
                  (source) => source.id == metadataController.sourceId,
                  orElse: () => metadataController.sources.first,
                )
                .displayName;
            final routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
            final liveLibrary = routeCurrent
                ? ref.watch(mangaLibraryProvider).value
                : null;
            if (liveLibrary != null) _lastLibrary = liveLibrary;
            final library = liveLibrary ?? _lastLibrary ?? const <Manga>[];
            final duplicates = _linkedDuplicates(manga, library);
            return ArtworkThemeScope(
              artworkSource: coverPath,
              builder: (context) {
                final tokens = context.appTheme;
                final coverColor = tokens.artworkColor;
                final actions = _buildActions(
                  context,
                  manga,
                  artworkColor: coverColor,
                  artworkSource: coverPath,
                );
                final progress = _buildProgress(context, manga);
                final sections = _buildInfoSections(
                  context,
                  manga,
                  registry: metadataRegistry,
                  duplicates: duplicates,
                  defaultMetadataSourceName: defaultMetadataSourceName,
                );
                return Stack(
                  children: [
                    if (coverColor != null)
                      Positioned(
                        key: const ValueKey('manga-details-backdrop'),
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 440,
                        child: AmbientBackground(color: coverColor),
                      ),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final wide =
                            constraints.maxWidth >=
                            AppBreakpoints.detailTwoColumnThreshold;
                        if (!wide) {
                          return SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.md,
                              AppSpacing.xs,
                              AppSpacing.md,
                              AppSpacing.xl,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 860,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _backButton(context),
                                    const SizedBox(height: AppSpacing.xs),
                                    _DetailsHeader(
                                      manga: manga,
                                      onCoverChanged: coverChanged,
                                    ),
                                    if (progress != null) ...[
                                      const SizedBox(height: AppSpacing.md),
                                      progress,
                                    ],
                                    const SizedBox(height: AppSpacing.sm),
                                    _readButton(context, manga),
                                    const SizedBox(height: AppSpacing.xs),
                                    actions,
                                    ...sections,
                                  ],
                                ),
                              ),
                            ),
                          );
                        }
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              maxWidth: AppBreakpoints.maxContentDetails,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.lg,
                                AppSpacing.xs,
                                AppSpacing.lg,
                                AppSpacing.lg,
                              ),
                              child: Column(
                                children: [
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: _backButton(context),
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                  Expanded(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SizedBox(
                                          width: 280,
                                          child: SingleChildScrollView(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                AspectRatio(
                                                  aspectRatio: 2 / 3,
                                                  child: ClipRRect(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          AppRadii.lg,
                                                        ),
                                                    child: MangaCover(
                                                      key: ValueKey(
                                                        'manga-cover-${manga.id}',
                                                      ),
                                                      manga: manga,
                                                      onStateChanged:
                                                          coverChanged,
                                                    ),
                                                  ),
                                                ),
                                                if (progress != null) ...[
                                                  const SizedBox(
                                                    height: AppSpacing.md,
                                                  ),
                                                  progress,
                                                ],
                                                const SizedBox(
                                                  height: AppSpacing.sm,
                                                ),
                                                _readButton(context, manga),
                                                const SizedBox(
                                                  height: AppSpacing.xs,
                                                ),
                                                actions,
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.xl),
                                        Expanded(
                                          child: SingleChildScrollView(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                _MangaHeaderInfo(
                                                  manga: manga,
                                                  titleStyle: Theme.of(context)
                                                      .textTheme
                                                      .displayLarge,
                                                  titleMaxLines: 2,
                                                ),
                                                ...sections,
                                              ],
                                            ),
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
                      },
                    ),
                    if (_busy)
                      const Positioned(
                        key: ValueKey('manga-details-busy'),
                        top: 0,
                        left: 0,
                        right: 0,
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _backButton(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: AppBackButton(
      key: const ValueKey('details-back'),
      onPressed: () => Navigator.of(context).maybePop(),
    ),
  );

  Widget _readButton(BuildContext context, Manga manga) {
    final l10n = context.l10n;
    return PrimaryActionButton(
      buttonKey: const ValueKey('manga-details-read'),
      icon: AppIcons.play,
      label: manga.hasReadingProgress && !manga.completed
          ? l10n.mangaReadContinue
          : l10n.mangaReadStart,
      onPressed: () => openMangaReader(context, manga),
    );
  }

  Widget? _buildProgress(BuildContext context, Manga manga) {
    if (manga.chapters.isEmpty) return null;
    final l10n = context.l10n;
    final unresolved = manga.isProgressUnresolved;
    final started = manga.hasReadingProgress;
    final value = unresolved || !started
        ? 0.0
        : manga.progressFraction.clamp(0.0, 1.0).toDouble();
    final label = unresolved
        ? l10n.mangaProgressUnavailable
        : started
        ? l10n.mangaDetailsPosition(
            manga.clampedChapter + 1,
            manga.clampedPage + 1,
          )
        : l10n.mangaNotStarted;
    return DetailsProgress(
      progressKey: const ValueKey('manga-details-progress'),
      label: label,
      percent: unresolved ? null : '${(value * 100).toInt()}%',
      value: value,
      semanticsLabel: l10n.detailsProgressLabel,
      muted: unresolved,
    );
  }

  Widget _buildActions(
    BuildContext context,
    Manga manga, {
    Color? artworkColor,
    String? artworkSource,
  }) {
    final l10n = context.l10n;
    final hasAnyPages = manga.chapters.any(
      (chapter) => chapter.pages.isNotEmpty,
    );
    final item = MediaDetails.manga(manga, cover: artworkSource);
    return _DetailsActionGrid(
      actions: [
        _DetailsAction(
          key: const ValueKey('manga-details-chapters'),
          icon: AppIcons.chapters,
          label: l10n.mangaChaptersButton,
          onPressed: () => _showChapters(
            context,
            manga,
            artworkColor: artworkColor,
            artworkSource: artworkSource,
          ),
        ),
        _DetailsAction(
          key: const ValueKey('manga-set-cover'),
          icon: AppIcons.image,
          label: l10n.mangaSetCover,
          onPressed: _busy || !hasAnyPages
              ? null
              : () => _openCoverDialog(context, manga),
        ),
        _DetailsAction(
          key: const ValueKey('manga-metadata-action'),
          icon: AppIcons.info,
          label: l10n.detailsMetadata,
          onPressed: _busy ? null : () => _openMetadataOptions(context, manga),
        ),
        _DetailsAction(
          key: const ValueKey('manga-reading-status'),
          icon: item.status.readingIcon,
          label: item.status.readingLabel(context),
          onPressed: () => _changeStatus(context, item),
        ),
        _DetailsAction(
          key: const ValueKey('manga-add-collection'),
          icon: AppIcons.collectionAdd,
          label: l10n.detailsCollection,
          onPressed: () => showMediaCollectionDialog(
            context,
            item,
            accentColor: artworkColor,
          ),
        ),
        _DetailsAction(
          key: const ValueKey('manga-statistics'),
          icon: AppIcons.stats,
          label: l10n.detailsStatistics,
          onPressed: () => _showStatistics(context, manga),
        ),
        _DetailsAction(
          key: const ValueKey('manga-details-remove'),
          icon: AppIcons.delete,
          label: l10n.mangaDetailsRemoveShort,
          danger: true,
          onPressed: () => _removeFromLibrary(context, manga),
        ),
      ],
    );
  }

  List<Widget> _buildInfoSections(
    BuildContext context,
    Manga manga, {
    required MetadataRegistry registry,
    required List<Manga> duplicates,
    required String defaultMetadataSourceName,
  }) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    final description = MetadataSanitizer.cleanDescription(
      manga.description ?? '',
    );
    final hasDescription = description.trim().isNotEmpty;
    final hasMetadataContent =
        manga.hasMetadata ||
        hasDescription ||
        manga.alternativeTitles.isNotEmpty ||
        manga.genres.isNotEmpty;
    return [
      if (duplicates.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.lg),
        Text(
          l10n.mangaDetailsDuplicates,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final duplicate in duplicates)
          _DuplicateTile(
            manga: duplicate,
            onMerge: () => _mergeDuplicate(manga, duplicate),
            onHide: () => _hideDuplicate(duplicate),
          ),
      ],
      if (hasDescription) ...[
        const SizedBox(height: AppSpacing.lg),
        Text(
          l10n.mangaDetailsDescription,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpacing.xs),
        ExpandableDescription(text: description),
      ],
      if (manga.alternativeTitles.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.lg),
        MetadataTagSection(
          key: const ValueKey('manga-details-alternative-titles'),
          title: l10n.mangaDetailsAlternativeTitles,
          tags: manga.alternativeTitles,
        ),
      ],
      if (manga.genres.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.lg),
        MetadataTagSection(
          key: const ValueKey('manga-details-genres'),
          title: l10n.detailsGenres,
          tags: manga.genres,
        ),
      ],
      const SizedBox(height: AppSpacing.lg),
      if (!hasMetadataContent) ...[
        Text(
          l10n.detailsMetadata,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          l10n.metadataDetailsNone(defaultMetadataSourceName),
          key: const ValueKey('manga-metadata-empty'),
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: tokens.textMuted),
        ),
      ] else if (manga.hasMetadata) ...[
        Text(
          l10n.detailsMetadata,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _metadataSourceLine(context, manga, registry),
          key: const ValueKey('manga-metadata-source'),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: tokens.textSecondary),
        ),
      ],
    ];
  }

  String _metadataSourceLine(
    BuildContext context,
    Manga manga,
    MetadataRegistry registry,
  ) {
    final rawSource = manga.metadataSource?.trim();
    final sourceName = rawSource == null || rawSource.isEmpty
        ? '—'
        : registry.byId(rawSource)?.displayName ?? rawSource;
    final updated = manga.metadataUpdatedAt;
    final date = updated == null
        ? ''
        : '${updated.year.toString().padLeft(4, '0')}-'
              '${updated.month.toString().padLeft(2, '0')}-'
              '${updated.day.toString().padLeft(2, '0')}';
    return context.l10n.mangaDetailsMetadataSource(
      sourceName,
      date.isEmpty ? '—' : date,
    );
  }

  static List<Manga> _linkedDuplicates(Manga manga, List<Manga> library) {
    if (manga.duplicateSourceKeys.isEmpty) return const [];
    return [
      for (final item in library)
        if (manga.duplicateSourceKeys.contains(item.sourceKey)) item,
    ];
  }
}

class _DetailsHeader extends StatelessWidget {
  const _DetailsHeader({required this.manga, required this.onCoverChanged});

  final Manga manga;
  final ValueChanged<MangaCoverState> onCoverChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final ultraCompact = constraints.maxWidth < 340;
        final compact = constraints.maxWidth < 480;
        final coverWidth = ultraCompact ? 112.0 : (compact ? 136.0 : 160.0);
        final gap = ultraCompact ? AppSpacing.sm : AppSpacing.md;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: coverWidth,
              child: AspectRatio(
                aspectRatio: 2 / 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.lg),
                  child: MangaCover(
                    key: ValueKey('manga-cover-${manga.id}'),
                    manga: manga,
                    onStateChanged: onCoverChanged,
                  ),
                ),
              ),
            ),
            SizedBox(width: gap),
            Expanded(
              child: _MangaHeaderInfo(
                manga: manga,
                titleStyle: Theme.of(context).textTheme.headlineSmall,
                titleMaxLines: 3,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MangaHeaderInfo extends StatelessWidget {
  const _MangaHeaderInfo({
    required this.manga,
    required this.titleStyle,
    required this.titleMaxLines,
  });

  final Manga manga;
  final TextStyle? titleStyle;
  final int titleMaxLines;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final meta = <String>[
      if (manga.author.trim().isNotEmpty)
        '${l10n.mangaDetailsAuthor}: ${manga.author}',
      if (manga.status != null && manga.status!.trim().isNotEmpty)
        '${l10n.mangaDetailsStatus}: ${manga.status}',
      if (manga.year != null) '${l10n.mangaDetailsYear}: ${manga.year}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          manga.title,
          style: titleStyle,
          maxLines: titleMaxLines,
          overflow: TextOverflow.ellipsis,
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xxs),
          Text(
            meta.join(' · '),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: tokens.textSecondary),
          ),
        ],
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xxs,
          children: [
            MetadataTag(
              label: l10n.mangaDetailsChapterCount(manga.chapters.length),
            ),
            if (manga.isDuplicate)
              MetadataTag(
                label: l10n.mangaDuplicateBadge,
                color: tokens.warning,
              ),
            if (manga.isAssembledTitle)
              MetadataTag(
                label: l10n.mangaMergedBadge(manga.mergedSourceKeys.length),
              ),
          ],
        ),
      ],
    );
  }
}

class _DetailsAction {
  const _DetailsAction({
    required this.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.danger = false,
  });

  final Key key;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool danger;
}

class _DetailsActionGrid extends StatelessWidget {
  const _DetailsActionGrid({required this.actions});

  final List<_DetailsAction> actions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final labelLine = scaler.scale(12) * (16 / 12);
    final tileHeight = math.max(64.0, 8 + 20 + 4 + labelLine * 2);
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = AppSpacing.xs;
        final columns = constraints.maxWidth >= 520 ? 4 : 2;
        final cellWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final action in actions)
              SizedBox(
                width: cellWidth,
                height: tileHeight,
                child: OutlinedButton(
                  key: action.key,
                  style: OutlinedButton.styleFrom(
                    minimumSize: Size(64, tileHeight),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                      vertical: 4,
                    ),
                    foregroundColor: action.danger
                        ? tokens.danger
                        : tokens.textPrimary,
                    disabledForegroundColor: tokens.textDisabled,
                    backgroundColor: tokens.container,
                    disabledBackgroundColor: tokens.container.withValues(
                      alpha: 0.45,
                    ),
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.card),
                    ),
                  ),
                  onPressed: action.onPressed,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(action.icon, size: 20),
                      const SizedBox(height: 4),
                      Text(
                        action.label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DuplicateTile extends StatelessWidget {
  const _DuplicateTile({
    required this.manga,
    required this.onMerge,
    required this.onHide,
  });

  final Manga manga;
  final VoidCallback onMerge;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  manga.title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  manga.relativePath.isEmpty
                      ? manga.rootPath
                      : manga.relativePath,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xxs,
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: onMerge,
                child: Text(l10n.mangaMergeDuplicates),
              ),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: onHide,
                child: Text(l10n.mangaHideExtraCopy),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MangaCoverSelection {
  const _MangaCoverSelection({
    required this.chapter,
    required this.page,
    required this.focus,
  }) : reset = false;

  const _MangaCoverSelection.reset()
    : chapter = 0,
      page = 0,
      focus = MangaCoverFocus.left,
      reset = true;

  final int chapter;
  final int page;
  final MangaCoverFocus focus;
  final bool reset;
}

class _MangaCoverDialog extends StatefulWidget {
  const _MangaCoverDialog({required this.manga});

  final Manga manga;

  @override
  State<_MangaCoverDialog> createState() => _MangaCoverDialogState();
}

class _MangaCoverDialogState extends State<_MangaCoverDialog> {
  late int _chapterIndex;
  late final TextEditingController _pageController;
  MangaCoverFocus _focus = MangaCoverFocus.left;
  String? _error;

  @override
  void initState() {
    super.initState();
    _chapterIndex = widget.manga.chapters.isEmpty
        ? 0
        : widget.manga.clampedChapter;
    final pages = widget.manga.chapters.isEmpty
        ? const <MangaPage>[]
        : widget.manga.chapters[_chapterIndex].pages;
    final initialPage = pages.isEmpty ? 0 : widget.manga.clampedPage + 1;
    _pageController = TextEditingController(text: '$initialPage');
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _selectChapter(int? value) {
    if (value == null || value < 0 || value >= widget.manga.chapters.length) {
      return;
    }
    final pages = widget.manga.chapters[value].pages;
    final current = int.tryParse(_pageController.text.trim());
    final next = pages.isEmpty ? 1 : (current ?? 1).clamp(1, pages.length);
    setState(() {
      _chapterIndex = value;
      _error = null;
      _pageController.text = '$next';
    });
  }

  void _submit() {
    final l10n = context.l10n;
    final chapters = widget.manga.chapters;
    if (chapters.isEmpty || chapters[_chapterIndex].pages.isEmpty) {
      setState(() => _error = l10n.mangaCoverNoPages);
      return;
    }
    final chapter = chapters[_chapterIndex];
    final page = int.tryParse(_pageController.text.trim());
    if (page == null || page < 1 || page > chapter.pages.length) {
      setState(() => _error = l10n.mangaCoverInvalidPage);
      return;
    }
    Navigator.of(context).pop(
      _MangaCoverSelection(
        chapter: _chapterIndex,
        page: page - 1,
        focus: _focus,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    final chapters = widget.manga.chapters;
    final chapter = chapters.isEmpty ? null : chapters[_chapterIndex];
    final pageCount = chapter?.pages.length ?? 0;
    final focusOptions = [
      (MangaCoverFocus.left, l10n.mangaCoverFocusLeft),
      (MangaCoverFocus.center, l10n.mangaCoverFocusCenter),
      (MangaCoverFocus.right, l10n.mangaCoverFocusRight),
    ];
    return AlertDialog(
      key: const ValueKey('manga-cover-dialog'),
      scrollable: true,
      title: Text(l10n.mangaSetCover),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<int>(
              key: const ValueKey('manga-cover-chapter'),
              initialValue: _chapterIndex,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: l10n.mangaChapterSheetTitle,
              ),
              items: [
                for (var i = 0; i < chapters.length; i++)
                  DropdownMenuItem<int>(
                    key: ValueKey('manga-cover-chapter-$i'),
                    value: i,
                    child: Text(
                      chapters[i].title.trim().isEmpty
                          ? '${i + 1}'
                          : chapters[i].title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _selectChapter,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const ValueKey('manga-cover-page'),
              controller: _pageController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: l10n.mangaCoverPage,
                helperText: pageCount > 0
                    ? l10n.mangaChapterPageCount(pageCount)
                    : null,
                suffixText: pageCount > 0 ? '/ $pageCount' : null,
                errorText: _error,
                errorMaxLines: 3,
                errorStyle: TextStyle(color: tokens.danger),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              l10n.mangaCoverFocus,
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              l10n.mangaCoverFocusHint,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: tokens.textMuted),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final option in focusOptions)
                  ChoiceChip(
                    key: ValueKey('manga-cover-focus-${option.$1.name}'),
                    label: Text(option.$2),
                    selected: _focus == option.$1,
                    showCheckmark: true,
                    onSelected: (_) => setState(() => _focus = option.$1),
                  ),
              ],
            ),
            if (MangaCoverCache.isManualCoverSourceKey(
              widget.manga.coverSourceKey,
            )) ...[
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('manga-reset-cover'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(64, 48),
                    foregroundColor: tokens.danger,
                  ),
                  onPressed: () =>
                      Navigator.of(context)
                          .pop(const _MangaCoverSelection.reset()),
                  icon: const Icon(AppIcons.restore, size: 18),
                  label: Text(l10n.mangaResetCover),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        DialogCancelButton(onPressed: () => Navigator.of(context).pop()),
        FilledButton(
          key: const ValueKey('manga-cover-save'),
          style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
          onPressed: _submit,
          child: Text(l10n.dialogSave),
        ),
      ],
    );
  }
}
