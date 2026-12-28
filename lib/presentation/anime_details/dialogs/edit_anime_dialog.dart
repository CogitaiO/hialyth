import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/l10n.dart';
import '../../../../data/repositories/anime_repository.dart';
import '../../../../domain/anime.dart';
import '../../../../providers/repositories_provider.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/app_theme_extension.dart';
import '../../../../widgets/artwork_theme_scope.dart';
import '../../../widgets/dialog_cancel_button.dart';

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
  String? _titleError;
  String? _feedback;
  bool _saving = false;

  @override
  void dispose() {
    titleController.dispose();
    coverController.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    if (_saving) return;
    if (_feedback != null) setState(() => _feedback = null);
    try {
      final result = await FilePicker.pickFile(type: FileType.image);
      if (!mounted || result == null) return;
      final path = result.path;
      if (path == null || path.trim().isEmpty) {
        setState(() => _feedback = context.l10n.editAnimeImagePickerFailed);
        return;
      }
      coverController.text = path;
    } catch (_) {
      if (!mounted) return;
      setState(() => _feedback = context.l10n.editAnimeImagePickerFailed);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = titleController.text.trim();
    if (title.isEmpty) {
      setState(() {
        _feedback = null;
        _titleError = context.l10n.editAnimeTitleRequired;
      });
      return;
    }
    setState(() {
      _saving = true;
      _feedback = null;
      _titleError = null;
    });
    try {
      await ref
          .read(animeRepoProvider)
          .editAnimeDetails(widget.anime, title, coverController.text.trim());
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context);
      }
    } on DuplicateAnimeTitle {
      if (!mounted) return;
      _feedback = context.l10n.commonSaveFailed;
    } catch (_) {
      if (!mounted) return;
      _feedback = context.l10n.editAnimeSaveFailed;
    } finally {
      if (mounted) setState(() => _saving = false);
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
      scrollable: true,
      title: Row(
        children: [
          Icon(AppIcons.edit, color: primary),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: Text(l10n.dialogEdit)),
        ],
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleController,
              readOnly: _saving,
              style: TextStyle(color: tokens.textPrimary),
              onChanged: (_) {
                if (_titleError != null) {
                  setState(() => _titleError = null);
                }
              },
              decoration: InputDecoration(
                labelText: l10n.detailsTitleField,
                labelStyle: TextStyle(color: primary),
                errorText: _titleError,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: coverController,
              readOnly: _saving,
              style: TextStyle(color: tokens.textPrimary),
              decoration: InputDecoration(
                labelText: l10n.detailsPosterUrl,
                labelStyle: TextStyle(color: primary),
                suffixIcon: IconButton(
                  icon: Icon(AppIcons.folderOpen, color: primary),
                  tooltip: l10n.detailsChooseImage,
                  onPressed: _saving ? null : _pickCover,
                ),
              ),
            ),
            if (_feedback != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(_feedback!, style: TextStyle(color: tokens.danger)),
              ),
            ],
          ],
        ),
      ),
      actions: [
        DialogCancelButton(onPressed: () => Navigator.pop(context)),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(64, 48),
            backgroundColor: primary,
            foregroundColor: onPrimary,
          ),
          onPressed: _saving ? null : _save,
          child: Text(l10n.dialogSave, style: TextStyle(color: onPrimary)),
        ),
      ],
    );
  }
}
