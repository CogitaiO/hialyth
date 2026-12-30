import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../domain/anime.dart';
import '../../domain/manga.dart';
import '../../domain/media_details.dart';
import '../../theme/app_motion.dart';
import '../../widgets/anime_artwork.dart';
import '../../widgets/manga_cover.dart';
import '../anime_details/anime_details_screen.dart';
import '../manga/manga_details_screen.dart';

/// Keep equal numeric IDs from the two databases distinct in a mixed list.
class CollectionTitle extends StatelessWidget {
  CollectionTitle.anime(Anime anime, {super.key})
    : item = MediaDetails.anime(anime),
      artwork = AnimeArtwork(cover: anime.coverUrl, title: anime.title);

  CollectionTitle.manga(Manga manga, {super.key})
    : item = MediaDetails.manga(manga),
      artwork = MangaCover(manga: manga);

  final MediaDetails item;
  final Widget artwork;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: SizedBox(width: 38, height: 54, child: artwork),
    title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      item.isManga
          ? context.l10n.libraryMediaManga
          : context.l10n.libraryMediaAnime,
    ),
    onTap: () => Navigator.of(context).push(
      AppMotion.pageRoute(
        context,
        builder: (_) => item.isManga
            ? MangaDetailsScreen(mangaId: item.id)
            : AnimeDetailsScreen(
                animeId: item.id,
                heroTag: 'collection-anime-${item.id}',
              ),
      ),
    ),
  );
}
