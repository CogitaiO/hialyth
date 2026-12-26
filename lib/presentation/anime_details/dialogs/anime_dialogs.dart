import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nekaido_pre/providers/library_provider.dart';

import '../../../../domain/anime.dart';
import '../../../../providers/repositories_provider.dart';
import '../../../../utils/os_utils.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_palette.dart';
import '../../../theme/app_surfaces.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_motion.dart';
import '../../../widgets/artwork_theme_scope.dart';
import '../../../core/localization/l10n.dart';
import 'collection_dialog.dart';

class AnimeDialogs {
  static Future<void> openFolderInOs(
    String? path, {
    TargetPlatform? platform,
  }) => OSUtils.openFolder(path, platform: platform);

  static void showAnimeStatsDialog(
    BuildContext context,
    Anime anime,
    Color accentColor,
  ) {
    int watchedCount = anime.episodePaths
        .toSet()
        .intersection(anime.watchedEpisodes.toSet())
        .length;
    double totalHours = (watchedCount * 24) / 60;
    String dateAdded =
        "${anime.dateAdded.day.toString().padLeft(2, '0')}.${anime.dateAdded.month.toString().padLeft(2, '0')}.${anime.dateAdded.year}";

    final theme = AppTheme.forArtworkContext(context, accentColor);
    final accentInk = AppSurfaces.accentInk(accentColor);
    showDialog(
      context: context,
      builder: (_) => Theme(
        data: theme,
        child: Builder(
          builder: (context) {
            final tokens = context.appTheme;
            return AlertDialog(
              backgroundColor: tokens.containerHigh,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.xl),
              ),
              title: Row(
                children: [
                  Icon(AppIcons.stats, color: accentInk),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    context.l10n.detailsInformation,
                    style: TextStyle(color: tokens.textPrimary),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildStatRow(context, context.l10n.detailsAdded, dateAdded),
                  const SizedBox(height: AppSpacing.sm),
                  _buildStatRow(
                    context,
                    context.l10n.detailsWatchedLabel,
                    context.l10n.detailsWatched(
                      anime.sortedEpisodes.length,
                      watchedCount,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _buildStatRow(
                    context,
                    context.l10n.detailsWatchTime,
                    context.l10n.detailsHours(totalHours.toStringAsFixed(1)),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  _buildStatRow(
                    context,
                    context.l10n.detailsFolderLabel,
                    anime.folderPath ?? context.l10n.commonUnknown,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    context.l10n.dialogClose,
                    style: TextStyle(color: accentInk),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static void showEditDialog(
    BuildContext context,
    WidgetRef ref,
    Anime anime,
    Color accentColor,
  ) {
    TextEditingController titleController = TextEditingController(
      text: anime.title,
    );
    TextEditingController coverController = TextEditingController(
      text: anime.coverUrl ?? '',
    );

    final theme = AppTheme.forArtworkContext(context, accentColor);
    showDialog(
      context: context,
      builder: (_) => Theme(
        data: theme,
        child: Builder(
          builder: (ctx) {
            final tokens = ctx.appTheme;
            return AlertDialog(
              backgroundColor: tokens.containerHigh,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.xl),
              ),
              title: Row(
                children: [
                  Icon(AppIcons.edit, color: accentColor),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    ctx.l10n.dialogEdit,
                    style: TextStyle(color: tokens.textPrimary),
                  ),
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
                        hintText: ctx.l10n.detailsTitleField,
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: accentColor),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    TextField(
                      controller: coverController,
                      style: TextStyle(color: tokens.textPrimary),
                      decoration: InputDecoration(
                        hintText: ctx.l10n.detailsPosterUrl,
                        focusedBorder: UnderlineInputBorder(
                          borderSide: BorderSide(color: accentColor),
                        ),
                        suffixIcon: IconButton(
                          icon: Icon(AppIcons.imageSearch, color: accentColor),
                          onPressed: () async {
                            final result = await FilePicker.pickFile(
                              type: FileType.image,
                            );
                            if (result?.path != null) {
                              coverController.text = result!.path!;
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(
                    ctx.l10n.dialogCancel,
                    style: TextStyle(color: tokens.textMuted),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentColor,
                    foregroundColor: AppPalette.onAccent(accentColor),
                  ),
                  onPressed: () async {
                    try {
                      await ref
                          .read(animeRepoProvider)
                          .editAnimeDetails(
                            anime,
                            titleController.text.trim(),
                            coverController.text.trim(),
                          );
                      if (ctx.mounted) Navigator.pop(ctx);
                    } catch (_) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text(ctx.l10n.commonSaveFailed)),
                        );
                      }
                    }
                  },
                  child: Text(
                    ctx.l10n.dialogSave,
                    style: TextStyle(color: AppPalette.onAccent(accentColor)),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static void showCollectionDialog(
    BuildContext context,
    WidgetRef ref,
    Anime anime,
    Color? accentColor, {
    String? artworkSource,
  }) {
    final allCollections = ref.read(allCollectionsProvider);
    final availableCollections = allCollections
        .where((c) => !anime.customCollections.contains(c))
        .toList();
    final repository = ref.read(animeRepoProvider);
    showDialog<void>(
      context: context,
      animationStyle: AppMotion.isReduced(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (_) => ArtworkThemeScope(
        artworkColor: accentColor,
        artworkSource: artworkSource,
        builder: (dialogContext) => CollectionDialog(
          collections: availableCollections,
          accentColor: Theme.of(dialogContext).colorScheme.primary,
          onSave: (name) async {
            if (!anime.customCollections.contains(name)) {
              await repository.addToCollection(anime.id, name);
            }
          },
        ),
      ),
    );
  }

  static Widget _buildStatRow(
    BuildContext context,
    String label,
    String value,
  ) {
    final tokens = context.appTheme;
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: TextStyle(color: tokens.textMuted, fontSize: 13),
          ),
        ),
        Expanded(
          flex: 3,
          child: Text(
            value,
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}
