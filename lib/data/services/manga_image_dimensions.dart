import 'dart:typed_data';

/// Intrinsic pixel dimensions of a manga page, parsed from its image header.
class MangaImageDimensions {
  const MangaImageDimensions(this.width, this.height);

  final int width;
  final int height;

  double get aspectRatio => width / height;

  /// Parses PNG, JPEG, GIF, BMP and WebP headers without decoding pixels.
  /// Returns null for malformed or unsupported images.
  static MangaImageDimensions? parse(Uint8List bytes) {
    if (bytes.length < 10) return null;
    if (_isPng(bytes)) return _parsePng(bytes);
    if (_isJpeg(bytes)) return _parseJpeg(bytes);
    if (_isGif(bytes)) return _parseGif(bytes);
    if (_isBmp(bytes)) return _parseBmp(bytes);
    if (_isWebp(bytes)) return _parseWebp(bytes);
    return null;
  }

  static bool _isPng(Uint8List b) =>
      b.length >= 24 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47 &&
      b[4] == 0x0D &&
      b[5] == 0x0A &&
      b[6] == 0x1A &&
      b[7] == 0x0A;

  static MangaImageDimensions? _parsePng(Uint8List b) {
    final width = _u32be(b, 16);
    final height = _u32be(b, 20);
    if (width <= 0 || height <= 0) return null;
    return MangaImageDimensions(width, height);
  }

  static bool _isGif(Uint8List b) {
    if (b.length < 10) return false;
    final header = String.fromCharCodes(b.sublist(0, 6));
    return header == 'GIF87a' || header == 'GIF89a';
  }

  static MangaImageDimensions? _parseGif(Uint8List b) {
    final width = _u16le(b, 6);
    final height = _u16le(b, 8);
    if (width <= 0 || height <= 0) return null;
    return MangaImageDimensions(width, height);
  }

  static bool _isBmp(Uint8List b) => b[0] == 0x42 && b[1] == 0x4D;

  static MangaImageDimensions? _parseBmp(Uint8List b) {
    if (b.length < 26) return null;
    final dibSize = _u32le(b, 14);
    if (dibSize == 12) {
      if (b.length < 22) return null;
      final width = _u16le(b, 18);
      final height = _u16le(b, 20);
      if (width <= 0 || height <= 0) return null;
      return MangaImageDimensions(width, height);
    }
    if (b.length < 26) return null;
    final width = _i32le(b, 18);
    final height = _i32le(b, 22).abs();
    if (width <= 0 || height <= 0) return null;
    return MangaImageDimensions(width, height);
  }

  static bool _isWebp(Uint8List b) =>
      b.length >= 16 &&
      String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(b.sublist(8, 12)) == 'WEBP';

  static MangaImageDimensions? _parseWebp(Uint8List b) {
    if (b.length < 30) return null;
    final fourcc = String.fromCharCodes(b.sublist(12, 16));
    switch (fourcc) {
      case 'VP8 ':
        if (b.length < 30) return null;
        if (b[23] != 0x9D || b[24] != 0x01 || b[25] != 0x2A) return null;
        final width = _u16le(b, 26) & 0x3FFF;
        final height = _u16le(b, 28) & 0x3FFF;
        if (width <= 0 || height <= 0) return null;
        return MangaImageDimensions(width, height);
      case 'VP8L':
        if (b.length < 25 || b[20] != 0x2F) return null;
        final b0 = b[21];
        final b1 = b[22];
        final b2 = b[23];
        final b3 = b[24];
        final width = 1 + (b0 | ((b1 & 0x3F) << 8));
        final height = 1 + ((b1 >> 6) | (b2 << 2) | ((b3 & 0x0F) << 10));
        return MangaImageDimensions(width, height);
      case 'VP8X':
        if (b.length < 30) return null;
        final width = 1 + (b[24] | (b[25] << 8) | (b[26] << 16));
        final height = 1 + (b[27] | (b[28] << 8) | (b[29] << 16));
        return MangaImageDimensions(width, height);
    }
    return null;
  }

  static bool _isJpeg(Uint8List b) =>
      b.length >= 4 && b[0] == 0xFF && b[1] == 0xD8;

  static MangaImageDimensions? _parseJpeg(Uint8List b) {
    var orientation = 1;
    var i = 2;
    while (i + 1 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      while (i < b.length && b[i] == 0xFF) {
        i++;
      }
      if (i >= b.length) break;
      final marker = b[i++];
      if (marker == 0xD8 || marker == 0xD9 || marker == 0x01) continue;
      if (marker >= 0xD0 && marker <= 0xD7) continue;
      if (marker == 0xDA) break;
      if (i + 1 >= b.length) break;
      final length = _u16be(b, i);
      if (length < 2 || i + length > b.length) break;
      final segmentStart = i + 2;
      final segmentEnd = i + length;
      final isSof =
          (marker >= 0xC0 && marker <= 0xC3) ||
          (marker >= 0xC5 && marker <= 0xC7) ||
          (marker >= 0xC9 && marker <= 0xCB) ||
          (marker >= 0xCD && marker <= 0xCF);
      if (isSof && segmentEnd - segmentStart >= 5) {
        final height = _u16be(b, segmentStart + 1);
        final width = _u16be(b, segmentStart + 3);
        if (width <= 0 || height <= 0) return null;
        if (orientation >= 5 && orientation <= 8) {
          return MangaImageDimensions(height, width);
        }
        return MangaImageDimensions(width, height);
      }
      if (marker == 0xE1 && orientation == 1) {
        final parsed = _jpegExifOrientation(b, segmentStart, segmentEnd);
        if (parsed != null) orientation = parsed;
      }
      i = segmentEnd;
    }
    return null;
  }

  static int? _jpegExifOrientation(Uint8List b, int start, int end) {
    if (end - start < 14) return null;
    if (b[start] != 0x45 ||
        b[start + 1] != 0x78 ||
        b[start + 2] != 0x69 ||
        b[start + 3] != 0x66 ||
        b[start + 4] != 0x00 ||
        b[start + 5] != 0x00) {
      return null;
    }
    final tiff = start + 6;
    final bigEndian = b[tiff] == 0x4D && b[tiff + 1] == 0x4D;
    if (!bigEndian && !(b[tiff] == 0x49 && b[tiff + 1] == 0x49)) {
      return null;
    }
    int u16(int offset) => bigEndian
        ? ((b[offset] << 8) | b[offset + 1])
        : (b[offset] | (b[offset + 1] << 8));
    int u32(int offset) => bigEndian
        ? ((b[offset] << 24) |
              (b[offset + 1] << 16) |
              (b[offset + 2] << 8) |
              b[offset + 3])
        : (b[offset] |
              (b[offset + 1] << 8) |
              (b[offset + 2] << 16) |
              (b[offset + 3] << 24));
    if (tiff + 8 > end) return null;
    final ifdOffset = u32(tiff + 4);
    final ifd = tiff + ifdOffset;
    if (ifd + 2 > end) return null;
    final count = u16(ifd);
    var entry = ifd + 2;
    for (var i = 0; i < count; i++, entry += 12) {
      if (entry + 12 > end) break;
      final tag = u16(entry);
      if (tag == 0x0112) {
        final value = u16(entry + 8);
        if (value >= 1 && value <= 8) return value;
      }
    }
    return null;
  }

  static int _u16be(Uint8List b, int o) => (b[o] << 8) | b[o + 1];
  static int _u16le(Uint8List b, int o) => b[o] | (b[o + 1] << 8);
  static int _u32be(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  static int _u32le(Uint8List b, int o) =>
      b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
  static int _i32le(Uint8List b, int o) {
    final value = _u32le(b, o);
    return value & 0x80000000 == 0 ? value : value - 0x100000000;
  }
}

double? mangaAspectRatioFromBytes(Uint8List bytes) =>
    MangaImageDimensions.parse(bytes)?.aspectRatio;
