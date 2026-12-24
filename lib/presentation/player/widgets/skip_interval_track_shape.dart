import 'package:material_ui/material_ui.dart';

import '../../../../domain/anime.dart';
import '../../../../theme/player_tokens.dart';

class SkipIntervalTrackShape extends RoundedRectSliderTrackShape {
  final List<SkipIntervalDb>? intervals;
  final double durationInSeconds;
  final Color skipColor;
  final Color activeFallbackColor;
  final Color inactiveFallbackColor;

  SkipIntervalTrackShape({
    required this.intervals,
    required this.durationInSeconds,
    required this.skipColor,
    required this.activeFallbackColor,
    required this.inactiveFallbackColor,
  });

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

    // One continuous inactive track, then the active portion up to the thumb.
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, radius),
      Paint()..color = inactiveColor,
    );
    final activeRight = thumbCenter.dx.clamp(trackRect.left, trackRect.right);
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
