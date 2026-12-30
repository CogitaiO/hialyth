import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/anime.dart';
import '../../core/localization/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import '../../utils/media_label_formatter.dart';
import '../../widgets/anime_artwork.dart';
import '../../widgets/library_card.dart';
import '../../widgets/media_card.dart';
import '../anime_details/anime_details_screen.dart';
import '../player/player_screen.dart';

void _details(BuildContext context, Anime anime) => Navigator.push(
  context,
  AppMotion.pageRoute(
    context,
    builder: (_) => AnimeDetailsScreen(
      animeId: anime.id,
      heroTag: 'library_list_${anime.id}',
    ),
  ),
);

class ContinueWatchingSection extends StatelessWidget {
  const ContinueWatchingSection({super.key, required this.anime});
  final List<Anime> anime;
  @override
  Widget build(BuildContext context) => ResumeSection(
    title: context.l10n.libraryContinueWatching,
    count: anime.length,
    itemBuilder: (_, index) => ContinueWatchingCard(anime: anime[index]),
  );
}

class ResumeSection extends StatelessWidget {
  const ResumeSection({
    super.key,
    required this.title,
    required this.count,
    required this.itemBuilder,
  });
  final String title;
  final int count;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final cardHeight = (68.0 + 84.0 * textScale).clamp(152.0, 268.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final phone = width < 600;
        final inset = phone ? 16.0 : 24.0;
        final cardWidth = phone
            ? (count == 1
                  ? width - inset * 2
                  : (width * .80).clamp(240.0, 340.0))
            : ((width - 72) / 3).clamp(280.0, 360.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 8, inset, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  Text(
                    '$count',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
              ),
            ),
            SizedBox(
              height: cardHeight,
              child: ListView.separated(
                padding: EdgeInsets.symmetric(horizontal: inset),
                scrollDirection: Axis.horizontal,
                itemCount: count,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, index) => SizedBox(
                  width: cardWidth,
                  child: itemBuilder(context, index),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class ContinueWatchingCard extends StatelessWidget {
  const ContinueWatchingCard({super.key, required this.anime});
  final Anime anime;
  @override
  Widget build(BuildContext context) {
    final next = anime.nextEpisodeToPlay;
    final episodeNumber = next == null
        ? 0
        : anime.sortedEpisodes.indexOf(next) + 1;
    final savedSeconds = next == null ? 0 : anime.savedSecondsFor(next);
    final episodeLabel = episodeNumber == 0
        ? ''
        : context.l10n.libraryResumePoint(
            episodeNumber,
            MediaLabelFormatter.playbackTime(savedSeconds),
          );
    final watched = anime.episodePaths
        .toSet()
        .intersection(anime.watchedEpisodes.toSet())
        .length;
    final progress = anime.watchProgress.clamp(0.0, 1.0);
    return ResumeCard(
      title: anime.title,
      cover: AnimeArtwork(cover: anime.coverUrl, title: anime.title, radius: 0),
      summary: context.l10n.detailsWatched(anime.episodePaths.length, watched),
      progress: progress,
      label: episodeLabel,
      tooltip: context.l10n.detailsContinue(episodeNumber),
      ambient: anime.ambientColorValue,
      icon: AppIcons.play,
      onTap: () => _details(context, anime),
      onResume: next == null
          ? null
          : () => Navigator.push(
              context,
              AppMotion.pageRoute(
                context,
                builder: (_) =>
                    PlayerScreen(animeId: anime.id, videoPath: next),
              ),
            ),
    );
  }
}

class ResumeCard extends StatelessWidget {
  const ResumeCard({
    super.key,
    required this.title,
    required this.cover,
    required this.summary,
    required this.progress,
    required this.label,
    required this.tooltip,
    this.ambient,
    required this.icon,
    required this.onTap,
    required this.onResume,
  });
  final String title, summary, label, tooltip;
  final Widget cover;
  final double progress;
  final int? ambient;
  final IconData icon;
  final VoidCallback onTap;
  final VoidCallback? onResume;
  @override
  Widget build(BuildContext context) {
    final colors = context.appTheme;
    final theme = Theme.of(context);

    final accent = ambient == null ? colors.accent : Color(ambient!);
    final ink = colors.accentInkFor(accent);
    final printColor = ambient == null
        ? colors.cardSurface
        : colors.artworkWash(accent, colors.cardSurface, strength: .22);
    return Material(
      color: colors.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.xl),
      ),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [printColor, colors.cardSurface],
            stops: const [.28, 1],
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: MediaQuery.textScalerOf(context).scale(1) > 1.5
                    ? 76
                    : 98,
                child: cover,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s14,
                    vertical: AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 3,
                          color: ink,
                          backgroundColor: colors.borderSubtle,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.s10),
                      SizedBox(
                        height:
                            MediaQuery.textScalerOf(context).scale(1.0) > 1.2
                            ? null
                            : 36,
                        child: Tooltip(
                          message: tooltip,
                          child: FilledButton.icon(
                            onPressed: onResume,
                            icon: Icon(icon, size: 16),
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(label, maxLines: 1),
                            ),
                            style: FilledButton.styleFrom(
                              minimumSize: Size.zero,
                              backgroundColor: ink,
                              foregroundColor: colors.onAccentFor(ink),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.s14,
                              ),
                              shape: const StadiumBorder(),
                              textStyle: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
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
    );
  }
}

class AnimeListTile extends ConsumerWidget {
  const AnimeListTile({super.key, required this.anime});
  final Anime anime;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.appTheme;
    final progress = anime.watchProgress.clamp(0.0, 1.0);
    final swatch = anime.ambientColorValue;
    final progressInk = colors.accentInkFor(
      swatch == null ? colors.accent : Color(swatch),
    );
    final (status, statusColor) = switch (anime.status) {
      AnimeStatus.planned => (context.l10n.statusPlanned, colors.statusPlanned),
      AnimeStatus.watching => (
        context.l10n.statusWatching,
        colors.statusWatching,
      ),
      AnimeStatus.completed => (
        context.l10n.statusCompleted,
        colors.statusCompleted,
      ),
      AnimeStatus.dropped => (context.l10n.statusDropped, colors.statusDropped),
    };
    return MediaListTile(
      title: anime.title,
      cover: AnimeArtwork(
        cover: anime.coverUrl,
        title: anime.title,
        radius: 10,
      ),
      status: status,
      statusColor: statusColor,
      info: anime.progressFraction,
      progress: progress,
      progressInk: progressInk,
      percentage: anime.progressPercentage,
      onTap: () => _details(context, anime),
      onLongPress: () => showAnimeActionsSheet(context, ref, anime),
    );
  }
}

class MediaListTile extends StatelessWidget {
  const MediaListTile({
    super.key,
    this.cardKey,
    this.progressKey,
    required this.title,
    required this.cover,
    required this.status,
    required this.statusColor,
    required this.info,
    required this.progress,
    required this.progressInk,
    required this.percentage,
    required this.onTap,
    required this.onLongPress,
    this.badge,
  });
  final Key? cardKey, progressKey;
  final String title, status, info, percentage;
  final Color statusColor, progressInk;
  final double progress;
  final Widget cover;
  final Widget? badge;
  final VoidCallback onTap, onLongPress;
  @override
  Widget build(BuildContext context) {
    final colors = context.appTheme;
    final compact =
        MediaQuery.sizeOf(context).width < 400 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final trailing =
        badge ??
        (progress > 0
            ? Text(
                percentage,
                style: Theme.of(context).textTheme.labelMedium!
                    .copyWith(color: colors.textMuted),
              )
            : null);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: LibraryListCard(
        cardKey: cardKey,
        onTap: onTap,
        onLongPress: onLongPress,
        backgroundColor: colors.container,
        hoverBackgroundColor: colors.containerHigh,
        borderRadius: AppRadii.xl,
        contentPadding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
        cover: cover,
        coverWidth: 54,
        coverHeight: 76,
        coverRadius: 0,
        coverGap: 12,
        title: title,
        titleMaxLines: 1,
        titleSubtitleGap: 5,
        subtitle: Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: statusColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                status == info ? status : '$status · $info',
                key: progressKey,
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: colors.textMuted),
              ),
            ),
          ],
        ),
        belowSubtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (compact && trailing != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: trailing,
              ),
            if (progress > 0)
              Padding(
                padding: const EdgeInsets.only(top: 9),
                child: LibraryCardProgress(
                  value: progress,
                  color: progressInk,
                  borderRadius: AppRadii.pill,
                ),
              ),
          ],
        ),
        trailingInsideTapTarget: true,
        trailing: compact || trailing == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: AppSpacing.sm),
                child: trailing,
              ),
      ),
    );
  }
}

class LibraryGrid extends StatelessWidget {
  const LibraryGrid({
    super.key,
    required this.count,
    required this.itemBuilder,
  });
  final int count;
  final IndexedWidgetBuilder itemBuilder;
  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final cross = constraints.crossAxisExtent;
      final columns = libraryGridColumns(cross);
      const inset = AppSpacing.md;
      const gap = AppSpacing.xs;
      final cardWidth = (cross - inset * 2 - gap * (columns - 1)) / columns;
      final coverHeight = cardWidth * 1.5;
      final extent = coverHeight + animeCardTextBlockHeight(context);
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          inset,
          AppSpacing.xs,
          inset,
          AppSpacing.lg,
        ),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: AppSpacing.sm,
            mainAxisExtent: extent,
          ),
          itemCount: count,
          itemBuilder: itemBuilder,
        ),
      );
    },
  );
}
