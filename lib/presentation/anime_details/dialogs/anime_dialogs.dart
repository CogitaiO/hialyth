import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nekaido_pre/providers/library_provider.dart';

import '../../../../domain/anime.dart';
import '../../../../providers/repositories_provider.dart';
import '../../../../utils/os_utils.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_surfaces.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_motion.dart';
import '../../../widgets/artwork_theme_scope.dart';
import '../../../core/localization/l10n.dart';
import 'collection_dialog.dart';
import 'edit_anime_dialog.dart';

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
    showEditAnimeDialog(context, anime, artworkColor: accentColor);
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
