import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../domain/manga.dart';
import '../../providers/manga_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_surfaces.dart';
import '../../theme/app_theme_extension.dart';
import 'manga_chapter_sheet.dart';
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
      final message = ok
          ? scan.warnings.isNotEmpty
                ? context.l10n.mangaScanWarnings(scan.warnings.length)
                : context.l10n.mangaFolderAdded
          : context.l10n.mangaScanFailed;
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(message)));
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

  Future<void> _showChapterPicker(
    BuildContext context,
    WidgetRef ref,
    Manga manga,
  ) async {
    final selected = await showMangaChapterSheet(
      context,
      manga,
      currentChapter: manga.resolvedChapterIndex ?? manga.clampedChapter,
      notice: manga.isProgressUnresolved
          ? context.l10n.mangaProgressUnavailableBody
          : null,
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
            if (scan.running)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const LinearProgressIndicator(value: 0.4, minHeight: 2),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.xs,
                      AppSpacing.md,
                      AppSpacing.xs,
                    ),
                    child: Text(
                      scan.scanningRoot == null
                          ? l10n.mangaScanning
                          : '${l10n.mangaScanning} ${mangaDisplayName(scan.scanningRoot!)}',
                      style: Theme.of(context).textTheme.bodySmall,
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
                        )
                      : _MangaGrid(
                          mangas: mangas,
                          onOpen: (manga) => _openManga(context, ref, manga),
                          onChooseChapter: (manga) =>
                              _showChapterPicker(context, ref, manga),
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
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
              ),
              if (hasFolders) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l10n.mangaEmptyBody,
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: tokens.textMuted),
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
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: tokens.textMuted,
                        ),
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
  final path = manga.coverCachePath;
  final Widget image = path == null || path.isEmpty
      ? placeholder
      : Image.file(
          File(path),
          fit: BoxFit.cover,
          cacheWidth: 360,
          gaplessPlayback: true,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
              wasSynchronouslyLoaded || frame != null ? child : placeholder,
          errorBuilder: (context, error, stackTrace) => placeholder,
        );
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

class _MangaGrid extends StatelessWidget {
  const _MangaGrid({
    required this.mangas,
    required this.onOpen,
    required this.onChooseChapter,
  });

  final List<Manga> mangas;
  final ValueChanged<Manga> onOpen;
  final ValueChanged<Manga> onChooseChapter;

  @override
  Widget build(BuildContext context) {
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
        final textScale = MediaQuery.textScalerOf(
          context,
        ).scale(1).clamp(1.0, 2.0);
        final textBlockHeight = 20 + 84 * textScale;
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
  });

  final Manga manga;
  final double coverHeight;
  final VoidCallback onTap;
  final VoidCallback onChooseChapter;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final progressText = _mangaProgressText(context, manga);
    final visual = Material(
      color: tokens.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        side: BorderSide(color: tokens.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: coverHeight, child: _mangaCover(context, manga)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.sm,
                  AppSpacing.xs,
                  AppSpacing.sm,
                  AppSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        manga.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      progressText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            enabled: true,
            label: '${manga.title}. $progressText',
            onTap: onTap,
            child: ExcludeSemantics(child: visual),
          ),
        ),
        Positioned(
          right: AppSpacing.xs,
          bottom: AppSpacing.xs,
          child: Material(
            color: AppSurfaces.overlay,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: IconButton(
              key: ValueKey('manga-chapters-${manga.id}'),
              tooltip: l10n.mangaChooseChapter,
              icon: const Icon(AppIcons.playlist),
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              padding: EdgeInsets.zero,
              onPressed: onChooseChapter,
            ),
          ),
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
  });

  final List<Manga> mangas;
  final ValueChanged<Manga> onOpen;
  final ValueChanged<Manga> onChooseChapter;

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
  });

  final Manga manga;
  final VoidCallback onTap;
  final VoidCallback onChooseChapter;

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
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: tokens.textSecondary),
                        ),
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
