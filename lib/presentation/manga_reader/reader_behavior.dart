// Adapted from Sunfire's reading_mode.dart, tap_zones.dart, and smart_zoom.dart:
// https://github.com/just-for-death/sunfire/tree/84438103f38710179180d6b77fbf8f9d11136f9b/lib/src/features/reader
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

enum ReadingMode {
  pagedRtl,
  pagedLtr,
  pagedVertical,
  longStrip,
  longStripGaps;

  bool get isStrip => this == longStrip || this == longStripGaps;
  bool get isVertical => isStrip || this == pagedVertical;
  bool get isRtl => this == pagedRtl;
  double get pageGap => this == longStripGaps ? 12 : 0;
}

enum ReaderTap { previous, controls, next }

ReaderTap readerTap(double fraction, ReadingMode mode) {
  if (fraction < 1 / 3) {
    return mode.isRtl ? ReaderTap.next : ReaderTap.previous;
  }
  if (fraction > 2 / 3) {
    return mode.isRtl ? ReaderTap.previous : ReaderTap.next;
  }
  return ReaderTap.controls;
}

const readerMaxZoom = 4.0;

double readerDoubleTapScale({
  required double viewportAspect,
  required double pageAspect,
}) {
  final widthFit = viewportAspect / pageAspect;
  return widthFit <= 1 ? 2.5 : widthFit.clamp(1.0, readerMaxZoom);
}
