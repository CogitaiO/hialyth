import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/presentation/manga_reader/reader_behavior.dart';

void main() {
  test('reading mode capabilities and gaps', () {
    expect(ReadingMode.pagedRtl.isRtl, isTrue);
    expect(ReadingMode.pagedLtr.isRtl, isFalse);
    expect(ReadingMode.pagedVertical.isVertical, isTrue);
    expect(ReadingMode.longStrip.isStrip, isTrue);
    expect(ReadingMode.longStripGaps.isStrip, isTrue);
    expect(ReadingMode.longStripGaps.pageGap, 12);
    expect(ReadingMode.longStrip.pageGap, 0);
    expect(ReadingMode.pagedRtl.isVertical, isFalse);
  });

  test('tap zones follow reading direction', () {
    expect(readerTap(0.1, ReadingMode.pagedRtl), ReaderTap.next);
    expect(readerTap(0.5, ReadingMode.pagedRtl), ReaderTap.controls);
    expect(readerTap(0.9, ReadingMode.pagedRtl), ReaderTap.previous);

    expect(readerTap(0.1, ReadingMode.pagedLtr), ReaderTap.previous);
    expect(readerTap(0.5, ReadingMode.pagedLtr), ReaderTap.controls);
    expect(readerTap(0.9, ReadingMode.pagedLtr), ReaderTap.next);

    expect(readerTap(1 / 3 - 0.01, ReadingMode.longStrip), ReaderTap.previous);
    expect(readerTap(2 / 3 + 0.01, ReadingMode.longStrip), ReaderTap.next);
    expect(readerTap(0.5, ReadingMode.pagedVertical), ReaderTap.controls);
  });

  test('double tap zoom scale fits viewport and clamps', () {
    expect(
      readerDoubleTapScale(viewportAspect: 0.5, pageAspect: 0.7),
      2.5,
    );
    expect(
      readerDoubleTapScale(viewportAspect: 1.0, pageAspect: 0.7),
      closeTo(1.0 / 0.7, 0.0001),
    );
    expect(readerMaxZoom, 4.0);
    expect(
      readerDoubleTapScale(viewportAspect: 10, pageAspect: 0.1),
      readerMaxZoom,
    );
  });
}
