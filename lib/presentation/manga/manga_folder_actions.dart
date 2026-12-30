import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../core/operation.dart';
import '../../data/services/direct_storage.dart';
import '../../providers/manga_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';
import '../../utils/media_label_formatter.dart';
import '../../widgets/app_sheet.dart';
import '../../widgets/confirmation_dialog.dart';
import '../library/direct_storage_actions.dart';
import '../library/library_drawer_host.dart';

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

Future<void> openMangaFoldersSheet(
  BuildContext context, {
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
          final folders = ref.watch(mangaFoldersProvider);
          final scan = ref.watch(mangaScanProvider);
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
                tooltip: l10n.mangaRemoveFolder,
                icon: const Icon(AppIcons.delete),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                padding: EdgeInsets.zero,
                onPressed: () async {
                  final confirmed = await _confirmRemoveFolder(context);
                  if (!confirmed) return;
                  final outcome = await ref
                      .read(mangaScanProvider.notifier)
                      .removeFolder(root);
                  if (context.mounted && outcome is! Applied<void>) {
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
                  key: const ValueKey('manga-add-folder'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: scan.running
                      ? null
                      : () {
                          Navigator.of(context).pop();
                          addMangaFolder(context, ref);
                        },
                  icon: const Icon(AppIcons.addFolder),
                  label: Text(l10n.mangaAddFolder),
                ),
                const SizedBox(height: AppSpacing.xs),
                OutlinedButton.icon(
                  key: const ValueKey('manga-rescan'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: folders.isEmpty || scan.running
                      ? null
                      : () {
                          final notifier = ref.read(mangaScanProvider.notifier);
                          Navigator.of(context).pop();
                          notifier.rescanAll();
                        },
                  icon: const Icon(AppIcons.rescan),
                  label: Text(l10n.mangaRescan),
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
