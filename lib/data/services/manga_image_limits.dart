import 'dart:io';
import 'dart:typed_data';

import 'manga_image_dimensions.dart';

// Limit individual reads independently of cache retention: a copy may still
// be live in the platform channel, decompressor or image codec.
const maxMangaImageBytes = 16 * 1024 * 1024;
const maxMangaCoverBytes = 8 * 1024 * 1024;

enum MangaImageFailure { empty, malformed, tooLarge }

class MangaImageException implements Exception {
  const MangaImageException(this.reason, {this.cause});
  final MangaImageFailure reason;
  final Object? cause;
}

bool safeMangaDimensions(MangaImageDimensions size) =>
    size.width <= 32768 &&
    size.height <= 32768 &&
    size.width * size.height <= 32 * 1024 * 1024;

MangaImageDimensions checkMangaImage(Uint8List bytes) {
  if (bytes.isEmpty) throw const MangaImageException(MangaImageFailure.empty);
  if (bytes.length > maxMangaImageBytes) {
    throw const MangaImageException(MangaImageFailure.tooLarge);
  }
  final size = MangaImageDimensions.parse(bytes);
  if (size == null) {
    throw const MangaImageException(MangaImageFailure.malformed);
  }
  if (!safeMangaDimensions(size)) {
    throw const MangaImageException(MangaImageFailure.tooLarge);
  }
  return size;
}

Future<Uint8List> readMangaFile(File file) async {
  if (await file.length() > maxMangaImageBytes) {
    throw const MangaImageException(MangaImageFailure.tooLarge);
  }
  return readMangaStream(file.openRead(), maxMangaImageBytes);
}

Future<Uint8List> readMangaStream(Stream<List<int>> stream, int limit) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    if (chunk.length > limit - bytes.length) {
      throw const MangaImageException(MangaImageFailure.tooLarge);
    }
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}
