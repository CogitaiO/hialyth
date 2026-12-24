import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Poster sizes are physical pixels. Round nearby layouts to the same cache
/// key and bound exceptionally tall source images without stretching them.
int coverDecodeWidth(BoxConstraints constraints, double dpr) {
  final width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
  final height = constraints.hasBoundedHeight ? constraints.maxHeight : 0.0;
  if (width == 0 && height == 0) return 384;
  final logicalWidth = math.max(width, height * 2 / 3);
  return (logicalWidth * dpr / 32).ceil().clamp(1, 24) * 32;
}

class CoverImage extends StatelessWidget {
  const CoverImage({
    super.key,
    required this.source,
    required this.placeholder,
  });

  final ImageProvider source;
  final Widget placeholder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = coverDecodeWidth(
        constraints,
        MediaQuery.devicePixelRatioOf(context),
      );
      return Image(
        // Keep the frame while resizing the same cover, never across titles.
        key: ValueKey(source),
        gaplessPlayback: true,
        image: ResizeImage(
          source,
          width: width,
          height: width * 2,
          policy: ResizeImagePolicy.fit,
        ),
        fit: BoxFit.cover,
        frameBuilder: (_, child, frame, sync) =>
            sync || frame != null ? child : placeholder,
        errorBuilder: (_, _, _) => placeholder,
      );
    },
  );
}
