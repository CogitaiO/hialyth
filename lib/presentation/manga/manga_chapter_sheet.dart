import 'package:flutter/material.dart';

import '../../core/localization/l10n.dart';
import '../../domain/manga.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';

/// Bottom sheet allowing the reader to pick a chapter. Returns the selected
/// chapter index, or null when dismissed.
Future<int?> showMangaChapterSheet(
  BuildContext context,
  Manga manga, {
  int? currentChapter,
  String? notice,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      final tokens = sheetContext.appTheme;
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * .7;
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
                  children: [
                    Expanded(
                      child: Text(
                        l10n.mangaChapterSheetTitle,
                        style: Theme.of(sheetContext).textTheme.titleLarge,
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
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: manga.chapters.length,
                  itemBuilder: (context, index) {
                    final chapter = manga.chapters[index];
                    final selected = index == currentChapter;
                    return ListTile(
                      selected: selected,
                      leading: Icon(
                        chapter.isArchive
                            ? AppIcons.fileFormat
                            : AppIcons.folder,
                      ),
                      title: Text(
                        chapter.title.isEmpty
                            ? l10n.mangaChapterSheetTitle
                            : chapter.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        l10n.mangaChapterPageCount(chapter.pages.length),
                        style: TextStyle(color: tokens.textMuted),
                      ),
                      trailing: selected ? const Icon(AppIcons.selected) : null,
                      onTap: () => Navigator.of(sheetContext).pop(index),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
