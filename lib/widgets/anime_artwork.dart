import 'package:material_ui/material_ui.dart';

import '../core/artwork_source.dart';
import 'artwork_monogram.dart';
import 'cover_image.dart';

class AnimeArtwork extends StatelessWidget {
  const AnimeArtwork({super.key, this.cover, this.title, this.radius = 12});

  final String? cover;

  /// Used by the fallback so a missing poster still has a recognisable,
  /// stable identity instead of a generic broken-image box.
  final String? title;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final placeholder = ArtworkMonogram(title: title);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: cover == null || cover!.isEmpty
          ? placeholder
          : CoverImage(source: artworkSource(cover!), placeholder: placeholder),
    );
  }
}
