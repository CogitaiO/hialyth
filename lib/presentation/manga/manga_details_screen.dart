import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../data/services/manga_cover_cache.dart';
import '../../data/services/manga_metadata_service.dart';
import '../../data/services/metadata_sanitizer.dart';
import '../../data/services/manga_page_loader.dart';
import '../../domain/manga.dart';
import '../../providers/manga_metadata_provider.dart';
import '../../providers/manga_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/app_back_button.dart';
import '../../widgets/destructive_action.dart';
import '../../widgets/manga_cover.dart';
import 'manga_chapter_sheet.dart';
import 'manga_reader_host.dart';

class MangaDetailsScreen extends ConsumerStatefulWidget {
  const MangaDetailsScreen({super.key, required this.mangaId});

  final int mangaId;

  @override
  ConsumerState<MangaDetailsScreen> createState() => _MangaDetailsScreenState();
}

class _MangaDetailsScreenState extends ConsumerState<MangaDetailsScreen> {
  bool _busy = false;

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirmRemoveTitle(Manga manga) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          key: const ValueKey('manga-remove-title-dialog'),
          title: Text(l10n.mangaRemoveTitleConfirmTitle(manga.title)),
          content: Text(l10n.mangaRemoveTitleConfirmBody),
          actions: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.dialogCancel),
            ),
            FilledButton(
              key: const ValueKey('manga-remove-title-confirm'),
              style: destructiveConfirmButtonStyle(dialogContext),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.dialogRemove),
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  Future<void> _removeFromLibrary(Manga manga) async {
    if (!await _confirmRemoveTitle(manga)) return;
    if (!mounted) return;
    await ref.read(mangaScanProvider.notifier).removeMangaFromLibrary(manga);
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _fetchMetadata(Manga manga) async {
    if (_busy) return;
    setState(() => _busy = true);
    final result = await ref.read(mangaMetadataProvider).lookup(manga);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.applied) {
      _showMessage(context.l10n.mangaMetadataUpdated);
      return;
    }
    if (!result.needsManualSelection) {
      _showMessage(context.l10n.mangaMetadataFailed);
      return;
    }
    await _openSearchDialog(
      manga,
      initialQuery: result.query,
      initialCandidates: result.candidates,
    );
  }

  Future<void> _openSearchDialog(
    Manga manga, {
    String? initialQuery,
    List<MangaMetadataCandidate>? initialCandidates,
  }) async {
    final candidate = await showDialog<MangaMetadataCandidate>(
      context: context,
      builder: (_) => _MangaMetadataSearchDialog(
        initialQuery: initialQuery ?? cleanMangaTitle(manga.title),
        initialCandidates: initialCandidates,
      ),
    );
    if (candidate == null || !mounted) return;
    setState(() => _busy = true);
    final updated = await ref
        .read(mangaMetadataProvider)
        .selectCandidate(manga, candidate);
    if (!mounted) return;
    setState(() => _busy = false);
    _showMessage(
      updated == null
          ? context.l10n.mangaMetadataFailed
          : context.l10n.mangaMetadataUpdated,
    );
  }

  Future<void> _openCoverDialog(Manga manga) async {
    if (_busy || !manga.chapters.any((chapter) => chapter.pages.isNotEmpty)) {
      return;
    }
    final selection = await showDialog<_MangaCoverSelection>(
      context: context,
      builder: (_) => _MangaCoverDialog(manga: manga),
    );
    if (selection == null || !mounted) return;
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

  Future<void> _applyManualCover(
    Manga manga,
    MangaChapter chapter,
    MangaPage page,
    int pageIndex,
    MangaCoverFocus focus,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final errorMessage = context.l10n.mangaCoverError;
    final coverDirectory = ref.read(mangaCoverDirectoryProvider);
    final repository = ref.read(mangaRepoProvider);
    MangaPageLoader? loader;
    String? message;
    try {
      loader = MangaPageLoader();
      final bytes = await loader.load(page);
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
      message = errorMessage;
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
    final errorMessage = context.l10n.mangaCoverError;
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

  Future<void> _showChapters(Manga manga) async {
    final scan = ref.read(mangaScanProvider.notifier);
    final selected = await showMangaChapterSheet(
      context,
      manga,
      currentChapter: manga.resolvedChapterIndex ?? manga.clampedChapter,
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
    if (selected == null || !mounted) return;
    await openMangaReader(context, manga, chapterIndex: selected);
  }

  Future<void> _mergeDuplicate(Manga manga, Manga duplicate) async {
    await ref
        .read(mangaScanProvider.notifier)
        .mergeDuplicateTitles(manga, duplicate);
  }

  Future<void> _hideDuplicate(Manga duplicate) async {
    await ref.read(mangaScanProvider.notifier).hideDuplicateTitle(duplicate);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final stream = ref.watch(mangaByIdProvider(widget.mangaId));
    return Scaffold(
      backgroundColor: tokens.pageSurface,
      body: SafeArea(
        child: stream.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stack) => Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(l10n.detailsError('$error')),
            ),
          ),
          data: (manga) {
            if (manga == null) {
              return _DetailsError(
                message: l10n.detailsTitleNotFound,
                onBack: () => Navigator.of(context).maybePop(),
              );
            }
            final library =
                ref.watch(mangaLibraryProvider).value ?? const <Manga>[];
            final duplicates = _linkedDuplicates(manga, library);
            return Column(
              children: [
                _DetailsTopBar(
                  title: l10n.mangaDetailsTitle,
                  onBack: () => Navigator.of(context).maybePop(),
                ),
                if (_busy) const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.xl,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 860),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _DetailsHeader(manga: manga),
                            const SizedBox(height: AppSpacing.md),
                            Wrap(
                              spacing: AppSpacing.xs,
                              runSpacing: AppSpacing.xs,
                              children: [
                                FilledButton.icon(
                                  key: const ValueKey('manga-details-read'),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(64, 48),
                                  ),
                                  onPressed: () =>
                                      openMangaReader(context, manga),
                                  icon: const Icon(AppIcons.play, size: 18),
                                  label: Text(
                                    manga.hasReadingProgress && !manga.completed
                                        ? l10n.mangaReadContinue
                                        : l10n.mangaReadStart,
                                  ),
                                ),
                                OutlinedButton.icon(
                                  key: const ValueKey('manga-details-chapters'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(64, 48),
                                  ),
                                  onPressed: () => _showChapters(manga),
                                  icon: const Icon(AppIcons.chapters, size: 18),
                                  label: Text(l10n.mangaChaptersButton),
                                ),
                                OutlinedButton.icon(
                                  key: const ValueKey('manga-metadata-fetch'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(64, 48),
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () => _fetchMetadata(manga),
                                  icon: const Icon(AppIcons.search, size: 18),
                                  label: Text(l10n.mangaMetadataFetch),
                                ),
                                TextButton.icon(
                                  key: const ValueKey('manga-metadata-search'),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(64, 48),
                                  ),
                                  onPressed: _busy
                                      ? null
                                      : () => _openSearchDialog(manga),
                                  icon: const Icon(
                                    AppIcons.imageSearch,
                                    size: 18,
                                  ),
                                  label: Text(l10n.mangaMetadataSearch),
                                ),
                                OutlinedButton.icon(
                                  key: const ValueKey('manga-set-cover'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(64, 48),
                                  ),
                                  onPressed:
                                      _busy ||
                                          !manga.chapters.any(
                                            (chapter) =>
                                                chapter.pages.isNotEmpty,
                                          )
                                      ? null
                                      : () => _openCoverDialog(manga),
                                  icon: const Icon(AppIcons.image, size: 18),
                                  label: Text(l10n.mangaSetCover),
                                ),
                                if (MangaCoverCache.isManualCoverSourceKey(
                                  manga.coverSourceKey,
                                ))
                                  TextButton.icon(
                                    key: const ValueKey('manga-reset-cover'),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(64, 48),
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () => _resetManualCover(manga),
                                    icon: const Icon(
                                      AppIcons.restore,
                                      size: 18,
                                    ),
                                    label: Text(l10n.mangaResetCover),
                                  ),
                                TextButton.icon(
                                  key: const ValueKey('manga-details-remove'),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(64, 48),
                                    foregroundColor: tokens.danger,
                                  ),
                                  onPressed: () => _removeFromLibrary(manga),
                                  icon: const Icon(AppIcons.delete, size: 18),
                                  label: Text(l10n.mangaRemoveFromLibrary),
                                ),
                              ],
                            ),
                            if (duplicates.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.lg),
                              _DetailsSection(
                                title: l10n.mangaDetailsDuplicates,
                                child: Column(
                                  children: [
                                    for (final duplicate in duplicates)
                                      _DuplicateTile(
                                        manga: duplicate,
                                        onMerge: () =>
                                            _mergeDuplicate(manga, duplicate),
                                        onHide: () => _hideDuplicate(duplicate),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.lg),
                            _DetailsSection(
                              title: l10n.mangaDetailsDescription,
                              child: Builder(
                                builder: (context) {
                                  final description =
                                      MetadataSanitizer.cleanDescription(
                                        manga.description ?? '',
                                      );
                                  final hasDescription = description.isNotEmpty;
                                  return Text(
                                    hasDescription
                                        ? description
                                        : l10n.mangaDetailsMetadataNone,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: hasDescription
                                              ? tokens.textSecondary
                                              : tokens.textMuted,
                                        ),
                                  );
                                },
                              ),
                            ),
                            if (manga.alternativeTitles.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.md),
                              _DetailsSection(
                                title: l10n.mangaDetailsAlternativeTitles,
                                child: Wrap(
                                  spacing: AppSpacing.xs,
                                  runSpacing: AppSpacing.xs,
                                  children: [
                                    for (final title in manga.alternativeTitles)
                                      Chip(label: Text(title)),
                                  ],
                                ),
                              ),
                            ],
                            if (manga.genres.isNotEmpty) ...[
                              const SizedBox(height: AppSpacing.md),
                              _DetailsSection(
                                title: l10n.mangaDetailsGenres,
                                child: Wrap(
                                  spacing: AppSpacing.xs,
                                  runSpacing: AppSpacing.xs,
                                  children: [
                                    for (final genre in manga.genres)
                                      Chip(label: Text(genre)),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: AppSpacing.md),
                            _DetailsSection(
                              title: l10n.mangaDetailsMetadata,
                              child: _MetadataSummary(manga: manga),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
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

class _DetailsTopBar extends StatelessWidget {
  const _DetailsTopBar({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.titleBarSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
        child: Row(
          children: [
            AppBackButton(onPressed: onBack),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailsHeader extends StatelessWidget {
  const _DetailsHeader({required this.manga});

  final Manga manga;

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
    final cover = SizedBox(
      width: 120,
      height: 180,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        child: MangaCover(
          key: ValueKey('manga-cover-${manga.id}'),
          manga: manga,
        ),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(manga.title, style: Theme.of(context).textTheme.headlineSmall),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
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
            Chip(
              label: Text(l10n.mangaDetailsChapterCount(manga.chapters.length)),
            ),
            if (manga.isDuplicate) Chip(label: Text(l10n.mangaDuplicateBadge)),
            if (manga.isAssembledTitle)
              Chip(
                label: Text(
                  l10n.mangaMergedBadge(manga.mergedSourceKeys.length),
                ),
              ),
          ],
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 420) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: cover),
              const SizedBox(height: AppSpacing.md),
              info,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cover,
            const SizedBox(width: AppSpacing.md),
            Expanded(child: info),
          ],
        );
      },
    );
  }
}

class _DetailsSection extends StatelessWidget {
  const _DetailsSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: tokens.cardSurface,
            borderRadius: BorderRadius.circular(AppRadii.lg),
            border: Border.all(color: tokens.borderSubtle),
          ),
          child: child,
        ),
      ],
    );
  }
}

class _MetadataSummary extends StatelessWidget {
  const _MetadataSummary({required this.manga});

  final Manga manga;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    if (!manga.hasMetadata) {
      return Text(
        l10n.mangaDetailsMetadataNone,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: tokens.textMuted),
      );
    }
    final updated = manga.metadataUpdatedAt;
    final date = updated == null
        ? ''
        : '${updated.year.toString().padLeft(4, '0')}-'
              '${updated.month.toString().padLeft(2, '0')}-'
              '${updated.day.toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.mangaDetailsMetadataSource(
            manga.metadataSource ?? 'shikimori',
            date.isEmpty ? '—' : date,
          ),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: tokens.textSecondary),
        ),
      ],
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

class _DetailsError extends StatelessWidget {
  const _DetailsError({required this.message, required this.onBack});

  final String message;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: AppBackButton(onPressed: onBack),
        ),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Text(message, textAlign: TextAlign.center),
            ),
          ),
        ),
      ],
    );
  }
}

class _MangaCoverSelection {
  const _MangaCoverSelection({
    required this.chapter,
    required this.page,
    required this.focus,
  });

  final int chapter;
  final int page;
  final MangaCoverFocus focus;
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
    if (chapters.isEmpty) {
      setState(() => _error = l10n.mangaCoverError);
      return;
    }
    final chapter = chapters[_chapterIndex];
    final page = int.tryParse(_pageController.text.trim());
    if (page == null || page < 1 || page > chapter.pages.length) {
      setState(() => _error = l10n.mangaCoverError);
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
                errorStyle: TextStyle(color: tokens.danger),
              ),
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
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dialogCancel),
        ),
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

class _MangaMetadataSearchDialog extends StatefulWidget {
  const _MangaMetadataSearchDialog({
    required this.initialQuery,
    this.initialCandidates,
  });

  final String initialQuery;
  final List<MangaMetadataCandidate>? initialCandidates;

  @override
  State<_MangaMetadataSearchDialog> createState() =>
      _MangaMetadataSearchDialogState();
}

class _MangaMetadataSearchDialogState
    extends State<_MangaMetadataSearchDialog> {
  late final TextEditingController _controller;
  List<MangaMetadataCandidate> _results = const [];
  bool _searching = false;
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery);
    final initial = widget.initialCandidates;
    if (initial != null) {
      _results = initial;
      _searched = true;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty || _searching) return;
    setState(() => _searching = true);
    final results = await ProviderScope.containerOf(
      context,
      listen: false,
    ).read(mangaMetadataProvider).search(query);
    if (!mounted) return;
    setState(() {
      _results = results;
      _searching = false;
      _searched = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    return AlertDialog(
      title: Text(l10n.mangaMetadataSearchTitle),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('manga-metadata-search-field'),
                    controller: _controller,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: l10n.mangaMetadataSearchHint,
                    ),
                    onSubmitted: (_) => _search(),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                FilledButton(
                  key: const ValueKey('manga-metadata-search-submit'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: _searching ? null : _search,
                  child: Text(l10n.mangaMetadataSearchAction),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (_searching)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: CircularProgressIndicator(),
              )
            else if (_searched && _results.isEmpty)
              Text(
                l10n.mangaMetadataNoResults,
                style: TextStyle(color: tokens.textMuted),
              )
            else if (_results.isNotEmpty)
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _results.length,
                  itemBuilder: (context, index) {
                    final candidate = _results[index];
                    return ListTile(
                      key: ValueKey(
                        'manga-metadata-candidate-${candidate.externalId}',
                      ),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        candidate.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        [
                          if (candidate.kind?.isNotEmpty ?? false)
                            candidate.kind!,
                          if (candidate.year != null) '${candidate.year}',
                          if (candidate.status?.isNotEmpty ?? false)
                            candidate.status!,
                        ].join(' · '),
                        style: TextStyle(color: tokens.textMuted),
                      ),
                      onTap: () => Navigator.of(context).pop(candidate),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dialogCancel),
        ),
      ],
    );
  }
}
