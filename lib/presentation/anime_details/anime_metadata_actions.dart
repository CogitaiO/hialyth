import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../core/localization/metadata_messages.dart';
import '../../data/services/metadata_request.dart';
import '../../data/services/metadata_source.dart';
import '../../domain/anime.dart';
import '../../providers/anime_metadata_provider.dart';
import '../../providers/metadata_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/artwork_theme_scope.dart';
import '../../widgets/media_metadata_actions.dart';
import '../../widgets/metadata_search_dialog.dart';

void showAnimeMetadataFailure(BuildContext context, MetadataFailure failure) {
  if (failure.reason == MetadataReason.cancelled || !context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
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

/// Opens the shared metadata sheet and dispatches the selected action.
Future<void> openAnimeMetadataOptions(
  BuildContext context,
  WidgetRef ref,
  Anime anime,
) async {
  final controller = ref.read(animeMetadataProvider);
  final registry = ref.read(metadataRegistryProvider);
  final source = registry.resolve(controller.sourceId);
  final action = await showMediaMetadataActions(
    context,
    idPrefix: 'anime-metadata',
    sourceName: source.displayName,
  );
  if (!context.mounted || action == null) return;
  switch (action) {
    case MediaMetadataAction.fetch:
      await fetchAnimeMetadata(context, ref, anime);
    case MediaMetadataAction.search:
      await searchAnimeMetadata(context, ref, anime);
  }
}

/// Refreshes the linked source entry when possible, otherwise looks for one
/// unique exact match. Ambiguous results open manual selection instead of
/// replacing an existing binding.
Future<void> fetchAnimeMetadata(
  BuildContext context,
  WidgetRef ref,
  Anime anime,
) async {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(context.l10n.detailsSyncingMetadata(anime.title))),
  );
  final controller = ref.read(animeMetadataProvider);
  final registry = ref.read(metadataRegistryProvider);
  final configuredSource = ref.read(settingsProvider).animeMetadataSource;
  final boundSourceId = anime.boundSource;
  final boundExternalId = anime.boundExternalId;
  final refreshesLinkedSource =
      anime.hasMetadata &&
      boundSourceId != null &&
      boundExternalId != null &&
      boundExternalId.isNotEmpty &&
      registry.byId(boundSourceId) != null;
  final request = MetadataRequest(
    isCancelled: () =>
        !context.mounted ||
        (!refreshesLinkedSource &&
            ref.read(settingsProvider).animeMetadataSource != configuredSource),
  );
  final AnimeLookupResult result;
  try {
    result = await controller.lookup(anime, request: request);
  } catch (error) {
    if (context.mounted) {
      showAnimeMetadataFailure(context, metadataFailure(error));
    }
    return;
  }
  if (!context.mounted) return;
  if (result.issue case final issue?) {
    showAnimeMetadataFailure(context, issue);
    return;
  }
  if (result.applied) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(context.l10n.detailsMetadataUpdated),
        backgroundColor: context.appTheme.success,
      ),
    );
    return;
  }
  if (result.needsManualSelection) {
    await searchAnimeMetadata(
      context,
      ref,
      anime,
      initialQuery: result.query,
      initialCandidates: result.candidates,
    );
    return;
  }
  showAnimeMetadataFailure(
    context,
    const MetadataFailure(MetadataReason.unknown),
  );
}

/// Opens the shared metadata search dialog and applies the selected candidate.
Future<void> searchAnimeMetadata(
  BuildContext context,
  WidgetRef ref,
  Anime anime, {
  String? initialQuery,
  List<MetadataCandidate>? initialCandidates,
}) async {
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
        initialQuery: initialQuery ?? anime.title,
        searchHint: context.l10n.metadataAnimeSearchHint,
        initialCandidates: initialCandidates,
        sources: controller.sources,
        defaultSourceId: defaultSourceId,
        kind: MetadataKind.anime,
      ),
    ),
  );
  if (candidate == null || !context.mounted) return;
  final request = MetadataRequest(isCancelled: () => !context.mounted);
  try {
    await controller.selectCandidate(anime, candidate, request);
  } catch (error) {
    if (context.mounted) {
      showAnimeMetadataFailure(context, metadataFailure(error));
    }
    return;
  }
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(SnackBar(content: Text(context.l10n.metadataUpdated)));
}
