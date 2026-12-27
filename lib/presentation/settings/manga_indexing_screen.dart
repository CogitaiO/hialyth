import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../core/operation.dart';
import '../../data/services/manga_index_models.dart';
import '../../providers/manga_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/app_back_button.dart';

/// Indexer settings: global auto-merge toggle and the permanent ignore list.
/// Nothing here touches files on disk; restoring only re-enables indexing.
class MangaIndexingScreen extends ConsumerWidget {
  const MangaIndexingScreen({super.key});

  Future<void> _restore(
    BuildContext context,
    WidgetRef ref,
    MangaIgnoredEntry entry,
  ) async {
    final outcome = await ref
        .read(mangaScanProvider.notifier)
        .restoreIgnoredEntry(entry);
    ref.read(mangaIgnoredEntriesProvider.notifier).reload();
    if (!context.mounted) return;
    final message = outcome is Applied<void>
        ? context.l10n.mangaRestored
        : outcome is Partial<void>
        ? context.l10n.mangaRestorePartial
        : context.l10n.commonOperationFailed;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final autoMerge = ref.watch(mangaAutoMergeProvider);
    final collapseDownloadCopies = ref.watch(
      mangaCollapseDownloadCopiesProvider,
    );
    final ignored = ref.watch(mangaIgnoredEntriesProvider);
    return Scaffold(
      backgroundColor: tokens.pageSurface,
      body: SafeArea(
        child: Column(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: tokens.titleBarSurface,
                border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                child: Row(
                  children: [
                    const AppBackButton(),
                    const SizedBox(width: AppSpacing.xxs),
                    Expanded(
                      child: Text(
                        l10n.settingsMangaIndexing,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  Material(
                    color: tokens.cardSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.lg),
                      side: BorderSide(color: tokens.borderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile(
                      key: const ValueKey('manga-collapse-download-copies'),
                      title: Text(l10n.mangaCollapseDownloadCopiesTitle),
                      subtitle: Text(
                        l10n.mangaCollapseDownloadCopiesDescription,
                      ),
                      value: collapseDownloadCopies,
                      onChanged: (value) async {
                        final saved = await ref
                            .read(mangaCollapseDownloadCopiesProvider.notifier)
                            .setCollapseDownloadCopies(value);
                        if (context.mounted && !saved) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            SnackBar(
                              content: Text(context.l10n.commonOperationFailed),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Material(
                    color: tokens.cardSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.lg),
                      side: BorderSide(color: tokens.borderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SwitchListTile(
                      key: const ValueKey('manga-auto-merge'),
                      title: Text(l10n.mangaAutoMergeTitle),
                      subtitle: Text(l10n.mangaAutoMergeDescription),
                      value: autoMerge,
                      onChanged: (value) async {
                        final saved = await ref
                            .read(mangaAutoMergeProvider.notifier)
                            .setAutoMerge(value);
                        if (context.mounted && !saved) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            SnackBar(
                              content: Text(context.l10n.commonOperationFailed),
                            ),
                          );
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    l10n.mangaIgnoredTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    l10n.mangaIgnoredNote,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: tokens.textMuted),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (ignored.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      decoration: BoxDecoration(
                        color: tokens.cardSurface,
                        borderRadius: BorderRadius.circular(AppRadii.lg),
                        border: Border.all(color: tokens.borderSubtle),
                      ),
                      child: Center(
                        child: Text(
                          l10n.mangaIgnoredEmpty,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: tokens.textMuted),
                        ),
                      ),
                    )
                  else
                    for (final entry in ignored)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Material(
                          key: ValueKey('manga-ignored-${entry.key}'),
                          color: tokens.cardSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadii.lg),
                            side: BorderSide(color: tokens.borderSubtle),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            leading: Icon(
                              entry.isTitle
                                  ? AppIcons.library
                                  : AppIcons.chapters,
                              color: tokens.textMuted,
                            ),
                            title: Text(
                              entry.title.isEmpty
                                  ? entry.mangaSourceKey
                                  : entry.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                entry.isTitle
                                    ? l10n.mangaIgnoredSeriesLabel
                                    : l10n.mangaIgnoredChapterLabel,
                                if (entry.sourceLabel.isNotEmpty)
                                  entry.sourceLabel,
                                if (entry.rootPath.isNotEmpty) entry.rootPath,
                              ].join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: tokens.textMuted),
                            ),
                            trailing: TextButton(
                              key: ValueKey('manga-restore-${entry.key}'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              onPressed: () => _restore(context, ref, entry),
                              child: Text(l10n.mangaRestore),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
