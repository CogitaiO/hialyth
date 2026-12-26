import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/player_tokens.dart';
import '../../../widgets/anime_artwork.dart';

/// Resolved player identity shown by the desktop and mobile chrome.
class PlayerMediaInfo {
  const PlayerMediaInfo({required this.title, this.episodeLabel, this.artwork});

  final String title;
  final String? episodeLabel;
  final String? artwork;

  /// Keeps episode context out of the series title string.
  static PlayerMediaInfo resolve({
    required String? animeTitle,
    required String fileName,
    required int episodeIndex,
    required String Function(int episode) localizeEpisodeNumber,
    String? artwork,
  }) {
    final title = animeTitle != null && animeTitle.trim().isNotEmpty
        ? animeTitle
        : fileName;
    return PlayerMediaInfo(
      title: title,
      episodeLabel: episodeIndex > 0
          ? localizeEpisodeNumber(episodeIndex)
          : null,
      artwork: artwork,
    );
  }
}

/// Editorial identity block: poster tile, accent episode overline and title.
class PlayerIdentity extends StatelessWidget {
  const PlayerIdentity({
    super.key,
    required this.info,
    this.compact = false,
    this.showArtwork = true,
  });

  final PlayerMediaInfo info;
  final bool compact;
  final bool showArtwork;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final accent = Theme.of(context).colorScheme.primary;
    final posterSize = compact
        ? PlayerTokens.artworkMobile
        : PlayerTokens.artworkDesktop;
    final showPoster = showArtwork;
    final titleStyle = compact
        ? AppTypography.title.copyWith(color: tokens.textPrimary)
        : AppTypography.titleLarge.copyWith(color: tokens.textPrimary);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (showPoster) ...[
          SizedBox(
            width: posterSize.width,
            height: posterSize.height,
            child: AnimeArtwork(
              cover: info.artwork,
              title: info.title,
              radius: compact ? 6 : 8,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (info.episodeLabel != null)
                Text(
                  info.episodeLabel!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label.copyWith(color: accent),
                ),
              Text(
                info.title,
                maxLines: compact ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: titleStyle,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
