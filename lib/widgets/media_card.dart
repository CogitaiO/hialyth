import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/localization/l10n.dart';
import '../data/services/metadata_request.dart';
import '../domain/anime.dart';
import '../presentation/anime_details/anime_details_screen.dart';
import '../presentation/anime_details/anime_metadata_actions.dart';
import '../presentation/anime_details/dialogs/anime_dialogs.dart';
import '../presentation/anime_details/dialogs/edit_anime_dialog.dart';

import '../providers/anime_metadata_provider.dart';
import '../providers/repositories_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/app_icons.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme_extension.dart';
import 'anime_artwork.dart';
import '../presentation/anime_details/dialogs/remove_anime_dialog.dart';
import 'library_card.dart';
import 'media_action_sheet.dart';

/// Height of the title + one info line + padding block below an AnimeCard
/// poster. Kept in sync with [AnimeCard] so the grid can size a strict 2:3
/// poster while still respecting the system text scale.
double animeCardTextBlockHeight(BuildContext context) {
  final tokens = context.appTheme;
  final theme = Theme.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  final titleStyle = theme.textTheme.titleMedium!.copyWith(
    color: tokens.textPrimary,
    height: 1.2,
  );
  final titleHeight =
      scaler.scale(titleStyle.fontSize!) * titleStyle.height! * 2;
  final infoStyle = theme.textTheme.bodySmall!;
  final infoLineHeight =
      scaler.scale(infoStyle.fontSize!) * (infoStyle.height ?? 1.3);
  final infoHeight = infoLineHeight > 14 ? infoLineHeight : 14.0;
  return (AppSpacing.s10 * 2 + titleHeight + AppSpacing.xxs + infoHeight)
          .ceilToDouble() +
      2;
}

({Color? color, String? source}) _animeArtworkHints(Anime anime) {
  final cached = anime.ambientColorValue;
  if (cached != null) {
    return (color: cached == 0 ? null : Color(cached), source: null);
  }
  final cover = anime.coverUrl?.trim();
  return (color: null, source: cover == null || cover.isEmpty ? null : cover);
}

/// Opens the shared action sheet for an [Anime] library card or list item.
Future<void> showAnimeActionsSheet(
  BuildContext context,
  WidgetRef ref,
  Anime anime,
) {
  final l10n = context.l10n;
  final hints = _animeArtworkHints(anime);
  return showMediaActionSheet(
    context,
    title: anime.title,
    artworkColor: hints.color,
    artworkSource: hints.source,
    cover: AnimeArtwork(cover: anime.coverUrl, title: anime.title, radius: 0),
    actions: [
      MediaActionSheetItem(
        key: const ValueKey('anime-action-sync'),
        icon: AppIcons.rescan,
        label: l10n.detailsUpdateFromNetwork,
        onSelected: () => _syncAnimeWithApi(context, ref, anime),
      ),
      MediaActionSheetItem(
        key: const ValueKey('anime-action-metadata-search'),
        icon: AppIcons.search,
        label: l10n.detailsSearchMetadata,
        onSelected: () => _searchAnimeMetadata(context, ref, anime),
      ),
      MediaActionSheetItem(
        key: const ValueKey('anime-action-edit'),
        icon: AppIcons.edit,
        label: l10n.detailsEditPoster,
        onSelected: () => showEditAnimeDialog(
          context,
          anime,
          artworkColor: hints.color,
          artworkSource: hints.source,
        ),
      ),
      MediaActionSheetItem(
        key: const ValueKey('anime-action-collection'),
        icon: AppIcons.collections,
        label: l10n.detailsAddToCollection,
        onSelected: () => AnimeDialogs.showCollectionDialog(
          context,
          ref,
          anime,
          hints.color,
          artworkSource: hints.source,
        ),
      ),
      MediaActionSheetItem(
        key: const ValueKey('anime-action-remove'),
        icon: AppIcons.delete,
        label: l10n.detailsRemoveFromLibrary,
        destructive: true,
        onSelected: () => confirmDeleteAnime(
          context,
          ref,
          anime,
          artworkColor: hints.color,
          artworkSource: hints.source,
        ),
      ),
    ],
  );
}

Future<void> _searchAnimeMetadata(
  BuildContext context,
  WidgetRef ref,
  Anime anime,
) => searchAnimeMetadata(context, ref, anime);

Future<void> _syncAnimeWithApi(
  BuildContext context,
  WidgetRef ref,
  Anime anime,
) async {
  if (anime.hasMetadata) {
    await fetchAnimeMetadata(context, ref, anime);
    return;
  }
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(context.l10n.detailsSyncingMetadata(anime.title))),
  );
  final fetchMetadata = ref.read(animeMetadataFetcherProvider);
  final repository = ref.read(animeRepoProvider);
  final sourceId = ref.read(settingsProvider).animeMetadataSource;
  final request = MetadataRequest(
    isCancelled: () =>
        !context.mounted ||
        ref.read(settingsProvider).animeMetadataSource != sourceId,
  );
  try {
    final meta = await fetchMetadata(anime.title, request);
    request.check();
    if (meta == null) throw const MetadataFailure(MetadataReason.empty);
    if (anime.hasMetadata &&
        (anime.boundSource != meta.source ||
            anime.boundExternalId != meta.externalId)) {
      throw const MetadataFailure(MetadataReason.ambiguous);
    }
    await saveMetadata(
      meta.source,
      () => repository.applyMetadata(
        anime.id,
        meta,
        expected: anime,
        replaceCover: true,
      ),
    );
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(context.l10n.detailsMetadataUpdated),
          backgroundColor: context.appTheme.success,
        ),
      );
    }
  } catch (error) {
    if (!context.mounted) return;
    final failure = metadataFailure(error);
    if (failure.reason == MetadataReason.ambiguous) {
      final controller = ref.read(animeMetadataProvider);
      try {
        final candidates = await controller.search(
          anime.title,
          sourceId: controller.sourceId,
          request: MetadataRequest(isCancelled: () => !context.mounted),
        );
        if (!context.mounted) return;
        if (candidates.isNotEmpty) {
          await searchAnimeMetadata(
            context,
            ref,
            anime,
            initialCandidates: candidates,
          );
          return;
        }
      } catch (_) {
        // Fall through to the normal failure message.
      }
      if (!context.mounted) return;
    }
    showAnimeMetadataFailure(context, failure);
  }
}

class AnimeCard extends ConsumerWidget {
  final Anime anime;
  const AnimeCard({super.key, required this.anime});

  void _openDetails(BuildContext context) {
    Navigator.push(
      context,
      AppMotion.pageRoute(
        context,
        builder: (_) => AnimeDetailsScreen(
          animeId: anime.id,
          heroTag: 'poster_${anime.id}_library',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final swatch = anime.ambientColorValue;
    final progressInk = tokens.accentInkFor(
      swatch == null ? tokens.accent : Color(swatch),
    );
    final watched = anime.episodePaths
        .toSet()
        .intersection(anime.watchedEpisodes.toSet())
        .length;
    final (statusLabel, statusColor) = switch (anime.status) {
      AnimeStatus.planned => (context.l10n.statusPlanned, tokens.statusPlanned),
      AnimeStatus.watching => (
        context.l10n.statusWatching,
        tokens.statusWatching,
      ),
      AnimeStatus.completed => (
        context.l10n.statusCompleted,
        tokens.statusCompleted,
      ),
      AnimeStatus.dropped => (context.l10n.statusDropped, tokens.statusDropped),
    };

    return MediaGridCard(
      onTap: () => _openDetails(context),
      onLongPress: () => showAnimeActionsSheet(context, ref, anime),
      title: anime.title,
      cover: Hero(
        tag: 'poster_${anime.id}_library',
        flightShuttleBuilder: AnimePosterFlightShuttle.builder(
          cover: anime.coverUrl,
          title: anime.title,
        ),
        child: AnimeArtwork(
          cover: anime.coverUrl,
          title: anime.title,
          radius: 0,
        ),
      ),
      statusLabel: statusLabel,
      statusColor: statusColor,
      progress: anime.watchProgress,
      progressInk: progressInk,
      progressLabel: anime.progressFraction,
      progressSemantics: context.l10n.detailsWatched(
        anime.episodePaths.length,
        watched,
      ),
    );
  }
}

class MediaGridCard extends StatelessWidget {
  const MediaGridCard({
    super.key,
    this.cardKey,
    this.progressKey,
    required this.title,
    required this.cover,
    required this.statusLabel,
    required this.statusColor,
    required this.progress,
    required this.progressInk,
    required this.progressLabel,
    required this.progressSemantics,
    required this.onTap,
    required this.onLongPress,
    this.badge,
  });
  final Key? cardKey, progressKey;
  final String title, statusLabel, progressLabel, progressSemantics;
  final Color statusColor, progressInk;
  final double progress;
  final Widget cover;
  final Widget? badge;
  final VoidCallback onTap, onLongPress;
  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return LibraryGridCard(
      cardKey: cardKey,
      semanticsLabel: '$title. $progressSemantics. $statusLabel',
      borderRadius: AppRadii.xl,
      onTap: onTap,
      onLongPress: onLongPress,
      cover: Stack(
        fit: StackFit.expand,
        children: [
          cover,
          Positioned(
            top: AppSpacing.xs,
            left: AppSpacing.xs,
            right: AppSpacing.xs,
            child: Align(
              alignment: Alignment.centerLeft,
              child: LibraryCardBadge(
                label: statusLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textColor: statusColor,
                borderColor: tokens.borderFaint,
              ),
            ),
          ),
          if (badge != null)
            Positioned(
              left: AppSpacing.xs,
              bottom: AppSpacing.xs,
              child: badge!,
            ),
          if (progress > 0)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: LibraryCardProgress(
                value: progress,
                color: progressInk,
                backgroundColor: tokens.surfaceOverlay,
              ),
            ),
        ],
      ),
      title: title,
      subtitle: Semantics(
        label: progressSemantics,
        excludeSemantics: true,
        child: Row(
          children: [
            Icon(AppIcons.checkCircle, size: 14, color: tokens.textMuted),
            const SizedBox(width: AppSpacing.xxs),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  progressLabel,
                  key: progressKey,
                  maxLines: 1,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
