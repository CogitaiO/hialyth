import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../domain/anime.dart';
import '../../../../theme/player_tokens.dart';

@immutable
class TrackPiece {
  const TrackPiece({
    required this.isSkip,
    required this.left,
    required this.right,
  });

  final bool isSkip;
  final double left;
  final double right;
}

class SkipIntervalTrackShape extends RoundedRectSliderTrackShape {
  final List<SkipIntervalDb>? intervals;
  final double durationInSeconds;
  final Color skipColor;
  final Color activeFallbackColor;
  final Color inactiveFallbackColor;
  final bool inlineSegments;
  final double segmentGap;

  SkipIntervalTrackShape({
    required this.intervals,
    required this.durationInSeconds,
    required this.skipColor,
    required this.activeFallbackColor,
    required this.inactiveFallbackColor,
    this.inlineSegments = false,
    this.segmentGap = PlayerTokens.mobileSegmentGap,
  });

  /// Partitions `[trackLeft, trackRight]` into normal and skip pieces with
  /// [segmentGap] transparent gaps at both ends of each non-edge segment.
  static List<TrackPiece> computeInlinePieces({
    required double trackLeft,
    required double trackRight,
    required double durationInSeconds,
    required List<SkipIntervalDb>? intervals,
    required double segmentGap,
  }) {
    final trackWidth = trackRight - trackLeft;
    if (trackWidth <= 0 || durationInSeconds <= 0) return const [];
    final raw = <({double start, double end})>[];
    for (final interval in intervals ?? const <SkipIntervalDb>[]) {
      final s = interval.startTime;
      final e = interval.endTime;
      if (s == null || e == null) continue;
      final start = s.clamp(0.0, durationInSeconds);
      final end = e.clamp(0.0, durationInSeconds);
      if (end <= start) continue;
      raw.add((start: start, end: end));
    }
    if (raw.isEmpty) {
      return [TrackPiece(isSkip: false, left: trackLeft, right: trackRight)];
    }
    raw.sort((a, b) => a.start.compareTo(b.start));
    final merged = <({double start, double end})>[raw.first];
    for (var i = 1; i < raw.length; i++) {
      final next = raw[i];
      final prev = merged.last;
      if (next.start <= prev.end) {
        merged[merged.length - 1] = (
          start: prev.start,
          end: math.max(prev.end, next.end),
        );
      } else {
        merged.add(next);
      }
    }

    final pieces = <TrackPiece>[];
    final halfGap = segmentGap / 2;
    var cursor = trackLeft;
    for (final seg in merged) {
      final rawStart = trackLeft + trackWidth * (seg.start / durationInSeconds);
      final rawEnd = trackLeft + trackWidth * (seg.end / durationInSeconds);
      final flushLeft = rawStart <= trackLeft + 0.5;
      final flushRight = rawEnd >= trackRight - 0.5;
      final segLeft = flushLeft
          ? trackLeft
          : math.max(cursor, rawStart + halfGap);
      final segRight = flushRight
          ? trackRight
          : math.min(trackRight, rawEnd - halfGap);
      if (segRight - segLeft < 1.0) continue;

      if (!flushLeft) {
        final normRight = segLeft - segmentGap;
        if (normRight > cursor + 0.5) {
          pieces.add(TrackPiece(isSkip: false, left: cursor, right: normRight));
        }
      }
      pieces.add(TrackPiece(isSkip: true, left: segLeft, right: segRight));
      cursor = flushRight ? trackRight : segRight + segmentGap;
    }
    if (cursor < trackRight - 0.5) {
      pieces.add(TrackPiece(isSkip: false, left: cursor, right: trackRight));
    }
    return pieces;
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
    double additionalActiveTrackHeight = 2.0,
  }) {
    // Nothing to draw until the duration is known.
    if (durationInSeconds <= 0) return;

    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final canvas = context.canvas;
    final activeColor = sliderTheme.activeTrackColor ?? activeFallbackColor;
    final inactiveColor =
        sliderTheme.inactiveTrackColor ?? inactiveFallbackColor;
    final radius = Radius.circular(trackRect.height / 2);
    final activeRight = thumbCenter.dx.clamp(trackRect.left, trackRect.right);

    if (inlineSegments) {
      final pieces = computeInlinePieces(
        trackLeft: trackRect.left,
        trackRight: trackRect.right,
        durationInSeconds: durationInSeconds,
        intervals: intervals,
        segmentGap: segmentGap,
      );
      canvas.save();
      canvas.clipRRect(RRect.fromRectAndRadius(trackRect, radius));
      for (final piece in pieces) {
        final playedColor = piece.isSkip ? skipColor : activeColor;
        final unplayedColor = piece.isSkip
            ? skipColor.withValues(alpha: 0.60)
            : inactiveColor;
        if (activeRight > piece.left) {
          final playedEnd = math.min(piece.right, activeRight);
          canvas.drawRect(
            Rect.fromLTRB(
              piece.left,
              trackRect.top,
              playedEnd,
              trackRect.bottom,
            ),
            Paint()..color = playedColor,
          );
        }
        if (activeRight < piece.right) {
          final unplayedStart = math.max(piece.left, activeRight);
          canvas.drawRect(
            Rect.fromLTRB(
              unplayedStart,
              trackRect.top,
              piece.right,
              trackRect.bottom,
            ),
            Paint()..color = unplayedColor,
          );
        }
      }
      canvas.restore();
      return;
    }

    // One continuous inactive track, then the active portion up to the thumb.
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, radius),
      Paint()..color = inactiveColor,
    );
    if (activeRight > trackRect.left) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          trackRect.left,
          trackRect.top,
          activeRight,
          trackRect.bottom,
          radius,
        ),
        Paint()..color = activeColor,
      );
    }

    final sorted = List<SkipIntervalDb>.from(intervals ?? const [])
      ..sort((a, b) => (a.startTime ?? 0).compareTo(b.startTime ?? 0));
    for (final interval in sorted) {
      final start = interval.startTime;
      final end = interval.endTime;
      if (start == null || end == null) continue;
      final startX =
          (trackRect.left +
                  trackRect.width * (start / durationInSeconds).clamp(0.0, 1.0))
              .clamp(trackRect.left, trackRect.right);
      final endX =
          (trackRect.left +
                  trackRect.width * (end / durationInSeconds).clamp(0.0, 1.0))
              .clamp(trackRect.left, trackRect.right);
      final rail = Rect.fromLTRB(
        startX + PlayerTokens.skipRailInset,
        trackRect.bottom + PlayerTokens.skipRailGap,
        endX - PlayerTokens.skipRailInset,
        trackRect.bottom +
            PlayerTokens.skipRailGap +
            PlayerTokens.skipRailHeight,
      );
      if (rail.width < 4) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rail, const Radius.circular(1.5)),
        Paint()..color = skipColor,
      );
    }
  }
}
