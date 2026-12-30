import 'dart:async';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:palette_generator/palette_generator.dart';

import '../core/artwork_source.dart';
import '../domain/anime.dart';
import 'repositories_provider.dart';

typedef AnimeColorTarget = ({int id, String? coverUrl, int? ambientColorValue});

AnimeColorTarget animeColorTarget(Anime anime) => (
  id: anime.id,
  coverUrl: anime.coverUrl,
  ambientColorValue: anime.ambientColorValue,
);

final animeColorProvider = FutureProvider.autoDispose
    .family<Color?, AnimeColorTarget>((ref, target) async {
      final cover = target.coverUrl;
      if (cover == null || cover.isEmpty) return null;
      final cached = target.ambientColorValue;
      if (cached != null) return cached == 0 ? null : Color(cached);

      final int? argb;
      try {
        argb = await _extractArtworkColor(ref, artworkSource(cover));
      } catch (_) {
        return null;
      }

      if (ref.mounted) {
        try {
          await ref
              .read(animeRepoProvider)
              .updateAmbientColor(target.id, cover, argb ?? 0);
        } catch (_) {
          // A failed cache write needn't suppress the color already extracted.
        }
      }
      return argb == null ? null : Color(argb);
    });

/// Extracts a one-off accent color for any artwork source (file, asset or URL)
/// without persisting it. Used for cover-derived backdrops such as Manga
/// Details where the model has no cached ambient field.
final artworkColorProvider = FutureProvider.autoDispose.family<Color?, String>((
  ref,
  source,
) async {
  if (source.trim().isEmpty) return null;
  try {
    final image = artworkSource(source);
    final argb = await _extractArtworkColor(ref, image);
    final color = argb == null ? null : Color(argb);
    if (ref.mounted) _artworkColorCache[source] = (image, color);
    return color;
  } catch (_) {
    return null;
  }
});

final _artworkColorCache = <String, (ImageProvider, Color?)>{};

bool hasCachedArtworkColor(String source) {
  final cached = _artworkColorCache[source];
  if (cached == null) return false;
  return cached.$1 is! RevisionFileImage || cached.$1 == artworkSource(source);
}

Color? cachedArtworkColor(String source) => _artworkColorCache[source]?.$2;

Future<int?> _extractArtworkColor(Ref ref, ImageProvider image) async {
  final stream = ResizeImage(
    image,
    width: 48,
    height: 72,
    policy: ResizeImagePolicy.fit,
  ).resolve(ImageConfiguration.empty);
  final ready = Completer<ImageInfo?>();
  final listener = ImageStreamListener(
    (info, _) {
      if (ready.isCompleted) {
        info.dispose();
      } else {
        ready.complete(info);
      }
    },
    onError: (error, stack) {
      if (!ready.isCompleted) ready.completeError(error, stack);
    },
  );
  stream.addListener(listener);
  // Release this consumer without cancelling a download shared with a poster.
  final timeout = Timer(const Duration(seconds: 15), () {
    if (!ready.isCompleted) {
      ready.completeError(
        TimeoutException('Artwork palette extraction timed out'),
        StackTrace.current,
      );
    }
  });
  ref.onDispose(() {
    timeout.cancel();
    if (!ready.isCompleted) ready.complete(null);
  });
  final ImageInfo? info;
  try {
    info = await ready.future;
  } finally {
    timeout.cancel();
    stream.removeListener(listener);
  }
  if (info == null) return null;
  final EncodedImage sample;
  try {
    if (!ref.mounted) return null;
    final pixels = await info.image.toByteData(
      format: ImageByteFormat.rawStraightRgba,
    );
    if (pixels == null || !ref.mounted) return null;
    sample = EncodedImage(
      pixels,
      width: info.image.width,
      height: info.image.height,
    );
  } finally {
    info.dispose();
  }
  return compute(_quantizeArtwork, sample, debugLabel: 'artwork palette');
}

Future<int?> _quantizeArtwork(EncodedImage sample) async {
  final palette = await PaletteGenerator.fromByteData(
    sample,
    maximumColorCount: 10,
  );
  for (final candidate in [
    palette.vibrantColor,
    palette.dominantColor,
    palette.darkVibrantColor,
    palette.lightVibrantColor,
  ]) {
    final color = candidate?.color;
    if (color == null) continue;
    // Leave white, near-black, and neutral gray artwork untinted.
    if (HSLColor.fromColor(color).saturation >= 0.16) {
      return color.toARGB32();
    }
  }
  return null;
}
