// Adapted from Sunfire's webtoon/strip reader layout and page seeking:
// https://github.com/just-for-death/sunfire/tree/84438103f38710179180d6b77fbf8f9d11136f9b/lib/src/features/reader
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'reader_page.dart';

class ReaderStrip extends StatefulWidget {
  const ReaderStrip({
    super.key,
    required this.pages,
    required this.page,
    required this.gap,
    required this.onPageChanged,
    this.footer,
  });

  final List<ReaderPage> pages;
  final int page;
  final double gap;
  final ValueChanged<int> onPageChanged;
  final Widget? footer;

  @override
  State<ReaderStrip> createState() => ReaderStripState();
}

class ReaderStripState extends State<ReaderStrip> {
  static const double _footerExtent = 112;

  ScrollController? _controller;
  final _pageStarts = <double>[];
  Size? _viewport;
  double _lastWidth = 0;
  double _lastGap = 0;
  List<double> _lastAspects = const [];
  late int _reportedPage;
  double? _pendingJumpOffset;
  bool _jumpScheduled = false;

  void jumpTo(int page) {
    if (page < 0 || page >= widget.pages.length) return;
    final controller = _controller;
    _pendingJumpOffset = null;
    if (controller == null || !controller.hasClients) return;
    final max = controller.position.maxScrollExtent;
    controller.jumpTo(_pageStarts[page].clamp(0.0, max));
  }

  void _reportPage() {
    final controller = _controller;
    if (controller == null || !controller.hasClients) return;
    final offset = controller.offset + .001;
    var page = _reportedPage.clamp(0, widget.pages.length - 1);
    while (page > 0 && _pageStarts[page] > offset) {
      page--;
    }
    while (page + 1 < _pageStarts.length && _pageStarts[page + 1] <= offset) {
      page++;
    }
    if (page == _reportedPage) return;
    _reportedPage = page;
    widget.onPageChanged(page);
  }

  static bool _sameAspects(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _scheduleJump() {
    if (_pendingJumpOffset == null || _jumpScheduled) return;
    _jumpScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpScheduled = false;
      final target = _pendingJumpOffset;
      _pendingJumpOffset = null;
      final controller = _controller;
      if (!mounted ||
          target == null ||
          controller == null ||
          !controller.hasClients) {
        return;
      }
      final max = controller.position.maxScrollExtent;
      final clamped = target.clamp(0.0, max);
      if ((controller.offset - clamped).abs() > .5) {
        controller.jumpTo(clamped);
      }
    });
  }

  void _layout(Size viewport) {
    final aspects = [for (final page in widget.pages) page.aspectRatio];
    final width = viewport.width;
    final gap = widget.gap;
    final changed =
        _viewport != viewport ||
        _lastWidth != width ||
        _lastGap != gap ||
        !_sameAspects(aspects, _lastAspects);
    if (!changed) return;

    final oldStarts = List<double>.from(_pageStarts);
    final oldWidth = _lastWidth;
    final oldAspects = List<double>.from(_lastAspects);
    final hadLayout =
        _controller != null && oldStarts.isNotEmpty && oldWidth > 0;

    var anchorPage = widget.page.clamp(0, widget.pages.length - 1);
    var anchorFraction = 0.0;
    if (hadLayout && _controller!.hasClients) {
      final offset = _controller!.offset + .001;
      var page = _reportedPage.clamp(0, widget.pages.length - 1);
      if (page >= oldStarts.length) page = oldStarts.length - 1;
      while (page > 0 && oldStarts[page] > offset) {
        page--;
      }
      while (page + 1 < oldStarts.length && oldStarts[page + 1] <= offset) {
        page++;
      }
      anchorPage = page;
      final oldHeight = oldWidth / oldAspects[page];
      if (oldHeight > 0) {
        anchorFraction = ((offset - oldStarts[page]) / oldHeight).clamp(
          0.0,
          1.0,
        );
      }
    }

    _pageStarts.clear();
    var end = 0.0;
    for (final aspect in aspects) {
      _pageStarts.add(end);
      end += width / aspect + gap;
    }
    final totalEnd = end;
    _viewport = viewport;
    _lastWidth = width;
    _lastGap = gap;
    _lastAspects = aspects;

    if (_controller == null) {
      _reportedPage = widget.page.clamp(0, widget.pages.length - 1);
      _controller = ScrollController(
        keepScrollOffset: false,
        initialScrollOffset: _pageStarts[_reportedPage],
      )..addListener(_reportPage);
      return;
    }
    if (!hadLayout) return;

    final newIndex = anchorPage.clamp(0, widget.pages.length - 1);
    final newHeight = width / aspects[newIndex];
    final lastHeight = width / aspects.last;
    final bottomPadding = math.max(0.0, viewport.height - lastHeight);
    final maxScroll = math.max(0.0, totalEnd + bottomPadding - viewport.height);
    final target = (_pageStarts[newIndex] + anchorFraction * newHeight).clamp(
      0.0,
      maxScroll,
    );
    _reportedPage = newIndex;
    _pendingJumpOffset = target;
    _scheduleJump();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = math.min(constraints.maxWidth, 640.0);
      _layout(Size(width, constraints.maxHeight));
      final lastPageHeight = width / widget.pages.last.aspectRatio;
      final hasFooter = widget.footer != null;
      return Center(
        child: SizedBox(
          width: width,
          child: ListView.builder(
            key: ObjectKey(_controller),
            controller: _controller,
            padding: EdgeInsets.only(
              bottom: math.max(0, constraints.maxHeight - lastPageHeight),
            ),
            itemCount: widget.pages.length + (hasFooter ? 1 : 0),
            itemExtentBuilder: (index, _) {
              if (index >= widget.pages.length) return _footerExtent;
              return width / widget.pages[index].aspectRatio +
                  (index == widget.pages.length - 1 ? 0 : widget.gap);
            },
            itemBuilder: (context, index) {
              if (index >= widget.pages.length) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: widget.footer,
                  ),
                );
              }
              return Padding(
                padding: EdgeInsets.only(
                  bottom: index == widget.pages.length - 1 ? 0 : widget.gap,
                ),
                child: Builder(builder: widget.pages[index].builder),
              );
            },
          ),
        ),
      );
    },
  );
}
