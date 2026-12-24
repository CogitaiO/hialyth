// Adapted from Sunfire's paged reader and smart zoom page view:
// https://github.com/just-for-death/sunfire/tree/84438103f38710179180d6b77fbf8f9d11136f9b/lib/src/features/reader
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import 'reader_behavior.dart';

/// A page with known dimensions, so a strip can seek without building images.
class ReaderPage {
  const ReaderPage({required this.aspectRatio, required this.builder})
    : assert(aspectRatio > 0 && aspectRatio < double.infinity);

  final double aspectRatio;
  final WidgetBuilder builder;
}

class ReaderPager extends StatefulWidget {
  const ReaderPager({
    super.key,
    required this.pages,
    required this.page,
    required this.mode,
    required this.onPageChanged,
    this.zoomNotifier,
  });

  final List<ReaderPage> pages;
  final int page;
  final ReadingMode mode;
  final ValueChanged<int> onPageChanged;
  final ValueNotifier<double>? zoomNotifier;

  @override
  State<ReaderPager> createState() => ReaderPagerState();
}

class ReaderPagerState extends State<ReaderPager> {
  late final _controller = PageController(
    initialPage: widget.page,
    keepPage: false,
  );
  final _transform = TransformationController();
  bool _zoomed = false;
  double _zoomBucket = 1;

  void jumpTo(int page) => _controller.jumpToPage(page);

  static double _bucketForScale(double scale) =>
      scale <= 1.05 ? 1.0 : (scale * 2).ceil() / 2.0;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
  }

  void _onTransform() {
    final scale = _transform.value.getMaxScaleOnAxis();
    final bucket = _bucketForScale(scale);
    if (bucket != _zoomBucket) {
      _zoomBucket = bucket;
      widget.zoomNotifier?.value = bucket;
    }
    final zoomed = scale > 1.001;
    if (_zoomed == zoomed) return;
    setState(() => _zoomed = zoomed);
  }

  void toggleZoom(Offset tap, Size size) {
    if (_zoomed) {
      _transform.value = Matrix4.identity();
      return;
    }
    if (size.isEmpty) return;
    final scale = readerDoubleTapScale(
      viewportAspect: size.aspectRatio,
      pageAspect: widget.pages[widget.page].aspectRatio,
    );
    final anchor = tap * (1 - scale);
    _transform.value = Matrix4.diagonal3Values(scale, scale, 1)
      ..setTranslationRaw(anchor.dx, anchor.dy, 0);
  }

  void _resetZoom() {
    if (_transform.value != Matrix4.identity()) {
      _transform.value = Matrix4.identity();
    } else if (_zoomBucket != 1) {
      _zoomBucket = 1;
      widget.zoomNotifier?.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: PageView.builder(
      controller: _controller,
      reverse: widget.mode.isRtl,
      scrollDirection: widget.mode.isVertical ? Axis.vertical : Axis.horizontal,
      physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
      itemCount: widget.pages.length,
      onPageChanged: (page) {
        _resetZoom();
        widget.onPageChanged(page);
      },
      itemBuilder: (context, index) {
        final page = widget.pages[index];
        final content = Center(
          child: AspectRatio(
            aspectRatio: page.aspectRatio,
            child: Builder(builder: page.builder),
          ),
        );
        if (index != widget.page) return content;

        return InteractiveViewer(
          transformationController: _transform,
          minScale: 1,
          maxScale: readerMaxZoom,
          panEnabled: _zoomed,
          child: content,
        );
      },
    ),
  );
}
