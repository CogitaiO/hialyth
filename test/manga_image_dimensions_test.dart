import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_image_dimensions.dart';

import 'manga_test_support.dart';

void main() {
  test('parses PNG dimensions and existing 1x1 fixture', () {
    final png = Uint8List.fromList([
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52,
      0, 0, 0x03, 0x20, // 800
      0, 0, 0x04, 0xB0, // 1200
    ]);
    final dimensions = MangaImageDimensions.parse(png)!;
    expect(dimensions.width, 800);
    expect(dimensions.height, 1200);
    expect(dimensions.aspectRatio, closeTo(800 / 1200, 0.0001));

    final fixture = MangaImageDimensions.parse(testPngBytes)!;
    expect(fixture.width, 1);
    expect(fixture.height, 1);
  });

  test('parses GIF, BMP and WebP headers', () {
    final gif = Uint8List.fromList([
      0x47, 0x49, 0x46, 0x38, 0x39, 0x61,
      0x20, 0x03, // 800
      0xFF, 0x01, // 511
    ]);
    final gifDims = MangaImageDimensions.parse(gif)!;
    expect(gifDims.width, 800);
    expect(gifDims.height, 511);

    final bmp = Uint8List(54);
    bmp[0] = 0x42;
    bmp[1] = 0x4D;
    bmp[14] = 40; // BITMAPINFOHEADER
    bmp[18] = 0x40; // 64 width
    bmp[19] = 0x08; // 0x840 = 2112
    bmp[22] = 0x2C; // 300
    bmp[23] = 0x01;
    final bmpDims = MangaImageDimensions.parse(bmp)!;
    expect(bmpDims.width, 0x840);
    expect(bmpDims.height, 300);

    final lossyWebp = Uint8List(40);
    lossyWebp.setAll(0, 'RIFF'.codeUnits);
    lossyWebp.setAll(8, 'WEBP'.codeUnits);
    lossyWebp.setAll(12, 'VP8 '.codeUnits);
    lossyWebp[23] = 0x9D;
    lossyWebp[24] = 0x01;
    lossyWebp[25] = 0x2A;
    lossyWebp[26] = 0x40;
    lossyWebp[27] = 0x06; // 1600
    lossyWebp[28] = 0x70;
    lossyWebp[29] = 0x04; // 1136
    final webpDims = MangaImageDimensions.parse(lossyWebp)!;
    expect(webpDims.width, 1600);
    expect(webpDims.height, 1136);

    final vp8xWebp = Uint8List(40);
    vp8xWebp.setAll(0, 'RIFF'.codeUnits);
    vp8xWebp.setAll(8, 'WEBP'.codeUnits);
    vp8xWebp.setAll(12, 'VP8X'.codeUnits);
    vp8xWebp[24] = 0xCF; // width-1 = 0x0007CF -> 2000
    vp8xWebp[25] = 0x07;
    vp8xWebp[26] = 0x00;
    vp8xWebp[27] = 0xB8; // height-1 = 0x000BB8 -> 3001
    vp8xWebp[28] = 0x0B;
    vp8xWebp[29] = 0x00;
    final extended = MangaImageDimensions.parse(vp8xWebp)!;
    expect(extended.width, 0x07CF + 1);
    expect(extended.height, 0x000BB8 + 1);
  });

  test('parses JPEG SOF and honours EXIF orientation', () {
    List<int> jpegWithOrientation(int orientation) {
      final out = <int>[0xFF, 0xD8];
      // APP1 Exif with tiny little-endian TIFF IFD0 containing orientation.
      final exif = <int>[
        0x45,
        0x78,
        0x69,
        0x66,
        0x00,
        0x00,
        0x49,
        0x49,
        0x2A,
        0x00,
        0x08,
        0x00,
        0x00,
        0x00,
        0x01,
        0x00,
        0x12,
        0x01,
        0x03,
        0x00,
        0x01,
        0x00,
        0x00,
        0x00,
        orientation,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
      ];
      out.addAll([0xFF, 0xE1]);
      final length = exif.length + 2;
      out.addAll([(length >> 8) & 0xFF, length & 0xFF]);
      out.addAll(exif);
      out.addAll([
        0xFF, 0xC0, 0x00, 0x11, 0x08,
        0x00, 0xC8, // 200 height
        0x00, 0x64, // 100 width
        0x03, 0x01, 0x11, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01,
      ]);
      return out;
    }

    final normal = MangaImageDimensions.parse(
      Uint8List.fromList(jpegWithOrientation(1)),
    )!;
    expect(normal.width, 100);
    expect(normal.height, 200);
    expect(normal.aspectRatio, closeTo(0.5, 0.0001));

    final rotated = MangaImageDimensions.parse(
      Uint8List.fromList(jpegWithOrientation(6)),
    )!;
    expect(rotated.width, 200);
    expect(rotated.height, 100);
    expect(rotated.aspectRatio, closeTo(2, 0.0001));

    expect(MangaImageDimensions.parse(Uint8List.fromList([1, 2, 3])), isNull);
  });
}
