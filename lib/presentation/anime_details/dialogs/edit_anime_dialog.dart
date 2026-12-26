import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/l10n.dart';
import '../../../../domain/anime.dart';
import '../../../../providers/repositories_provider.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/app_theme_extension.dart';
import '../../../../widgets/artwork_theme_scope.dart';

/// Opens the shared anime edit dialog using the card's or artwork's accent.
Future<void> showEditAnimeDialog(
  BuildContext context,
  Anime anime, {
  Color? artworkColor,
  String? artworkSource,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => ArtworkThemeScope(
      artworkColor: artworkColor,
      artworkSource: artworkSource,
      builder: (_) => EditAnimeDialog(anime: anime),
    ),
  );
}

/// Shared editor for an anime title and poster URL.
///
/// Owns and disposes its [TextEditingController]s so the sheet/card dialog
/// paths cannot leak them.
class EditAnimeDialog extends ConsumerStatefulWidget {
  const EditAnimeDialog({super.key, required this.anime});

  final Anime anime;

  @override
  ConsumerState<EditAnimeDialog> createState() => EditAnimeDialogState();
}

class EditAnimeDialogState extends ConsumerState<EditAnimeDialog> {
  late final TextEditingController titleController = TextEditingController(
    text: widget.anime.title,
  );
  late final TextEditingController coverController = TextEditingController(
    text: widget.anime.coverUrl ?? '',
  );

  @override
  void dispose() {
    titleController.dispose();
    coverController.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    final result = await FilePicker.pickFile(type: FileType.image);
    if (!mounted) return;
    final path = result?.path;
    if (path != null) coverController.text = path;
  }

  Future<void> _save() async {
    try {
      await ref
          .read(animeRepoProvider)
          .editAnimeDetails(
            widget.anime,
            titleController.text.trim(),
            coverController.text.trim(),
          );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.commonSaveFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final primary = scheme.primary;
    final onPrimary = scheme.onPrimary;
    return AlertDialog(
      backgroundColor: tokens.containerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.xl),
      ),
      title: Row(
        children: [
          Icon(AppIcons.edit, color: primary),
          const SizedBox(width: AppSpacing.xs),
          Text(l10n.dialogEdit, style: TextStyle(color: tokens.textPrimary)),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleController,
              style: TextStyle(color: tokens.textPrimary),
              decoration: InputDecoration(
                labelText: l10n.detailsTitleField,
                labelStyle: TextStyle(color: primary),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: coverController,
              style: TextStyle(color: tokens.textPrimary),
              decoration: InputDecoration(
                labelText: l10n.detailsPosterUrl,
                labelStyle: TextStyle(color: primary),
                suffixIcon: IconButton(
                  icon: Icon(AppIcons.folderOpen, color: primary),
                  tooltip: l10n.detailsChooseImage,
                  onPressed: _pickCover,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            l10n.dialogCancel,
            style: TextStyle(color: tokens.textMuted),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: primary,
            foregroundColor: onPrimary,
          ),
          onPressed: _save,
          child: Text(l10n.dialogSave, style: TextStyle(color: onPrimary)),
        ),
      ],
    );
  }
}
