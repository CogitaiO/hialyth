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
import '../../../widgets/primary_action_button.dart';
import '../../player/player_screen.dart';
import '../anime_metadata_actions.dart';
import '../dialogs/anime_dialogs.dart';

class LeftControlPanel extends ConsumerWidget {
  final Anime anime;
  final String heroTag;
  final bool showPoster;

  const LeftControlPanel({
    super.key,
    required this.anime,
    required this.heroTag,
    this.showPoster = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = context.appTheme.accent;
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
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1);
            if (constraints.maxWidth < 260 || textScale > 1.3) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StatusMenu(anime: anime),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    children: [
                      Expanded(
                        child: _HoverButton(
                          icon: AppIcons.collectionAdd,
                          tooltip: context.l10n.detailsCollection,
                          onTap: () => AnimeDialogs.showCollectionDialog(
                            context,
                            ref,
                            anime,
                            accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(child: _MoreMenu(anime: anime)),
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 2, child: _StatusMenu(anime: anime)),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  flex: 1,
                  child: _HoverButton(
                    icon: AppIcons.collectionAdd,
                    tooltip: context.l10n.detailsCollection,
                    onTap: () => AnimeDialogs.showCollectionDialog(
                      context,
                      ref,
                      anime,
                      accent,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(flex: 1, child: _MoreMenu(anime: anime)),
              ],
            );
          },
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
}

class _StatusMenu extends ConsumerWidget {
  final Anime anime;
  const _StatusMenu({required this.anime});

  String _label(BuildContext context, AnimeStatus status) => switch (status) {
    AnimeStatus.planned => context.l10n.statusPlanned,
    AnimeStatus.watching => context.l10n.statusWatching,
    AnimeStatus.completed => context.l10n.statusCompleted,
    AnimeStatus.dropped => context.l10n.statusDropped,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final ink = tokens.accentInk;
    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStateProperty.all(tokens.menuSurface),
        shape: WidgetStateProperty.all(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.lg),
          ),
        ),
      ),
      menuChildren: [
        for (final status in AnimeStatus.values)
          MenuItemButton(
            leadingIcon: status == anime.status
                ? Icon(AppIcons.checkCircle, color: ink, size: 18)
                : const SizedBox.square(dimension: 18),
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) =>
                    states.contains(WidgetState.hovered) ||
                        states.contains(WidgetState.focused) ||
                        states.contains(WidgetState.pressed)
                    ? tokens.quietSelectionSurface
                    : Colors.transparent,
              ),
            ),
            onPressed: () async {
              OperationOutcome<bool> outcome;
              try {
                outcome = await ref
                    .read(animeRepoProvider)
                    .updateStatus(anime.id, status);
              } catch (error, stack) {
                outcome = OperationFailure(
                  OperationAttempt('mutation'),
                  'updateStatus',
                  error,
                  stack,
                );
              }
              if (context.mounted && outcome is OperationFailure) {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  SnackBar(content: Text(context.l10n.commonOperationFailed)),
                );
              }
            },
            child: Text(
              _label(context, status),
              style: TextStyle(
                color: status == anime.status ? ink : tokens.textPrimary,
              ),
            ),
          ),
      ],
      builder: (context, controller, child) {
        return Material(
          color: tokens.detailsChipSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.lg),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: AnimatedSwitcher(
                      layoutBuilder: (current, previous) => Stack(
                        alignment: Alignment.centerLeft,
                        children: [...previous, ?current],
                      ),
                      duration: AppMotion.resolveDuration(
                        context,
                        AppMotion.medium,
                      ),
                      switchInCurve: AppMotion.enter,
                      child: Text(
                        key: ValueKey(anime.status),
                        _label(context, anime.status),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: controller.isOpen ? .5 : 0,
                    duration: AppMotion.resolveDuration(
                      context,
                      AppMotion.medium,
                    ),
                    curve: AppMotion.enter,
                    child: Icon(AppIcons.dropdown, color: tokens.textMuted),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MoreMenu extends ConsumerWidget {
  final Anime anime;
  const _MoreMenu({required this.anime});

  PopupMenuItem<String> _menuItem(
    AppThemeExtension tokens,
    String value,
    IconData icon,
    String label, {
    Key? key,
  }) {
    return PopupMenuItem(
      key: key,
      value: value,
      child: Row(
        children: [
          Icon(icon, color: tokens.textSecondary, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(label, style: TextStyle(color: tokens.textPrimary)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final platform = Theme.of(context).platform;
    final canOpenFolder = OSUtils.canOpenFolder(
      anime.folderPath,
      platform: platform,
    );
    return PopupMenuButton<String>(
      popUpAnimationStyle: AppMotion.popup(context),
      color: tokens.menuSurface,
      tooltip: context.l10n.detailsMoreOptions,
      offset: const Offset(0, 50),
      itemBuilder: (context) => [
        _menuItem(
          tokens,
          'stats',
          AppIcons.stats,
          context.l10n.detailsStatistics,
        ),
        _menuItem(
          tokens,
          'mark_all',
          AppIcons.doneAll,
          context.l10n.detailsMarkAllWatched,
        ),
        if (canOpenFolder)
          _menuItem(
            tokens,
            'folder',
            AppIcons.folderOpen,
            context.l10n.detailsOpenFolderInManager,
          ),
        const PopupMenuDivider(),
        _menuItem(
          tokens,
          'edit',
          AppIcons.edit,
          context.l10n.detailsEditPoster,
        ),
        _menuItem(
          tokens,
          'metadata',
          AppIcons.info,
          context.l10n.detailsMetadata,
          key: const ValueKey('anime-metadata-action'),
        ),
      ],
      onSelected: (value) async {
        switch (value) {
          case 'metadata':
            await openAnimeMetadataOptions(context, ref, anime);
          case 'folder':
            if (canOpenFolder) {
              final opened = await AnimeDialogs.openFolderInOs(
                anime.folderPath,
                platform: platform,
              );
              if (!opened && context.mounted) {
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                  SnackBar(content: Text(context.l10n.detailsOpenFolderFailed)),
                );
              }
            }
          case 'edit':
            AnimeDialogs.showEditDialog(context, ref, anime, tokens.accent);
          case 'stats':
            AnimeDialogs.showAnimeStatsDialog(context, anime, tokens.accent);
          case 'mark_all':
            OperationOutcome<bool> outcome;
            try {
              outcome = await ref
                  .read(animeRepoProvider)
                  .markAllEpisodesWatched(anime.id);
            } catch (error, stack) {
              outcome = OperationFailure(
                OperationAttempt('mutation'),
                'markAllWatched',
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
      },
      child: _HoverButton(
        icon: AppIcons.more,
        tooltip: context.l10n.detailsOptions,
      ),
    );
  }
}

class _HoverButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _HoverButton({required this.icon, required this.tooltip, this.onTap});

  @override
  State<_HoverButton> createState() => _HoverButtonState();
}

class _HoverButtonState extends State<_HoverButton> {
  bool isHovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return MouseRegion(
      onEnter: (_) => setState(() => isHovered = true),
      onExit: (_) => setState(() => isHovered = false),
      cursor: SystemMouseCursors.click,
      child: Tooltip(
        message: widget.tooltip,
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              const Duration(milliseconds: 200),
            ),
            height: AppSpacing.s48,
            decoration: BoxDecoration(
              color: isHovered
                  ? tokens.quietSelectionSurface
                  : tokens.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadii.lg),
            ),
            child: Icon(widget.icon, color: tokens.accentInk, size: 24),
          ),
        ),
      ),
    );
  }
}
