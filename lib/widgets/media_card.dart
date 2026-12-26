import 'package:material_ui/material_ui.dart';

import '../theme/app_surfaces.dart';
import '../widgets/artwork_theme_scope.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:nekaido_pre/data/services/shikimori_service.dart';

import '../domain/anime.dart';
import '../presentation/anime_details/anime_details_screen.dart';
import '../../providers/repositories_provider.dart';
import '../presentation/anime_details/dialogs/anime_dialogs.dart';
import '../theme/app_icons.dart';
import 'anime_artwork.dart';
import '../theme/app_breakpoints.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme_extension.dart';
import '../core/localization/l10n.dart';
import '../presentation/player/player_screen.dart';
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

class AnimeCard extends ConsumerStatefulWidget {
  final Anime anime;
  const AnimeCard({super.key, required this.anime});

  @override
  ConsumerState<AnimeCard> createState() => _AnimeCardState();
}

class _AnimeCardState extends ConsumerState<AnimeCard> {
  bool _isHovered = false;
  bool _isFocused = false;
  bool _isPressed = false;

  void _openDetails() {
    Navigator.push(
      context,
      AppMotion.pageRoute(
        context,
        builder: (_) => AnimeDetailsScreen(
          animeId: widget.anime.id,
          heroTag: 'poster_${widget.anime.id}_library',
        ),
      ),
    );
  }

  void _play() {
    final path =
        widget.anime.nextEpisodeToPlay ??
        widget.anime.sortedEpisodes.firstOrNull;
    if (path != null) {
      Navigator.push(
        context,
        AppMotion.pageRoute(
          context,
          builder: (_) =>
              PlayerScreen(animeId: widget.anime.id, videoPath: path),
        ),
      );
    }
  }

  /// Shared poster surface hints: a cached ambient value wins; otherwise the
  /// raw cover source lets the menu resolve its color asynchronously.
  ({Color? color, String? source}) _artworkHints() {
    final cached = widget.anime.ambientColorValue;
    if (cached != null) {
      return (color: cached == 0 ? null : Color(cached), source: null);
    }
    final cover = widget.anime.coverUrl?.trim();
    return (color: null, source: cover == null || cover.isEmpty ? null : cover);
  }

  Future<void> _showActionsSheet(BuildContext context) {
    final l10n = context.l10n;
    final hints = _artworkHints();
    return showMediaActionSheet(
      context,
      title: widget.anime.title,
      artworkColor: hints.color,
      artworkSource: hints.source,
      cover: AnimeArtwork(
        cover: widget.anime.coverUrl,
        title: widget.anime.title,
        radius: 0,
      ),
      actions: [
        MediaActionSheetItem(
          key: const ValueKey('anime-action-sync'),
          icon: AppIcons.rescan,
          label: l10n.detailsUpdateFromNetwork,
          onSelected: () => _syncWithApi(context, ref),
        ),
        MediaActionSheetItem(
          key: const ValueKey('anime-action-edit'),
          icon: AppIcons.edit,
          label: l10n.detailsEditPoster,
          onSelected: () => _showEditDialog(
            context,
            ref,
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
            widget.anime,
            hints.color,
            artworkSource: hints.source,
          ),
        ),
        MediaActionSheetItem(
          key: const ValueKey('anime-action-remove'),
          icon: AppIcons.delete,
          label: l10n.detailsRemoveFromLibrary,
          destructive: true,
          onSelected: () => _confirmDelete(
            context,
            ref,
            artworkColor: hints.color,
            artworkSource: hints.source,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final swatch = widget.anime.ambientColorValue;
    final progressInk = AppSurfaces.accentInk(
      swatch == null ? scheme.primary : Color(swatch),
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
    final active = _isHovered || _isFocused;
    final watched = widget.anime.episodePaths
        .toSet()
        .intersection(widget.anime.watchedEpisodes.toSet())
        .length;
    final (statusLabel, statusColor) = switch (widget.anime.status) {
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
    return FocusableActionDetector(
      onShowFocusHighlight: (value) => setState(() => _isFocused = value),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _openDetails();
            return null;
          },
        ),
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () => setState(() => _isPressed = false),
          onTap: _openDetails,
          onSecondaryTapDown: (_) => _showActionsSheet(context),
          onLongPress: () => _showActionsSheet(context),
          child: AnimatedScale(
            scale: _isPressed ? 0.985 : (active ? 1.015 : 1),
            duration: AppMotion.resolveDuration(context, AppMotion.normal),
            curve: AppMotion.enter,
            child: AnimatedContainer(
              duration: AppMotion.resolveDuration(context, AppMotion.normal),
              curve: AppMotion.enter,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: active ? tokens.container : tokens.cardSurface,
                borderRadius: BorderRadius.circular(AppRadii.xl),
                border: _isFocused ? Border.all(color: scheme.primary) : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: AppBreakpoints.posterAspect,
                    child: Hero(
                      tag: 'poster_${widget.anime.id}_library',
                      flightShuttleBuilder: AnimePosterFlightShuttle.builder(
                        cover: widget.anime.coverUrl,
                        title: widget.anime.title,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          AnimeArtwork(
                            cover: widget.anime.coverUrl,
                            title: widget.anime.title,
                            radius: 0,
                          ),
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
                                  colors: [
                                    tokens.scrim(0.75),
                                    Colors.transparent,
                                  ],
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
                                      if (widget.anime.episodePaths.isNotEmpty)
                                        Center(
                                          child: IconButton.filled(
                                            tooltip: context.l10n.detailsContinue(
                                              widget.anime.sortedEpisodes.indexOf(
                                                    widget
                                                            .anime
                                                            .nextEpisodeToPlay ??
                                                        widget
                                                            .anime
                                                            .sortedEpisodes
                                                            .first,
                                                  ) +
                                                  1,
                                            ),
                                            iconSize: 30,
                                            padding: const EdgeInsets.all(16),
                                            onPressed: _play,
                                            icon: const Icon(AppIcons.play),
                                          ),
                                        ),
                                      Positioned(
                                        top: 4,
                                        right: 4,
                                        child: IconButton(
                                          tooltip:
                                              context.l10n.detailsMoreOptions,
                                          style: IconButton.styleFrom(
                                            backgroundColor:
                                                tokens.surfaceOverlay,
                                            foregroundColor: tokens.textPrimary,
                                          ),
                                          icon: const Icon(AppIcons.more),
                                          onPressed: () =>
                                              _showActionsSheet(context),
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
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: tokens.surfaceOverlay,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                border: Border.all(color: tokens.borderFaint),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.xs,
                                  vertical: 3,
                                ),
                                child: Text(
                                  statusLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(color: statusColor),
                                ),
                              ),
                            ),
                          ),
                          if (widget.anime.watchProgress > 0)
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              child: LinearProgressIndicator(
                                value: widget.anime.watchProgress.clamp(0, 1),
                                minHeight: 3,
                                color: progressInk,
                                backgroundColor: tokens.surfaceOverlay,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.s10,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.anime.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: titleStyle,
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          SizedBox(
                            height: infoHeight,
                            child: Semantics(
                              label: context.l10n.detailsWatched(
                                widget.anime.episodePaths.length,
                                watched,
                              ),
                              excludeSemantics: true,
                              child: Row(
                                children: [
                                  Icon(
                                    AppIcons.checkCircle,
                                    size: 14,
                                    color: tokens.textMuted,
                                  ),
                                  const SizedBox(width: AppSpacing.xxs),
                                  Expanded(
                                    child: Text(
                                      widget.anime.progressFraction,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: infoStyle,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _confirmDelete(
    BuildContext context,
    WidgetRef ref, {
    Color? artworkColor,
    String? artworkSource,
  }) {
    showDialog(
      context: context,
      builder: (_) => ArtworkThemeScope(
        artworkColor: artworkColor,
        artworkSource: artworkSource,
        builder: (dialogContext) {
          final tokens = dialogContext.appTheme;
          final l10n = dialogContext.l10n;
          return AlertDialog(
            backgroundColor: tokens.containerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.xl),
            ),
            title: Text(
              l10n.detailsRemoveConfirmTitle(widget.anime.title),
              style: TextStyle(color: tokens.textPrimary),
            ),
            content: Text(
              l10n.detailsRemoveConfirmBody,
              style: TextStyle(color: tokens.textSecondary),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  l10n.dialogCancel,
                  style: TextStyle(color: tokens.textMuted),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: tokens.destructive,
                ),
                onPressed: () {
                  ref.read(animeRepoProvider).deleteAnime(widget.anime.id);
                  Navigator.pop(dialogContext);
                },
                child: Text(
                  l10n.dialogDelete,
                  style: TextStyle(color: tokens.textPrimary),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showEditDialog(
    BuildContext context,
    WidgetRef ref, {
    Color? artworkColor,
    String? artworkSource,
  }) {
    final titleController = TextEditingController(text: widget.anime.title);
    final coverController = TextEditingController(
      text: widget.anime.coverUrl ?? '',
    );

    showDialog(
      context: context,
      builder: (_) => ArtworkThemeScope(
        artworkColor: artworkColor,
        artworkSource: artworkSource,
        builder: (dialogContext) {
          final tokens = dialogContext.appTheme;
          final l10n = dialogContext.l10n;
          final primary = Theme.of(dialogContext).colorScheme.primary;
          final onPrimary = Theme.of(dialogContext).colorScheme.onPrimary;
          return AlertDialog(
            backgroundColor: tokens.containerHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.xl),
            ),
            title: Text(
              l10n.dialogEdit,
              style: TextStyle(color: tokens.textPrimary),
            ),
            content: Column(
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
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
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
                onPressed: () async {
                  try {
                    await ref
                        .read(animeRepoProvider)
                        .editAnimeDetails(
                          widget.anime,
                          titleController.text,
                          coverController.text.isNotEmpty
                              ? coverController.text
                              : '',
                        );
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                  } catch (_) {
                    if (dialogContext.mounted) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        SnackBar(content: Text(l10n.commonSaveFailed)),
                      );
                    }
                  }
                },
                child: Text(
                  l10n.dialogSave,
                  style: TextStyle(color: onPrimary),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _syncWithApi(BuildContext context, WidgetRef ref) async {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l10n.detailsSyncingMetadata(widget.anime.title)),
      ),
    );
    final shikimori = ShikimoriService();
    final meta = await shikimori.fetchAnimeDetails(widget.anime.title);

    if (meta != null) {
      await ref
          .read(animeRepoProvider)
          .updateMetadata(
            widget.anime.id,
            coverUrl: meta['coverUrl'],
            description: meta['description'],
            shikimoriId: int.tryParse(meta['shikimoriId'] ?? ''),
          );

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.detailsMetadataUpdated),
            backgroundColor: context.appTheme.success,
          ),
        );
      }
    } else {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.detailsShikimoriNoData),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }
}
