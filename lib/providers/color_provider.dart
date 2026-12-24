import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:palette_generator/palette_generator.dart';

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

      var disposed = false;
      ref.onDispose(() => disposed = true);
      final ImageProvider provider = cover.startsWith('http')
          ? CachedNetworkImageProvider(cover)
          : cover.startsWith('asset:')
          ? AssetImage(cover.substring('asset:'.length))
          : FileImage(File(cover));

      final int? argb;
      try {
        argb = await _extractArtworkColor(provider);
      } catch (_) {
        return null;
      }

      if (!disposed) {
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

Future<int?> _extractArtworkColor(ImageProvider image) async {
  final stream = ResizeImage(
    image,
    width: 48,
    height: 72,
    policy: ResizeImagePolicy.fit,
  ).resolve(ImageConfiguration.empty);
  final ready = Completer<ImageInfo>();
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
  final ImageInfo info;
  try {
    info = await ready.future.timeout(const Duration(seconds: 15));
  } finally {
    stream.removeListener(listener);
  }
  final EncodedImage sample;
  try {
    final pixels = await info.image.toByteData(
      format: ImageByteFormat.rawStraightRgba,
    );
    if (pixels == null) return null;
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
