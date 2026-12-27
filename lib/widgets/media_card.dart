import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/operation.dart';
import '../../providers/anime_metadata_provider.dart';
import '../../providers/metadata_provider.dart';
import '../../providers/repositories_provider.dart';
import '../../providers/settings_provider.dart';
import '../../data/services/metadata_source.dart';
import '../core/localization/l10n.dart';
import '../core/localization/metadata_messages.dart';
import '../data/services/metadata_request.dart';
import '../domain/anime.dart';
import '../presentation/anime_details/anime_details_screen.dart';
import '../presentation/anime_details/dialogs/anime_dialogs.dart';
import '../presentation/anime_details/dialogs/edit_anime_dialog.dart';
import '../presentation/player/player_screen.dart';
import '../theme/app_icons.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme_extension.dart';
import 'anime_artwork.dart';
import 'artwork_theme_scope.dart';
import 'confirmation_dialog.dart';
import 'library_card.dart';
import 'media_action_sheet.dart';
import 'metadata_search_dialog.dart';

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
        onSelected: () => _confirmDeleteAnime(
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

Future<void> _confirmDeleteAnime(
  BuildContext context,
  WidgetRef ref,
  Anime anime, {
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
  if (context.mounted && outcome is OperationFailure) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.commonOperationFailed)),
    );
  }
}

Future<void> _searchAnimeMetadata(
  BuildContext context,
  WidgetRef ref,
  Anime anime,
) async {
  final controller = ref.read(animeMetadataProvider);
  final registry = ref.read(metadataRegistryProvider);
  final defaultSourceId = registry
      .resolve(ref.read(settingsProvider).animeMetadataSource)
      .id;
  final candidate = await showDialog<MetadataCandidate>(
    context: context,
    builder: (_) => inheritAppTheme(
      context,
      MetadataSearchDialog(
        idPrefix: 'anime-metadata',
        initialQuery: anime.title,
        searchHint: context.l10n.metadataAnimeSearchHint,
        sources: controller.sources,
        defaultSourceId: defaultSourceId,
        kind: MetadataKind.anime,
      ),
    ),
  );
  if (candidate == null || !context.mounted) return;
  try {
    await controller.selectCandidate(
      anime,
      candidate,
      MetadataRequest(isCancelled: () => !context.mounted),
    );
  } catch (error) {
    if (context.mounted) _showMetadataFailure(context, metadataFailure(error));
    return;
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(context.l10n.metadataUpdated)));
}

void _showMetadataFailure(BuildContext context, MetadataFailure failure) {
  if (failure.reason == MetadataReason.cancelled) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        context.l10n.metadataMessage(
          failure.reason,
          retryAfter: failure.retryAfter,
        ),
      ),
    ),
  );
}

Future<void> _syncAnimeWithApi(
  BuildContext context,
  WidgetRef ref,
  Anime anime,
) async {
  ScaffoldMessenger.of(context).showSnackBar(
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.detailsMetadataUpdated),
          backgroundColor: context.appTheme.success,
        ),
      );
    }
  } catch (error) {
    if (context.mounted) _showMetadataFailure(context, metadataFailure(error));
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

  void _play(BuildContext context) {
    final path = anime.nextEpisodeToPlay ?? anime.sortedEpisodes.firstOrNull;
    if (path != null) {
      Navigator.push(
        context,
        AppMotion.pageRoute(
          context,
          builder: (_) => PlayerScreen(animeId: anime.id, videoPath: path),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final theme = Theme.of(context);
    final swatch = anime.ambientColorValue;
    final progressInk = tokens.accentInkFor(
      swatch == null ? tokens.accent : Color(swatch),
    );
    final titleStyle = theme.textTheme.titleMedium!.copyWith(
      color: tokens.textPrimary,
      height: 1.2,
    );
    final textScaler = MediaQuery.textScalerOf(context);
    final infoStyle = theme.textTheme.bodySmall!;
    final infoLineHeight =
        textScaler.scale(infoStyle.fontSize!) * (infoStyle.height ?? 1.3);
    final infoHeight = infoLineHeight > 14 ? infoLineHeight : 14.0;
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

    return LibraryGridCard(
      borderRadius: AppRadii.xl,
      onTap: () => _openDetails(context),
      onLongPress: () => showAnimeActionsSheet(context, ref, anime),
      coverBuilder: (context, active) => Hero(
        tag: 'poster_${anime.id}_library',
        flightShuttleBuilder: AnimePosterFlightShuttle.builder(
          cover: anime.coverUrl,
          title: anime.title,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimeArtwork(cover: anime.coverUrl, title: anime.title, radius: 0),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 72,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [tokens.scrim(0.75), Colors.transparent],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !active,
                child: ExcludeSemantics(
                  excluding: !active,
                  child: AnimatedOpacity(
                    opacity: active ? 1 : 0,
                    duration: AppMotion.resolveDuration(
                      context,
                      AppMotion.medium,
                    ),
                    curve: AppMotion.enter,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: tokens.scrim(0.28)),
                        if (anime.episodePaths.isNotEmpty)
                          Center(
                            child: IconButton.filled(
                              tooltip: context.l10n.detailsContinue(
                                anime.sortedEpisodes.indexOf(
                                      anime.nextEpisodeToPlay ??
                                          anime.sortedEpisodes.first,
                                    ) +
                                    1,
                              ),
                              iconSize: 30,
                              padding: const EdgeInsets.all(16),
                              onPressed: () => _play(context),
                              icon: const Icon(AppIcons.play),
                            ),
                          ),
                        Positioned(
                          top: 4,
                          right: 4,
                          child: IconButton(
                            tooltip: context.l10n.detailsMoreOptions,
                            style: IconButton.styleFrom(
                              backgroundColor: tokens.surfaceOverlay,
                              foregroundColor: tokens.textPrimary,
                            ),
                            icon: const Icon(AppIcons.more),
                            onPressed: () =>
                                showAnimeActionsSheet(context, ref, anime),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: AppSpacing.xs,
              left: AppSpacing.xs,
              child: LibraryCardBadge(
                label: statusLabel,
                textColor: statusColor,
                borderColor: tokens.borderFaint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (anime.watchProgress > 0)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: LibraryCardProgress(
                  value: anime.watchProgress,
                  color: progressInk,
                  backgroundColor: tokens.surfaceOverlay,
                ),
              ),
          ],
        ),
      ),
      title: anime.title,
      titleStyle: titleStyle,
      subtitle: SizedBox(
        height: infoHeight,
        child: Semantics(
          label: context.l10n.detailsWatched(
            anime.episodePaths.length,
            watched,
          ),
          excludeSemantics: true,
          child: Row(
            children: [
              Icon(AppIcons.checkCircle, size: 14, color: tokens.textMuted),
              const SizedBox(width: AppSpacing.xxs),
              Expanded(
                child: Text(
                  anime.progressFraction,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: infoStyle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
