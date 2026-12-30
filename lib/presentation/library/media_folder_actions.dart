import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../core/operation.dart';
import '../../data/services/direct_storage.dart';
import '../../providers/manga_provider.dart';
import '../../providers/scan_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';
import '../../utils/media_label_formatter.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/confirmation_dialog.dart';
import 'direct_storage_actions.dart';
import 'library_drawer_host.dart';
import 'library_folder_actions.dart';

/// Adds a manga folder, captures its dependencies before the first await so it
/// also works after the drawer that started it is closing.
Future<void> addMangaFolder(BuildContext context, WidgetRef ref) async {
  if (ref.read(mangaScanProvider).running) return;
  final scanNotifier = ref.read(mangaScanProvider.notifier);
  final picker = ref.read(mangaFolderPickerProvider);
  final existingRoots = List<String>.of(ref.read(mangaFoldersProvider));
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.maybeOf(context, rootNavigator: true);
  try {
    final picked = await picker();
    if (picked == null || picked.isEmpty) return;
    final path = await const DirectStorage().chooseRoot(
      picked,
      existingRoots: existingRoots,
      askForDirectAccess: () =>
          promptForDirectAccess(navigator: navigator, l10n: l10n),
    );
    if (path == null || path.isEmpty) return;
    final ok = await scanNotifier.addFolder(path);
    final scan = scanNotifier.state;
    if (!ok && scan.cancelled) return;
    // The persistent banner owns failure and partial results, including retry.
    if (scan.error != null) return;
    final message = ok
        ? scan.warnings.isNotEmpty
              ? l10n.mangaScanWarnings(scan.warnings.length)
              : l10n.mangaFolderAdded
        : l10n.mangaScanFailed;
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(l10n.mangaScanFailed)));
  }
}

Future<void> openAnimeFoldersSheet(
  BuildContext context, {
  bool closeDrawer = false,
}) => _openFoldersSheet(context, manga: false, closeDrawer: closeDrawer);

Future<void> openMangaFoldersSheet(
  BuildContext context, {
  bool closeDrawer = false,
}) => _openFoldersSheet(context, manga: true, closeDrawer: closeDrawer);

Future<void> _openFoldersSheet(
  BuildContext context, {
  required bool manga,
  bool closeDrawer = false,
}) async {
  final rootContext = context;
  if (closeDrawer) {
    LibraryDrawerHost.close(context);
  }
  await showAppSheet<void>(
    context: rootContext,
    builder: (sheetContext) {
      return Consumer(
        builder: (context, ref, _) {
          final folders = manga
              ? ref.watch(mangaFoldersProvider)
              : ref.watch(savedFoldersProvider);
          final running = manga
              ? ref.watch(mangaScanProvider).running
              : ref.watch(scanProvider).running;
          final labels = MediaLabelFormatter.folderLabels(folders);
          final l10n = context.l10n;
          final tokens = context.appTheme;
          final header = Padding(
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
                    manga ? l10n.mangaFolders : l10n.animeFolders,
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
          );
          Widget folderRow(BuildContext context, int index) {
            if (folders.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  l10n.settingsNoFolders,
                  style: TextStyle(color: tokens.textMuted),
                ),
              );
            }
            final root = folders[index];
            return ListTile(
              leading: const Icon(AppIcons.folder),
              title: Tooltip(
                message: MediaLabelFormatter.detailedLocation(root),
                child: Text(
                  labels[index],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              trailing: IconButton(
                tooltip: manga
                    ? l10n.mangaRemoveFolder
                    : l10n.settingsRemoveFolder,
                icon: Icon(manga ? AppIcons.delete : AppIcons.close),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                padding: EdgeInsets.zero,
                onPressed: running
                    ? null
                    : () async {
                        if (manga && !await _confirmRemoveFolder(context)) {
                          return;
                        }
                        if (!context.mounted) return;
                        final removed = manga
                            ? await ref
                                      .read(mangaScanProvider.notifier)
                                      .removeFolder(root)
                                  is Applied<void>
                            : await ref
                                  .read(savedFoldersProvider.notifier)
                                  .removeFolder(root);
                        if (context.mounted && !removed) {
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                            SnackBar(
                              content: Text(context.l10n.commonOperationFailed),
                            ),
                          );
                        }
                      },
              ),
            );
          }

          final actions = Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: ValueKey(
                    manga ? 'manga-add-folder' : 'anime-sheet-add-folder',
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: running
                      ? null
                      : () {
                          Navigator.of(context).pop();
                          if (manga) {
                            addMangaFolder(context, ref);
                          } else {
                            addLibraryFolder(context, ref);
                          }
                        },
                  icon: const Icon(AppIcons.addFolder),
                  label: Text(
                    manga ? l10n.mangaAddFolder : l10n.libraryAddFolder,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                OutlinedButton.icon(
                  key: ValueKey(manga ? 'manga-rescan' : 'anime-sheet-rescan'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: folders.isEmpty || running
                      ? null
                      : () {
                          if (manga) {
                            ref.read(mangaScanProvider.notifier).rescanAll();
                          } else {
                            ref.read(scanProvider.notifier).scan(folders);
                          }
                          Navigator.of(context).pop();
                        },
                  icon: const Icon(AppIcons.rescan),
                  label: Text(manga ? l10n.mangaRescan : l10n.animeRescan),
                ),
              ],
            ),
          );
          final rows = folders.isEmpty ? 1 : folders.length;
          return SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .7,
              ),
              child: LayoutBuilder(
                builder: (context, bounds) {
                  // Keep actions pinned only when there is room for a folder row.
                  final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                  if (bounds.maxHeight < 320 * scale) {
                    return ListView.builder(
                      shrinkWrap: true,
                      itemCount: rows + 2,
                      itemBuilder: (context, index) {
                        if (index == 0) return header;
                        if (index == rows + 1) return actions;
                        return folderRow(context, index - 1);
                      },
                    );
                  }
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      header,
                      Flexible(
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: rows,
                          itemBuilder: folderRow,
                        ),
                      ),
                      actions,
                    ],
                  );
                },
              ),
            ),
          );
        },
      );
    },
  );
}

Future<bool> _confirmRemoveFolder(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final l10n = dialogContext.l10n;
      return ConfirmationDialog(
        title: l10n.mangaRemoveFolderTitle,
        body: l10n.mangaRemoveFolderBody,
        confirmLabel: l10n.dialogRemove,
        destructive: false,
      );
    },
  );
  return result ?? false;
}
