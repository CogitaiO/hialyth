import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/localization/l10n.dart';
import '../../../core/operation.dart';
import '../../../domain/anime.dart';
import '../../../providers/repositories_provider.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../utils/os_utils.dart';
import '../../../widgets/anime_artwork.dart';
import '../../../widgets/details_progress.dart';
import '../../../widgets/details_actions.dart';
import '../../../widgets/app_sheet.dart';
import '../../../widgets/artwork_theme_scope.dart';
import '../dialogs/remove_anime_dialog.dart';
import '../dialogs/edit_anime_dialog.dart';
import '../../../widgets/primary_action_button.dart';
import '../../player/player_screen.dart';
import '../anime_metadata_actions.dart';
import '../dialogs/anime_dialogs.dart';

class LeftControlPanel extends ConsumerWidget {
  final Anime anime;
  final String heroTag;
  final bool showPoster;
  final VoidCallback? onEpisodes;

  const LeftControlPanel({
    super.key,
    required this.anime,
    required this.heroTag,
    this.showPoster = true,
    this.onEpisodes,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = context.appTheme.accent;
    final l10n = context.l10n;
    final platform = Theme.of(context).platform;
    final canOpenFolder = OSUtils.canOpenFolder(
      anime.folderPath,
      platform: platform,
    );
    final paths = anime.sortedEpisodes;
    final targetPath = anime.nextEpisodeToPlay ?? paths.firstOrNull;
    final continueLabel = targetPath == null
        ? null
        : _continueLabel(context, paths, targetPath);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showPoster) ...[
          AspectRatio(
            aspectRatio: 2 / 3,
            child: Hero(
              tag: heroTag,
              flightShuttleBuilder: AnimePosterFlightShuttle.builder(
                cover: anime.coverUrl,
                title: anime.title,
              ),
              child: AnimeArtwork(
                cover: anime.coverUrl,
                title: anime.title,
                radius: AppRadii.xl,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (paths.isNotEmpty) ...[
          DetailsProgress(
            progressKey: const ValueKey('anime-details-progress'),
            label: anime.progressFraction,
            percent: anime.progressPercentage,
            value: anime.watchProgress,
            semanticsLabel: context.l10n.detailsProgressLabel,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (targetPath != null && continueLabel != null) ...[
          PrimaryActionButton(
            buttonKey: const ValueKey('anime-details-continue'),
            icon: AppIcons.play,
            label: continueLabel,
            onPressed: () {
              Navigator.of(context).push(
                AppMotion.pageRoute<void>(
                  context,
                  builder: (_) =>
                      PlayerScreen(animeId: anime.id, videoPath: targetPath),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        DetailsActions(
          prefix: 'anime',
          status: _label(context, anime.status),
          onStatus: () => _changeStatus(context, ref),
          contents: DetailsOption(
            AppIcons.videoLibrary,
            l10n.detailsEpisodesLabel,
            onEpisodes,
            key: const ValueKey('anime-details-episodes'),
          ),
          onCollection: () =>
              AnimeDialogs.showCollectionDialog(context, ref, anime, accent),
          options: [
            DetailsOption(
              AppIcons.image,
              platform == TargetPlatform.android
                  ? l10n.galleryCover
                  : l10n.detailsChooseImage,
              () => chooseAnimeCover(context, ref, anime),
              key: const ValueKey('anime-gallery-cover'),
            ),
            DetailsOption(
              AppIcons.info,
              l10n.detailsMetadata,
              () => openAnimeMetadataOptions(context, ref, anime),
              key: const ValueKey('anime-metadata-action'),
            ),
            DetailsOption(
              AppIcons.stats,
              l10n.detailsStatistics,
              () => AnimeDialogs.showAnimeStatsDialog(context, anime, accent),
            ),
            DetailsOption(
              AppIcons.edit,
              l10n.detailsEditPoster,
              () => AnimeDialogs.showEditDialog(context, ref, anime, accent),
            ),
            DetailsOption(
              AppIcons.doneAll,
              l10n.detailsMarkAllWatched,
              () => _mutate(
                context,
                () => ref
                    .read(animeRepoProvider)
                    .markAllEpisodesWatched(anime.id),
                'markAllWatched',
              ),
            ),
            if (canOpenFolder)
              DetailsOption(
                AppIcons.folderOpen,
                l10n.detailsOpenFolderInManager,
                () async {
                  final opened = await AnimeDialogs.openFolderInOs(
                    anime.folderPath,
                    platform: platform,
                  );
                  if (!opened && context.mounted) {
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      SnackBar(content: Text(l10n.detailsOpenFolderFailed)),
                    );
                  }
                },
              ),
            DetailsOption(
              AppIcons.delete,
              l10n.detailsRemoveFromLibrary,
              () => confirmDeleteAnime(
                context,
                ref,
                anime,
                artworkColor: accent,
                closeDetails: true,
              ),
              danger: true,
              key: const ValueKey('anime-details-remove'),
            ),
          ],
        ),
      ],
    );
  }

  String _continueLabel(
    BuildContext context,
    List<String> paths,
    String targetPath,
  ) {
    final episode = paths.indexOf(targetPath) + 1;
    if (anime.nextEpisodeToPlay != null && anime.watchedEpisodes.isNotEmpty) {
      return context.l10n.detailsContinue(episode);
    }
    return context.l10n.detailsPlayFromStart;
  }

  String _label(BuildContext context, AnimeStatus status) => switch (status) {
    AnimeStatus.planned => context.l10n.statusPlanned,
    AnimeStatus.watching => context.l10n.statusWatching,
    AnimeStatus.completed => context.l10n.statusCompleted,
    AnimeStatus.dropped => context.l10n.statusDropped,
  };

  Future<void> _changeStatus(BuildContext context, WidgetRef ref) async {
    final selected = await showAppSheet<AnimeStatus>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => inheritAppTheme(
        context,
        SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(title: Text(context.l10n.libraryDrawerStatus)),
                for (final status in AnimeStatus.values)
                  ListTile(
                    selected: status == anime.status,
                    leading: Icon(switch (status) {
                      AnimeStatus.watching => AppIcons.watching,
                      AnimeStatus.planned => AppIcons.planned,
                      AnimeStatus.completed => AppIcons.completed,
                      AnimeStatus.dropped => AppIcons.dropped,
                    }),
                    title: Text(_label(context, status)),
                    trailing: status == anime.status
                        ? const Icon(AppIcons.checkCircle)
                        : null,
                    onTap: () => Navigator.pop(sheet, status),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (selected == null || !context.mounted) return;
    await _mutate(
      context,
      () => ref.read(animeRepoProvider).updateStatus(anime.id, selected),
      'updateStatus',
    );
  }

  Future<void> _mutate(
    BuildContext context,
    Future<OperationOutcome<bool>> Function() action,
    String stage,
  ) async {
    OperationOutcome<bool> outcome;
    try {
      outcome = await action();
    } catch (error, stack) {
      outcome = OperationFailure(
        OperationAttempt('mutation'),
        stage,
        error,
        stack,
      );
    }
    if (context.mounted && outcome is OperationFailure) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.l10n.commonOperationFailed)),
      );
    }
  }
}
