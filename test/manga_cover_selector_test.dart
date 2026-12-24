import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_cover_selector.dart';
import 'package:nekaido_pre/domain/manga.dart';

Uint8List _png(int width, int height) {
  int byte(int value, int shift) => (value >> shift) & 0xff;
  return Uint8List.fromList([
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0,
    0,
    0,
    13,
    0x49,
    0x48,
    0x44,
    0x52,
    byte(width, 24),
    byte(width, 16),
    byte(width, 8),
    byte(width, 0),
    byte(height, 24),
    byte(height, 16),
    byte(height, 8),
    byte(height, 0),
  ]);
}

MangaPage _imagePage(int index) =>
    MangaPage.image(source: 'content://test/page_$index.png');

MangaChapter _chapter(List<MangaPage> pages) =>
    MangaChapter.from(title: 'Ch 1', source: 'archive.cbz', pages: pages);

typedef _Size = ({int width, int height});

void main() {
  const strip = (width: 1080, height: 880);
  const cover = (width: 1080, height: 1342);
  const interior = (width: 1079, height: 1421);

  Future<(int, List<int>)> run(
    List<_Size> sizes, {
    int? frontCoverIndex,
    List<MangaPage>? customPages,
  }) async {
    final pages = customPages ?? List.generate(sizes.length, _imagePage);
    final reads = <int>[];
    final index = await selectMangaCoverPage(
      _chapter(pages),
      frontCoverIndex: frontCoverIndex,
      read: (page) async {
        final position = pages.indexOf(page);
        reads.add(position);
        final size = sizes[position];
        return _png(size.width, size.height);
      },
    );
    return (index, reads);
  }

  test('valid frontCoverIndex metadata wins without reading pages', () async {
    final pages = [
      _imagePage(0),
      MangaPage.image(source: 'content://test/cover.png'),
      _imagePage(2),
      _imagePage(3),
    ];
    final reads = <int>[];
    final index = await selectMangaCoverPage(
      _chapter(pages),
      frontCoverIndex: 2,
      read: (page) async {
        reads.add(pages.indexOf(page));
        return _png(interior.width, interior.height);
      },
    );

    expect(index, 2);
    expect(reads, isEmpty);
  });

  test('invalid frontCoverIndex falls back to explicit cover name', () async {
    final pages = [
      _imagePage(0),
      MangaPage.archive(
        source: 'content://test/archive.cbz',
        entry: 'nested/COVER.JPG',
      ),
      _imagePage(2),
      _imagePage(3),
    ];

    for (final invalid in [-1, 4, 99]) {
      final index = await selectMangaCoverPage(
        _chapter(pages),
        frontCoverIndex: invalid,
        read: (_) async => throw StateError('unexpected read'),
      );
      expect(index, 1);
    }
  });

  test('explicit cover.* only matches the base name cover', () async {
    final pages = [
      MangaPage.image(source: 'content://test/cover.backup.png'),
      MangaPage.image(source: 'content://test/page_1.png'),
      MangaPage.image(source: 'content://test/page_2.png'),
      MangaPage.image(source: 'content://test/page_3.png'),
    ];
    final (index, reads) = await run(
      List.filled(4, interior),
      customPages: pages,
    );

    expect(index, 0);
    expect(reads, [0, 1, 2]);
  });

  test('short archives and empty chapters default without probing', () async {
    expect(
      await selectMangaCoverPage(
        _chapter(const []),
        read: (_) async => throw StateError('unexpected read'),
      ),
      0,
    );

    final pages = [_imagePage(0), _imagePage(1), _imagePage(2)];
    final index = await selectMangaCoverPage(
      _chapter(pages),
      read: (_) async => throw StateError('unexpected read'),
    );
    expect(index, 0);
  });

  test('skips a landscape first page followed by any portrait', () async {
    final (original, originalReads) = await run([
      strip,
      interior,
      interior,
      interior,
    ]);
    expect(original, 1);
    expect(originalReads, [0, 1]);

    // Different absolute dimensions keep the same orientation decision.
    final (other, otherReads) = await run([
      (width: 1200, height: 700),
      (width: 700, height: 1000),
      (width: 700, height: 1000),
      (width: 700, height: 1000),
    ]);
    expect(other, 1);
    expect(otherReads, [0, 1]);

    final (landscapePair, landscapeReads) = await run([
      (width: 1200, height: 700),
      (width: 900, height: 600),
      interior,
      interior,
    ]);
    expect(landscapePair, 0);
    expect(landscapeReads, [0, 1]);
  });

  test('prefers page2 for paired cover-sized first pages', () async {
    final (index, reads) = await run([cover, cover, interior, interior]);

    expect(index, 1);
    expect(reads, [0, 1, 2]);
  });

  test(
    'paired covers work at other dimensions and realistic width 260',
    () async {
      final cases = [
        // Covers are ~5.5% wider in aspect than the interior page.
        [
          (width: 720, height: 900),
          (width: 720, height: 900),
          (width: 720, height: 950),
          (width: 720, height: 950),
        ],
        [
          (width: 260, height: 325),
          (width: 260, height: 325),
          (width: 260, height: 342),
          (width: 260, height: 342),
        ],
      ];

      for (final sizes in cases) {
        final (index, reads) = await run(sizes);
        expect(index, 1);
        expect(reads, [0, 1, 2]);
      }
    },
  );

  test(
    'uniform pages of the same size keep page1 with max 3 samples',
    () async {
      final sizes = List<_Size>.filled(260, (width: 260, height: 342));
      final (index, reads) = await run(sizes);

      expect(index, 0);
      expect(reads, [0, 1, 4]);
      expect(reads.length, lessThanOrEqualTo(3));
    },
  );

  test('long archive probes representative page around page 5', () async {
    final sizes = [
      (width: 260, height: 325),
      (width: 260, height: 325),
      ...List<_Size>.filled(258, (width: 260, height: 342)),
    ];
    final (index, reads) = await run(sizes);

    expect(index, 1);
    expect(reads, [0, 1, 4]);
    expect(reads.length, lessThanOrEqualTo(3));
  });

  test('nearly identical covers tolerate tiny dimension jitter', () async {
    final (index, reads) = await run([
      (width: 720, height: 900),
      (width: 726, height: 905),
      (width: 720, height: 950),
      (width: 720, height: 950),
    ]);

    expect(index, 1);
    expect(reads, [0, 1, 2]);
  });

  test(
    'paired covers require near-identical dimensions and similar width',
    () async {
      final (differentSize, differentSizeReads) = await run([
        (width: 720, height: 900),
        (width: 760, height: 900),
        (width: 720, height: 950),
        (width: 720, height: 950),
      ]);
      expect(differentSize, 0);
      expect(differentSizeReads, [0, 1]);

      final (differentWidth, differentWidthReads) = await run([
        (width: 820, height: 1000),
        (width: 820, height: 1000),
        (width: 700, height: 970),
        (width: 700, height: 970),
      ]);
      expect(differentWidth, 0);
      expect(differentWidthReads, [0, 1, 2]);
    },
  );

  test(
    'paired covers require at least 4% aspect difference from interior',
    () async {
      // Cover aspect 0.8; interior aspect ~0.778 -> ~2.8% difference.
      final (closeAspect, closeAspectReads) = await run([
        (width: 720, height: 900),
        (width: 720, height: 900),
        (width: 720, height: 925),
        (width: 720, height: 925),
      ]);
      expect(closeAspect, 0);
      expect(closeAspectReads, [0, 1, 2]);

      // Cover aspect 0.8; interior aspect ~0.762 -> ~5% difference.
      final (enoughAspect, enoughAspectReads) = await run([
        (width: 720, height: 900),
        (width: 720, height: 900),
        (width: 720, height: 945),
        (width: 720, height: 945),
      ]);
      expect(enoughAspect, 1);
      expect(enoughAspectReads, [0, 1, 2]);
    },
  );

  test('defaults to page1 on typical or unreadable dimensions', () async {
    final (typical, typicalReads) = await run([
      interior,
      interior,
      interior,
      interior,
    ]);
    expect(typical, 0);
    expect(typicalReads, [0, 1, 2]);

    final pages = List.generate(4, _imagePage);
    final reads = <int>[];
    final malformed = await selectMangaCoverPage(
      _chapter(pages),
      read: (page) async {
        reads.add(pages.indexOf(page));
        return Uint8List.fromList([1, 2, 3]);
      },
    );
    expect(malformed, 0);
    expect(reads, [0]);
  });

  test('propagates cancellation and read errors from any sample', () async {
    final pages = List.generate(4, _imagePage);
    final firstError = StateError('cancelled');
    await expectLater(
      selectMangaCoverPage(
        _chapter(pages),
        read: (_) async => throw firstError,
      ),
      throwsA(same(firstError)),
    );

    final secondError = Exception('archive damaged');
    final reads = <int>[];
    await expectLater(
      selectMangaCoverPage(
        _chapter(pages),
        read: (page) async {
          final position = pages.indexOf(page);
          reads.add(position);
          if (position == 0) return _png(strip.width, strip.height);
          throw secondError;
        },
      ),
      throwsA(same(secondError)),
    );
    expect(reads, [0, 1]);

    final thirdError = StateError('representative failed');
    final thirdReads = <int>[];
    await expectLater(
      selectMangaCoverPage(
        _chapter(pages),
        read: (page) async {
          final position = pages.indexOf(page);
          thirdReads.add(position);
          if (position < 2) return _png(720, 900);
          throw thirdError;
        },
      ),
      throwsA(same(thirdError)),
    );
    expect(thirdReads, [0, 1, 2]);
  });
}
