import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../data/services/direct_storage.dart';
import '../../data/services/library_folder_picker.dart';
import '../../l10n/app_localizations.dart';

/// Reauthorize an existing source without scanning or changing its identity.
Future<bool> reconnectMediaFolder(
  BuildContext context,
  List<String> roots, {
  Future<String?> Function() picker = pickLibraryFolder,
}) async {
  final l10n = context.l10n;
  final navigator = Navigator.of(context, rootNavigator: true);
  try {
    final picked = await picker();
    if (picked == null || picked.isEmpty || !context.mounted) return false;
    final selected = await const DirectStorage().chooseRoot(
      picked,
      existingRoots: roots,
      askForDirectAccess: () =>
          promptForDirectAccess(navigator: navigator, l10n: l10n),
      allowNewDirectRoot: false,
    );
    if (selected == null || !context.mounted) return false;
    if (roots.contains(selected)) return true;
  } catch (_) {
    // Platform errors may contain private paths.
  }
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(l10n.scanAccessDenied)));
  }
  return false;
}

const directAccessDialogKey = ValueKey('direct-access-dialog');
const directAccessOpenSettingsKey = ValueKey('direct-access-open-settings');
const directAccessStaySystemKey = ValueKey('direct-access-stay-system');
const directAccessCancelKey = ValueKey('direct-access-cancel');

/// Android direct roots are POSIX paths; SAF roots keep their content URI.
bool hasDirectStorageRoots(Iterable<String> roots) =>
    roots.any((root) => root.startsWith('/'));

/// Asks before opening Android's broad file-access settings. Returns true to
/// open settings, false to stay with system (SAF) access, and null to cancel.
Future<bool?> promptForDirectAccess({
  required NavigatorState? navigator,
  required AppLocalizations l10n,
}) async {
  if (navigator == null || !navigator.mounted) return false;
  return showDialog<bool>(
    context: navigator.context,
    builder: (_) => DirectAccessDialog(l10n: l10n),
  );
}

class DirectAccessDialog extends StatelessWidget {
  const DirectAccessDialog({super.key, required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: directAccessDialogKey,
      scrollable: true,
      title: Text(l10n.directAccessDialogTitle),
      content: Text(l10n.directAccessDialogBody),
      actions: [
        TextButton(
          key: directAccessCancelKey,
          style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
          onPressed: () => Navigator.pop(context, null),
          child: Text(l10n.dialogCancel),
        ),
        TextButton(
          key: directAccessStaySystemKey,
          style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.directAccessStayWithSystem),
        ),
        FilledButton(
          key: directAccessOpenSettingsKey,
          style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.directAccessOpenSettings),
        ),
      ],
    );
  }
}
