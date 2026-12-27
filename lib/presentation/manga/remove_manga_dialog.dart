import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../widgets/confirmation_dialog.dart';

class RemoveMangaDialog extends StatelessWidget {
  const RemoveMangaDialog(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => ConfirmationDialog(
    key: const ValueKey('manga-remove-title-dialog'),
    title: context.l10n.mangaRemoveTitleConfirmTitle(title),
    body: context.l10n.mangaRemoveTitleConfirmBody,
    confirmKey: const ValueKey('manga-remove-title-confirm'),
    confirmLabel: context.l10n.dialogRemove,
    destructive: true,
  );
}
