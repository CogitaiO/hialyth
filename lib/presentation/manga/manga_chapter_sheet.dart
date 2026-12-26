import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../domain/manga.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_surfaces.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/artwork_sheet.dart';
import '../../widgets/current_row_highlight.dart';
import '../../widgets/destructive_action.dart';

typedef MangaChapterAction = Future<void> Function(
  Manga manga,
  MangaChapter chapter,
);

/// Bottom sheet allowing the reader to pick a chapter. Returns the selected
/// chapter index, or null when dismissed or after a per-chapter action.
Future<int?> showMangaChapterSheet(
  BuildContext context,
  Manga manga, {
  int? currentChapter,
  String? notice,
  MangaChapterAction? onRemoveChapter,
  MangaChapterAction? onMergeDuplicate,
  MangaChapterAction? onHideDuplicate,
  Color? artworkColor,
  String? artworkSource,
}) {
  return showArtworkModalBottomSheet<int>(
    context,
    artworkColor: artworkColor,
    artworkSource: artworkSource,
    builder: (_) => _MangaChapterSheetBody(
      manga: manga,
      currentChapter: currentChapter,
      notice: notice,
      onRemoveChapter: onRemoveChapter,
      onMergeDuplicate: onMergeDuplicate,
      onHideDuplicate: onHideDuplicate,
    ),
  );
}

class _MangaChapterSheetBody extends StatefulWidget {
  const _MangaChapterSheetBody({
    required this.manga,
    required this.currentChapter,
    required this.notice,
    required this.onRemoveChapter,
    required this.onMergeDuplicate,
    required this.onHideDuplicate,
  });

  final Manga manga;
  final int? currentChapter;
  final String? notice;
  final MangaChapterAction? onRemoveChapter;
  final MangaChapterAction? onMergeDuplicate;
  final MangaChapterAction? onHideDuplicate;

  @override
  State<_MangaChapterSheetBody> createState() => _MangaChapterSheetBodyState();
}

class _MangaChapterSheetBodyState extends State<_MangaChapterSheetBody> {
  final GlobalKey _currentChapterKey = GlobalKey();
  ScrollController? _controller;
  bool _revealed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null) return;
    final index = widget.currentChapter ?? 0;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    _controller = ScrollController(initialScrollOffset: index * 78.0 * scale);
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealCurrent());
  }

  void _revealCurrent() {
    if (!mounted || _revealed) return;
    final context = _currentChapterKey.currentContext;
    if (context == null) return;
    _revealed = true;
    Scrollable.ensureVisible(
      context,
      alignment: 0.35,
      duration: const Duration(milliseconds: 1),
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sheetContext = context;
    final manga = widget.manga;
    final currentChapter = widget.currentChapter;
    final notice = widget.notice;
    final l10n = sheetContext.l10n;
    final tokens = sheetContext.appTheme;
    final maxHeight = MediaQuery.sizeOf(sheetContext).height * .7;
    final chapterCount = manga.chapters.length;
    final hasCurrent =
        currentChapter != null &&
        currentChapter >= 0 &&
        currentChapter < chapterCount;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.mangaChapterSheetTitle,
                          style: Theme.of(sheetContext).textTheme.labelMedium
                              ?.copyWith(color: tokens.textMuted),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          manga.title,
                          key: const ValueKey('manga-chapter-sheet-title'),
                          style: Theme.of(sheetContext).textTheme.titleLarge,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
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
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
            ),
            if (hasCurrent && chapterCount > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        key: const ValueKey('manga-chapter-previous'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                        ),
                        onPressed: currentChapter > 0
                            ? () =>
                                  Navigator.of(sheetContext)
                                      .pop(currentChapter - 1)
                            : null,
                        icon: const Icon(AppIcons.chevronLeft, size: 18),
                        label: Text(
                          l10n.mangaChapterPrevious,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: TextButton.icon(
                        key: const ValueKey('manga-chapter-next'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                        ),
                        onPressed: currentChapter < chapterCount - 1
                            ? () =>
                                  Navigator.of(sheetContext)
                                      .pop(currentChapter + 1)
                            : null,
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(AppIcons.chevronRight, size: 18),
                        label: Text(
                          l10n.mangaChapterNext,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (notice != null && notice.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: tokens.container,
                    borderRadius: BorderRadius.circular(AppRadii.md),
                  ),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      notice,
                      style: Theme.of(sheetContext).textTheme.bodySmall
                          ?.copyWith(color: tokens.textSecondary),
                    ),
                  ),
                ),
              ),
            Flexible(
              child: ListView.builder(
                controller: _controller,
                shrinkWrap: true,
                itemCount: manga.chapters.length,
                itemBuilder: (context, index) {
                  final chapter = manga.chapters[index];
                  final selected =
                      currentChapter != null && index == currentChapter;
                  final hasActions =
                      widget.onRemoveChapter != null ||
                      widget.onMergeDuplicate != null ||
                      widget.onHideDuplicate != null;
                  final hasMenu =
                      hasActions &&
                      (widget.onRemoveChapter != null ||
                          (chapter.isDuplicate &&
                              (widget.onMergeDuplicate != null ||
                                  widget.onHideDuplicate != null)));
                  final progressSuffix =
                      selected &&
                          manga.hasReadingProgress &&
                          !manga.isProgressUnresolved &&
                          chapter.pages.isNotEmpty
                      ? ' · ${l10n.mangaChapterProgressPage((manga.currentPage + 1).clamp(1, chapter.pages.length))}'
                      : '';
                  final subtitleText =
                      '${l10n.mangaChapterPageCount(chapter.pages.length)}$progressSuffix';
                  final duplicate = chapter.isDuplicate;
                  final assembled = chapter.isAssembled;
                  final theme = Theme.of(sheetContext);
                  final accentInk = AppSurfaces.accentInk(
                    theme.colorScheme.primary,
                  );
                  final displayTitle = chapter.title.trim().isNotEmpty
                      ? chapter.title.trim()
                      : l10n.mangaChapterNumber(index + 1);
                  final titleStyle = theme.textTheme.bodyLarge?.copyWith(
                    color: tokens.textPrimary,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  );
                  final subtitleStyle = theme.textTheme.bodySmall?.copyWith(
                    color: selected ? tokens.textPrimary : tokens.textMuted,
                    fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                  );
                  final tile = CurrentRowHighlight(
                    selected: selected,
                    accentColor: theme.colorScheme.primary,
                    borderRadius: BorderRadius.circular(AppRadii.lg),
                    child: ListTile(
                      key: ValueKey(
                        'manga-chapter-${chapter.stableKey.isEmpty ? index : chapter.stableKey}',
                      ),
                      selected: selected,
                      selectedTileColor: Colors.transparent,
                      selectedColor: tokens.textPrimary,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xxs,
                      ),
                      leading: Icon(
                        AppIcons.chapters,
                        color: selected ? accentInk : tokens.textMuted,
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              displayTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: titleStyle,
                            ),
                          ),
                          if (selected) ...[
                            const SizedBox(width: AppSpacing.xs),
                            Semantics(
                              label: l10n.mangaChapterCurrent,
                              child: Icon(
                                AppIcons.selected,
                                key: ValueKey(
                                  'manga-chapter-current-marker-$index',
                                ),
                                size: 18,
                                color: accentInk,
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            subtitleText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: subtitleStyle,
                          ),
                          if (duplicate || assembled)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xxs,
                              ),
                              child: Wrap(
                                spacing: AppSpacing.xs,
                                runSpacing: AppSpacing.xxs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (duplicate)
                                    _ChapterBadge(
                                      label: l10n.mangaDuplicateBadge,
                                      color: tokens.warning,
                                    ),
                                  if (assembled)
                                    Text(
                                      l10n.mangaMergedBadge(
                                        chapter.mergedSourceKeys.length,
                                      ),
                                      key: ValueKey(
                                        'manga-chapter-merged-$index',
                                      ),
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: selected
                                                ? tokens.textSecondary
                                                : tokens.textMuted,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      trailing: hasMenu
                          ? PopupMenuButton<String>(
                              key: ValueKey('manga-chapter-menu-$index'),
                              tooltip: l10n.mangaChapterActions,
                              icon: const Icon(AppIcons.more),
                              padding: EdgeInsets.zero,
                              onSelected: (action) async {
                                if (action == 'merge') {
                                  final callback = widget.onMergeDuplicate;
                                  if (callback == null) return;
                                  await callback(manga, chapter);
                                  if (sheetContext.mounted) {
                                    Navigator.of(sheetContext).pop();
                                  }
                                  return;
                                }
                                if (action == 'hide') {
                                  final callback = widget.onHideDuplicate;
                                  if (callback == null) return;
                                  final confirmed = await _confirmChapterAction(
                                    sheetContext,
                                    chapter: chapter,
                                    displayTitle: displayTitle,
                                    hideDuplicate: true,
                                  );
                                  if (!confirmed) return;
                                  await callback(manga, chapter);
                                  if (sheetContext.mounted) {
                                    Navigator.of(sheetContext).pop();
                                  }
                                  return;
                                }
                                if (action == 'remove') {
                                  final callback = widget.onRemoveChapter;
                                  if (callback == null) return;
                                  final confirmed = await _confirmChapterAction(
                                    sheetContext,
                                    chapter: chapter,
                                    displayTitle: displayTitle,
                                    hideDuplicate: false,
                                  );
                                  if (!confirmed) return;
                                  await callback(manga, chapter);
                                  if (sheetContext.mounted) {
                                    Navigator.of(sheetContext).pop();
                                  }
                                }
                              },
                              itemBuilder: (context) => [
                                if (duplicate &&
                                    widget.onMergeDuplicate != null)
                                  PopupMenuItem<String>(
                                    key: ValueKey(
                                      'manga-chapter-merge-action-$index',
                                    ),
                                    value: 'merge',
                                    child: Text(l10n.mangaMergeDuplicates),
                                  ),
                                if (duplicate && widget.onHideDuplicate != null)
                                  PopupMenuItem<String>(
                                    key: ValueKey(
                                      'manga-chapter-hide-action-$index',
                                    ),
                                    value: 'hide',
                                    child: Text(l10n.mangaHideExtraCopy),
                                  ),
                                if (widget.onRemoveChapter != null)
                                  destructiveMenuItem<String>(
                                    key: ValueKey(
                                      'manga-chapter-remove-action-$index',
                                    ),
                                    value: 'remove',
                                    label: l10n.mangaRemoveFromLibrary,
                                  ),
                              ],
                            )
                          : null,
                      onTap: () => Navigator.of(sheetContext).pop(index),
                    ),
                  );
                  final padded = Padding(
                    padding: EdgeInsets.only(
                      bottom: index == manga.chapters.length - 1
                          ? AppSpacing.md
                          : 0,
                    ),
                    child: tile,
                  );
                  return selected
                      ? KeyedSubtree(key: _currentChapterKey, child: padded)
                      : padded;
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChapterBadge extends StatelessWidget {
  const _ChapterBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: color.withValues(alpha: .45)),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: tokens.textPrimary),
      ),
    );
  }
}

Future<bool> _confirmChapterAction(
  BuildContext context, {
  required MangaChapter chapter,
  required String displayTitle,
  required bool hideDuplicate,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final l10n = dialogContext.l10n;
      final title = hideDuplicate
          ? l10n.mangaHideChapterConfirmTitle(displayTitle)
          : l10n.mangaRemoveChapterConfirmTitle(displayTitle);
      final body = hideDuplicate
          ? l10n.mangaHideChapterConfirmBody
          : chapter.isAssembled
          ? l10n.mangaRemoveAssembledChapterConfirmBody(
              chapter.mergedSourceKeys.length,
            )
          : l10n.mangaRemoveChapterConfirmBody;
      return AlertDialog(
        key: const ValueKey('manga-chapter-confirm-dialog'),
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.dialogCancel),
          ),
          FilledButton(
            key: const ValueKey('manga-chapter-confirm-action'),
            style: destructiveConfirmButtonStyle(dialogContext),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(hideDuplicate ? l10n.dialogHide : l10n.dialogRemove),
          ),
        ],
      );
    },
  );
  return result ?? false;
}
