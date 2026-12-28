import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../core/localization/scan_messages.dart';
import '../../data/services/direct_storage.dart';
import '../../data/services/library_folder_picker.dart';
import '../../providers/scan_provider.dart';
import '../../providers/settings_provider.dart';
import 'direct_storage_actions.dart';

Future<void> addLibraryFolder(BuildContext context, WidgetRef ref) async {
  if (ref.read(scanProvider).running) return;
  // Capture everything before the first await so the action also works when
  // the drawer that started it is already closing.
  final scanNotifier = ref.read(scanProvider.notifier);
  final existingRoots = List<String>.of(ref.read(savedFoldersProvider));
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final navigator = Navigator.maybeOf(context, rootNavigator: true);
  try {
    final picked = await pickLibraryFolder();
    if (picked == null) return;
    final path = await const DirectStorage().chooseRoot(
      picked,
      existingRoots: existingRoots,
      askForDirectAccess: () =>
          promptForDirectAccess(navigator: navigator, l10n: l10n),
    );
    if (path == null) return;
    final result = await scanNotifier.addFolder(path);
    if (result.blockedByMaintenance) {
      messenger?.showSnackBar(
        SnackBar(content: Text(l10n.commonOperationFailed)),
      );
      return;
    }
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          result.errors.isNotEmpty
              ? l10n.scanProblem(
                  result.failureReasons,
                  partial: result.committed > 0,
                )
              : result.cancelled
              ? l10n.libraryScanCancelled
              : result.committed == 0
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
