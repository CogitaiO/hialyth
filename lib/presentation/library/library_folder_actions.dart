import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../data/services/library_folder_picker.dart';
import '../../providers/scan_provider.dart';
import '../../providers/settings_provider.dart';

Future<void> addLibraryFolder(BuildContext context, WidgetRef ref) async {
  if (ref.read(scanProvider).running) return;
  // Capture everything before the first await so the action also works when
  // the drawer that started it is already closing.
  final scanNotifier = ref.read(scanProvider.notifier);
  final savedFolders = ref.read(savedFoldersProvider.notifier);
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final path = await pickLibraryFolder();
    if (path == null) return;
    final result = await scanNotifier.scan([path]);
    if (result.blockedByMaintenance) {
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.commonOperationFailed)),
      );
      return;
    }
    final saved = !result.cancelled && result.errors.isEmpty
        ? await savedFolders.addFolder(path)
        : false;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          result.errors.isNotEmpty
              ? l10n.libraryScanError
              : result.cancelled
              ? l10n.libraryScanCancelled
              : !saved
              ? l10n.commonOperationFailed
              : result.unclassified > 0
              ? l10n.libraryUnclassified(result.unclassified)
              : result.warnings > 0
              ? l10n.libraryMetadataWarning
              : l10n.libraryFolderAdded,
        ),
      ),
    );
  } catch (_) {
    messenger?.showSnackBar(SnackBar(content: Text(l10n.libraryScanError)));
  }
}
