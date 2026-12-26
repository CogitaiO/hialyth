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

/// Physical decode box for a manga cover (2:3 display frame).
///
/// Uses the probed source aspect ratio so landscape spreads decode enough
/// width for a front-half crop and tall pages keep enough width without
/// over-decoding normal portraits.
({int width, int height}) coverDecodeBoxForAspect(
  BoxConstraints constraints,
  double dpr,
  double? aspectRatio,
) {
  final width = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
  final height = constraints.hasBoundedHeight ? constraints.maxHeight : 0.0;
  if (width == 0 && height == 0) {
    return (width: 384, height: 576);
  }
  final frameWidth = math.max(width, height * 2 / 3);
  final frameHeight = frameWidth * 1.5;
  final aspect = aspectRatio != null && aspectRatio.isFinite && aspectRatio > 0
      ? aspectRatio
      : 1.5;
  final targetHeight = math.max(frameHeight * dpr, frameWidth * dpr / aspect);
  final targetWidth = targetHeight * aspect;
  int quantize(double value) => ((value / 32).ceil() * 32).clamp(32, 1536);
  return (width: quantize(targetWidth), height: quantize(targetHeight));
}

enum CoverLoadStatus { loading, ready, error }

class CoverImage extends StatefulWidget {
  const CoverImage({
    super.key,
    required this.source,
    required this.placeholder,
    this.loading,
    this.error,
    this.alignment = Alignment.center,
    this.decodeSize,
    this.onStatusChanged,
  });

  final ImageProvider source;
  final Widget placeholder;
  final Widget? loading;
  final Widget? error;
  final Alignment alignment;
  final ({int width, int height})? decodeSize;
  final ValueChanged<CoverLoadStatus>? onStatusChanged;

  @override
  State<CoverImage> createState() => _CoverImageState();
}

class _CoverImageState extends State<CoverImage> {
  CoverLoadStatus? _status;

  @override
  void didUpdateWidget(CoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source ||
        oldWidget.decodeSize != widget.decodeSize) {
      _status = null;
    }
  }

  void _notify(CoverLoadStatus status) {
    if (_status == status) return;
    _status = status;
    final callback = widget.onStatusChanged;
    if (callback == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _status == status) callback(status);
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final decode = widget.decodeSize;
        final decodeWidth =
            decode?.width ??
            coverDecodeWidth(
              constraints,
              MediaQuery.devicePixelRatioOf(context),
            );
        final decodeHeight = decode?.height ?? decodeWidth * 2;
        return Image(
          // Keep the frame while resizing the same cover, never across titles.
          key: ValueKey(widget.source),
          gaplessPlayback: true,
          alignment: widget.alignment,
          image: ResizeImage(
            widget.source,
            width: decodeWidth,
            height: decodeHeight,
            policy: ResizeImagePolicy.fit,
          ),
          fit: BoxFit.cover,
          frameBuilder: (_, child, frame, sync) {
            final ready = sync || frame != null;
            _notify(ready ? CoverLoadStatus.ready : CoverLoadStatus.loading);
            return ready ? child : (widget.loading ?? widget.placeholder);
          },
          errorBuilder: (_, _, _) {
            _notify(CoverLoadStatus.error);
            return widget.error ?? widget.placeholder;
          },
        );
      },
    );
  }
}
