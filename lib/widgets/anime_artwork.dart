import 'package:material_ui/material_ui.dart';

import '../core/artwork_source.dart';
import '../theme/app_theme_extension.dart';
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

/// Poster rendered while a [Hero] flies between the library card and details.
///
/// The library card clips its in-place poster through the parent container, so
/// the flight overlay must supply its own rounded clip; otherwise the poster
/// flashes square corners when returning from details.
class AnimePosterFlightShuttle extends StatelessWidget {
  const AnimePosterFlightShuttle({super.key, this.cover, this.title});

  final String? cover;
  final String? title;

  static HeroFlightShuttleBuilder builder({
    required String? cover,
    required String? title,
  }) {
    return (
      flightContext,
      animation,
      flightDirection,
      fromHeroContext,
      toHeroContext,
    ) => AnimePosterFlightShuttle(cover: cover, title: title);
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      key: const ValueKey('anime-poster-flight-shuttle'),
      borderRadius: BorderRadius.circular(AppRadii.xl),
      child: AnimeArtwork(cover: cover, title: title, radius: 0),
    );
  }
}
