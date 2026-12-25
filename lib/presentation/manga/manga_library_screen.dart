import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../domain/manga.dart';
import '../../providers/manga_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_surfaces.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/cover_image.dart';
import 'manga_chapter_sheet.dart';
import 'manga_details_screen.dart';
import 'manga_reader_host.dart';

class MangaLibraryScreen extends ConsumerWidget {
  const MangaLibraryScreen({super.key});

  Future<void> _addFolder(BuildContext context, WidgetRef ref) async {
    if (ref.read(mangaScanProvider).running) return;
    try {
      final picker = ref.read(mangaFolderPickerProvider);
      final path = await picker();
      if (path == null || path.isEmpty || !context.mounted) return;
      final ok = await ref.read(mangaScanProvider.notifier).addFolder(path);
      if (!context.mounted) return;
      final scan = ref.read(mangaScanProvider);
      if (!ok && scan.cancelled) return;
      final message = ok
          ? scan.warnings.isNotEmpty
                ? context.l10n.mangaScanWarnings(scan.warnings.length)
                : context.l10n.mangaFolderAdded
          : context.l10n.mangaScanFailed;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(context.l10n.mangaScanFailed)));
      }
    }
  }

  Future<bool> _confirmRemoveFolder(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.mangaRemoveFolderTitle),
          content: Text(l10n.mangaRemoveFolderBody),
          actions: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.dialogCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.dialogRemove),
            ),
          ],
        );
      },
    );
    return result ?? false;
  }

  Future<void> _showFoldersSheet(BuildContext context, WidgetRef ref) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Consumer(
          builder: (context, ref, _) {
            final folders = ref.watch(mangaFoldersProvider);
            final l10n = context.l10n;
            final tokens = context.appTheme;
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .7,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.md,
                        AppSpacing.md,
                        AppSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.mangaFolders,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          IconButton(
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
                    if (folders.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Text(
                          l10n.settingsNoFolders,
                          style: TextStyle(color: tokens.textMuted),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: folders.length,
                          itemBuilder: (context, index) {
                            final root = folders[index];
                            return ListTile(
                              leading: const Icon(AppIcons.folder),
                              title: Text(
                                mangaDisplayName(root),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                root,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: tokens.textMuted),
                              ),
                              trailing: IconButton(
                                tooltip: l10n.mangaRemoveFolder,
                                icon: const Icon(AppIcons.delete),
                                constraints: const BoxConstraints.tightFor(
                                  width: 48,
                                  height: 48,
                                ),
                                padding: EdgeInsets.zero,
                                onPressed: () async {
                                  final confirmed = await _confirmRemoveFolder(
                                    context,
                                  );
                                  if (!confirmed) return;
                                  await ref
                                      .read(mangaScanProvider.notifier)
                                      .removeFolder(root);
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            _addFolder(context, ref);
                          },
                          icon: const Icon(AppIcons.addFolder),
                          label: Text(l10n.mangaAddFolder),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openDetails(BuildContext context, Manga manga) {
    Navigator.of(context).push(
      AppMotion.pageRoute(
        context,
        builder: (_) => MangaDetailsScreen(mangaId: manga.id),
      ),
    );
  }

  Future<void> _confirmRemoveManga(
    BuildContext context,
    WidgetRef ref,
    Manga manga,
  ) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return AlertDialog(
          title: Text(l10n.mangaRemoveTitleConfirmTitle),
          content: Text(l10n.mangaRemoveTitleConfirmBody),
          actions: [
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.dialogCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.dialogRemove),
            ),
          ],
        );
      },
    );
    if (result != true) return;
    await ref.read(mangaScanProvider.notifier).removeMangaFromLibrary(manga);
  }

  Future<void> _hideDuplicate(
    BuildContext context,
    WidgetRef ref,
    Manga manga,
  ) => ref.read(mangaScanProvider.notifier).hideDuplicateTitle(manga);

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
    await ref
        .read(mangaScanProvider.notifier)
        .mergeDuplicateTitles(manga, duplicates.first);
  }

  Future<void> _showChapterPicker(
    BuildContext context,
    WidgetRef ref,
    Manga manga,
  ) async {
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
    if (selected == null || !context.mounted) return;
    await openMangaReader(context, manga, chapterIndex: selected);
  }

  Future<void> _openManga(
    BuildContext context,
    WidgetRef ref,
    Manga manga,
  ) async {
    if (manga.isProgressUnresolved) {
      final selected = await showMangaChapterSheet(
        context,
        manga,
        notice: context.l10n.mangaProgressUnavailableBody,
      );
      if (selected == null || !context.mounted) return;
      await openMangaReader(context, manga, chapterIndex: selected);
      return;
    }
    await openMangaReader(context, manga);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final folders = ref.watch(mangaFoldersProvider);
    final scan = ref.watch(mangaScanProvider);
    final library = ref.watch(mangaLibraryProvider);
    final list = ref.watch(mangaLibraryListProvider);

    return Scaffold(
      backgroundColor: tokens.pageSurface,
      body: SafeArea(
        child: Column(
          children: [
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
                      l10n.mangaLibraryTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('manga-add-folder'),
                    tooltip: l10n.mangaAddFolder,
                    icon: const Icon(AppIcons.addFolder),
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: scan.running
                        ? null
                        : () => _addFolder(context, ref),
                  ),
                  IconButton(
                    key: const ValueKey('manga-rescan'),
                    tooltip: l10n.mangaRescan,
                    icon: const Icon(AppIcons.rescan),
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: folders.isEmpty || scan.running
                        ? null
                        : () =>
                              ref.read(mangaScanProvider.notifier).rescanAll(),
                  ),
                  IconButton(
                    key: const ValueKey('manga-view-toggle'),
                    tooltip: list ? l10n.libraryGrid : l10n.libraryList,
                    icon: Icon(list ? AppIcons.all : AppIcons.list),
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () =>
                        ref.read(mangaLibraryListProvider.notifier).toggle(),
                  ),
                  IconButton(
                    key: const ValueKey('manga-folders'),
                    tooltip: l10n.mangaFolders,
                    icon: const Icon(AppIcons.folder),
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () => _showFoldersSheet(context, ref),
                  ),
                ],
              ),
            ),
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
                            style: Theme.of(context).textTheme.bodySmall,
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
                color: tokens.danger,
                title: l10n.mangaScanFailed,
                detail: scan.error!,
                actionLabel: l10n.commonRetry,
                onAction: scan.running || folders.isEmpty
                    ? null
                    : () => ref.read(mangaScanProvider.notifier).rescanAll(),
              ),
            if (scan.duplicateHintVisible)
              _StatusBanner(
                key: const ValueKey('manga-duplicate-hint'),
                icon: AppIcons.info,
                color: tokens.warning,
                title: l10n.mangaDuplicateHintTitle,
                detail: l10n.mangaDuplicateHintBody,
                actionLabel: l10n.mangaDuplicateHintDismiss,
                onAction: () =>
                    ref.read(mangaScanProvider.notifier).dismissDuplicateHint(),
              ),
            if (scan.warnings.isNotEmpty)
              _StatusBanner(
                icon: AppIcons.shield,
                color: tokens.warning,
                title: l10n.mangaScanWarnings(scan.warnings.length),
                detail: scan.warnings.join('\n'),
              ),
            Expanded(
              child: library.when(
                loading: () => Center(
                  child: Text(
                    l10n.mangaScanning,
                    style: TextStyle(color: tokens.textMuted),
                  ),
                ),
                error: (error, stack) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Text(
                      l10n.libraryDatabaseError('$error'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                data: (mangas) {
                  if (mangas.isEmpty) {
                    return _EmptyMangaState(
                      hasFolders: folders.isNotEmpty,
                      onAddFolder: scan.running
                          ? null
                          : () => _addFolder(context, ref),
                    );
                  }
                  return list
                      ? _MangaList(
                          mangas: mangas,
                          onOpen: (manga) => _openManga(context, ref, manga),
                          onChooseChapter: (manga) =>
                              _showChapterPicker(context, ref, manga),
                          onDetails: (manga) => _openDetails(context, manga),
                          onRemove: (manga) =>
                              _confirmRemoveManga(context, ref, manga),
                          onHideDuplicate: (manga) =>
                              _hideDuplicate(context, ref, manga),
                          onMergeDuplicate: (manga) =>
                              _mergeDuplicate(context, ref, manga, mangas),
                        )
                      : _MangaGrid(
                          mangas: mangas,
                          onOpen: (manga) => _openManga(context, ref, manga),
                          onChooseChapter: (manga) =>
                              _showChapterPicker(context, ref, manga),
                          onDetails: (manga) => _openDetails(context, manga),
                          onRemove: (manga) =>
                              _confirmRemoveManga(context, ref, manga),
                          onHideDuplicate: (manga) =>
                              _hideDuplicate(context, ref, manga),
                          onMergeDuplicate: (manga) =>
                              _mergeDuplicate(context, ref, manga, mangas),
                        );
                },
              ),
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
              Icon(AppIcons.image, size: 48, color: tokens.textMuted),
              const SizedBox(height: AppSpacing.md),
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
              if (hasFolders) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l10n.mangaEmptyBody,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.textMuted),
                ),
              ],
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

String? _coverPathFor(Manga manga) {
  final cover = manga.coverCachePath;
  if (cover != null && cover.isNotEmpty && File(cover).existsSync()) {
    return cover;
  }
  final metadata = manga.metadataCoverCachePath;
  if (metadata != null && metadata.isNotEmpty && File(metadata).existsSync()) {
    return metadata;
  }
  return null;
}

Widget _mangaCover(
  BuildContext context,
  Manga manga, {
  double? width,
  double? height,
}) {
  final tokens = context.appTheme;
  final placeholder = ColoredBox(
    color: tokens.container,
    child: Center(
      child: Icon(AppIcons.image, color: tokens.textMuted, size: 30),
    ),
  );
  final path = _coverPathFor(manga);
  final Widget image = path == null || path.isEmpty
      ? placeholder
      : CoverImage(source: FileImage(File(path)), placeholder: placeholder);
  return SizedBox(
    width: width,
    height: height,
    child: ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadii.lg),
      ),
      child: image,
    ),
  );
}

const double _mangaGridCardPadding = AppSpacing.sm;
const double _mangaGridTextTopPadding = AppSpacing.xs;
const double _mangaGridTitleProgressGap = AppSpacing.xxs;
const double _mangaGridActionGap = AppSpacing.xxs;
const double _mangaGridActionBottomPadding = AppSpacing.xs;
const double _mangaGridActionHeight = 48;
const double _mangaGridFooterHeight =
    _mangaGridActionGap +
    _mangaGridActionHeight +
    _mangaGridActionBottomPadding;
const double _mangaGridChromeHeight =
    _mangaGridTextTopPadding + _mangaGridFooterHeight;

double _measureMangaTextHeight(
  String text,
  TextStyle style, {
  required double maxWidth,
  required TextScaler textScaler,
  required TextDirection textDirection,
  int? maxLines,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '\u2026',
    textDirection: textDirection,
    textScaler: textScaler,
  )..layout(maxWidth: maxWidth);
  final height = painter.height.ceilToDouble();
  painter.dispose();
  return height;
}

class _MangaGrid extends StatelessWidget {
  const _MangaGrid({
    required this.mangas,
    required this.onOpen,
    required this.onChooseChapter,
    required this.onDetails,
    required this.onRemove,
    required this.onHideDuplicate,
    required this.onMergeDuplicate,
  });

  final List<Manga> mangas;
  final ValueChanged<Manga> onOpen;
  final ValueChanged<Manga> onChooseChapter;
  final ValueChanged<Manga> onDetails;
  final ValueChanged<Manga> onRemove;
  final ValueChanged<Manga> onHideDuplicate;
  final ValueChanged<Manga> onMergeDuplicate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleSmall!;
    final progressStyle = theme.textTheme.bodySmall!.copyWith(
      color: context.appTheme.textSecondary,
    );
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 1100
            ? 5
            : width >= 800
            ? 4
            : width >= 540
            ? 3
            : 2;
        const inset = AppSpacing.md;
        const spacing = AppSpacing.sm;
        final cardWidth =
            (width - inset * 2 - spacing * (columns - 1)) / columns;
        final coverHeight = cardWidth * 1.5;
        final innerWidth = cardWidth - _mangaGridCardPadding * 2;
        var maxTextContentHeight = 0.0;
        for (final manga in mangas) {
          final titleHeight = _measureMangaTextHeight(
            manga.title,
            titleStyle,
            maxWidth: innerWidth,
            textScaler: textScaler,
            textDirection: textDirection,
            maxLines: 2,
          );
          final progressHeight = _measureMangaTextHeight(
            _mangaProgressText(context, manga),
            progressStyle,
            maxWidth: innerWidth,
            textScaler: textScaler,
            textDirection: textDirection,
          );
          final contentHeight =
              titleHeight + _mangaGridTitleProgressGap + progressHeight;
          if (contentHeight > maxTextContentHeight) {
            maxTextContentHeight = contentHeight;
          }
        }
        final textBlockHeight =
            _mangaGridChromeHeight + maxTextContentHeight.ceilToDouble();
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(
            inset,
            AppSpacing.xs,
            inset,
            AppSpacing.lg,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: spacing,
            crossAxisSpacing: spacing,
            mainAxisExtent: coverHeight + textBlockHeight,
          ),
          itemCount: mangas.length,
          itemBuilder: (context, index) {
            final manga = mangas[index];
            return _MangaGridCard(
              manga: manga,
              coverHeight: coverHeight,
              onTap: () => onOpen(manga),
              onChooseChapter: () => onChooseChapter(manga),
              onDetails: () => onDetails(manga),
              onRemove: () => onRemove(manga),
              onHideDuplicate: () => onHideDuplicate(manga),
              onMergeDuplicate: () => onMergeDuplicate(manga),
            );
          },
        );
      },
    );
  }
}

class _MangaGridCard extends StatelessWidget {
  const _MangaGridCard({
    required this.manga,
    required this.coverHeight,
    required this.onTap,
    required this.onChooseChapter,
    required this.onDetails,
    required this.onRemove,
    required this.onHideDuplicate,
    required this.onMergeDuplicate,
  });

  final Manga manga;
  final double coverHeight;
  final VoidCallback onTap;
  final VoidCallback onChooseChapter;
  final VoidCallback onDetails;
  final VoidCallback onRemove;
  final VoidCallback onHideDuplicate;
  final VoidCallback onMergeDuplicate;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final progressText = _mangaProgressText(context, manga);
    final progressStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: tokens.textSecondary);
    return Material(
      key: ValueKey('manga-grid-card-${manga.id}'),
      color: tokens.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        side: BorderSide(color: tokens.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Semantics(
                  button: true,
                  enabled: true,
                  label: '${manga.title}. $progressText',
                  onTap: onTap,
                  child: ExcludeSemantics(
                    child: InkWell(
                      onTap: onTap,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: coverHeight,
                            child: _mangaCover(context, manga),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                _mangaGridCardPadding,
                                _mangaGridTextTopPadding,
                                _mangaGridCardPadding,
                                0,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      manga.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall,
                                    ),
                                  ),
                                  const SizedBox(
                                    height: _mangaGridTitleProgressGap,
                                  ),
                                  Text(
                                    progressText,
                                    key: ValueKey(
                                      'manga-grid-progress-${manga.id}',
                                    ),
                                    style: progressStyle,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  _mangaGridCardPadding,
                  _mangaGridActionGap,
                  AppSpacing.xs,
                  _mangaGridActionBottomPadding,
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Material(
                    color: AppSurfaces.overlay,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: IconButton(
                      key: ValueKey('manga-chapters-${manga.id}'),
                      tooltip: l10n.mangaChooseChapter,
                      icon: const Icon(AppIcons.playlist),
                      constraints: const BoxConstraints.tightFor(
                        width: _mangaGridActionHeight,
                        height: _mangaGridActionHeight,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: onChooseChapter,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_hasDuplicateMarker(manga))
            Positioned(
              left: AppSpacing.xs,
              top: AppSpacing.xs,
              child: const _MangaDuplicateBadge(),
            ),
          Positioned(
            right: AppSpacing.xs,
            top: AppSpacing.xs,
            child: Material(
              color: AppSurfaces.overlay,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: _MangaCardMenu(
                manga: manga,
                onDetails: onDetails,
                onRemove: onRemove,
                onHideDuplicate: onHideDuplicate,
                onMergeDuplicate: onMergeDuplicate,
              ),
            ),
          ),
        ],
      ),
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
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: tokens.pageSurface.withValues(alpha: .82),
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: tokens.warning.withValues(alpha: .7)),
      ),
      child: Text(
        context.l10n.mangaDuplicateBadge,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: tokens.textPrimary),
      ),
    );
  }
}

enum _MangaCardAction { details, mergeDuplicates, hideDuplicate, remove }

class _MangaCardMenu extends StatelessWidget {
  const _MangaCardMenu({
    required this.manga,
    required this.onDetails,
    required this.onRemove,
    required this.onHideDuplicate,
    required this.onMergeDuplicate,
  });

  final Manga manga;
  final VoidCallback onDetails;
  final VoidCallback onRemove;
  final VoidCallback onHideDuplicate;
  final VoidCallback onMergeDuplicate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopupMenuButton<_MangaCardAction>(
      key: ValueKey('manga-menu-${manga.id}'),
      tooltip: l10n.detailsMoreOptions,
      icon: const Icon(AppIcons.more),
      padding: EdgeInsets.zero,
      onSelected: (action) {
        switch (action) {
          case _MangaCardAction.details:
            onDetails();
          case _MangaCardAction.mergeDuplicates:
            onMergeDuplicate();
          case _MangaCardAction.hideDuplicate:
            onHideDuplicate();
          case _MangaCardAction.remove:
            onRemove();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: _MangaCardAction.details,
          child: Text(l10n.mangaDetailsAction),
        ),
        if (manga.isDuplicate) ...[
          PopupMenuItem(
            value: _MangaCardAction.mergeDuplicates,
            child: Text(l10n.mangaMergeDuplicates),
          ),
          PopupMenuItem(
            value: _MangaCardAction.hideDuplicate,
            child: Text(l10n.mangaHideExtraCopy),
          ),
        ],
        PopupMenuItem(
          value: _MangaCardAction.remove,
          child: Text(l10n.mangaRemoveFromLibrary),
        ),
      ],
    );
  }
}

class _MangaList extends StatelessWidget {
  const _MangaList({
    required this.mangas,
    required this.onOpen,
    required this.onChooseChapter,
    required this.onDetails,
    required this.onRemove,
    required this.onHideDuplicate,
    required this.onMergeDuplicate,
  });

  final List<Manga> mangas;
  final ValueChanged<Manga> onOpen;
  final ValueChanged<Manga> onChooseChapter;
  final ValueChanged<Manga> onDetails;
  final ValueChanged<Manga> onRemove;
  final ValueChanged<Manga> onHideDuplicate;
  final ValueChanged<Manga> onMergeDuplicate;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.lg,
      ),
      itemCount: mangas.length,
      separatorBuilder: (context, index) =>
          const SizedBox(height: AppSpacing.xs),
      itemBuilder: (context, index) {
        final manga = mangas[index];
        return _MangaListTile(
          manga: manga,
          onTap: () => onOpen(manga),
          onChooseChapter: () => onChooseChapter(manga),
          onDetails: () => onDetails(manga),
          onRemove: () => onRemove(manga),
          onHideDuplicate: () => onHideDuplicate(manga),
          onMergeDuplicate: () => onMergeDuplicate(manga),
        );
      },
    );
  }
}

class _MangaListTile extends StatelessWidget {
  const _MangaListTile({
    required this.manga,
    required this.onTap,
    required this.onChooseChapter,
    required this.onDetails,
    required this.onRemove,
    required this.onHideDuplicate,
    required this.onMergeDuplicate,
  });

  final Manga manga;
  final VoidCallback onTap;
  final VoidCallback onChooseChapter;
  final VoidCallback onDetails;
  final VoidCallback onRemove;
  final VoidCallback onHideDuplicate;
  final VoidCallback onMergeDuplicate;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final progressText = _mangaProgressText(context, manga);
    final card = Semantics(
      button: true,
      enabled: true,
      label: '${manga.title}. $progressText',
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: tokens.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.lg),
            side: BorderSide(color: tokens.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Row(
                children: [
                  SizedBox(
                    width: 54,
                    height: 76,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.md),
                      child: _mangaCover(context, manga),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          manga.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          progressText,
                          key: ValueKey('manga-list-progress-${manga.id}'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.textSecondary),
                        ),
                        if (_hasDuplicateMarker(manga)) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          const _MangaDuplicateBadge(),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        Expanded(child: card),
        const SizedBox(width: AppSpacing.xs),
        Material(
          color: tokens.container,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: _MangaCardMenu(
            manga: manga,
            onDetails: onDetails,
            onRemove: onRemove,
            onHideDuplicate: onHideDuplicate,
            onMergeDuplicate: onMergeDuplicate,
          ),
        ),
        const SizedBox(width: AppSpacing.xxs),
        Material(
          color: tokens.container,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: IconButton(
            key: ValueKey('manga-list-chapters-${manga.id}'),
            tooltip: l10n.mangaChooseChapter,
            icon: const Icon(AppIcons.playlist),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            padding: EdgeInsets.zero,
            onPressed: onChooseChapter,
          ),
        ),
      ],
    );
  }
}
