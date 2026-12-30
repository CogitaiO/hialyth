import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/l10n.dart';
import '../../../core/operation.dart';
import '../../../domain/anime.dart';
import '../../../providers/repositories_provider.dart';
import '../../../widgets/artwork_theme_scope.dart';
import '../../../widgets/confirmation_dialog.dart';

Future<void> confirmDeleteAnime(
  BuildContext context,
  WidgetRef ref,
  Anime anime, {
  bool closeDetails = false,
  Color? artworkColor,
  String? artworkSource,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (_) => ArtworkThemeScope(
      artworkColor: artworkColor,
      artworkSource: artworkSource,
      builder: (dialogContext) {
        final l10n = dialogContext.l10n;
        return ConfirmationDialog(
          title: l10n.detailsRemoveConfirmTitle(anime.title),
          body: l10n.detailsRemoveConfirmBody,
          confirmLabel: l10n.dialogDelete,
          destructive: true,
        );
      },
    ),
  );
  if (confirmed != true || !context.mounted) return;
  OperationOutcome<bool> outcome;
  try {
    outcome = await ref.read(animeRepoProvider).deleteAnime(anime.id);
  } catch (error, stack) {
    outcome = OperationFailure(
      OperationAttempt('mutation'),
      'delete',
      error,
      stack,
    );
  }
  if (closeDetails &&
      context.mounted &&
      outcome is Applied<bool> &&
      ModalRoute.isCurrentOf(context) == true) {
    Navigator.of(context).maybePop();
  }
  if (context.mounted && outcome is OperationFailure) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.commonOperationFailed)),
    );
  }
}
