// Adapted from Sunfire's webtoon/strip reader layout and page seeking:
// https://github.com/just-for-death/sunfire/tree/84438103f38710179180d6b77fbf8f9d11136f9b/lib/src/features/reader
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'reader_page.dart';

class ReaderStrip extends StatefulWidget {
  const ReaderStrip({
    super.key,
    required this.pages,
    required this.page,
    required this.gap,
    required this.onPageChanged,
  });

  final List<ReaderPage> pages;
  final int page;
  final double gap;
  final ValueChanged<int> onPageChanged;

  @override
  State<ReaderStrip> createState() => ReaderStripState();
}

class ReaderStripState extends State<ReaderStrip> {
  ScrollController? _controller;
  final _pageStarts = <double>[];
  Size? _viewport;
  late int _reportedPage;

  void jumpTo(int page) => _controller?.jumpTo(_pageStarts[page]);

  @override
  void didUpdateWidget(ReaderStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.gap != oldWidget.gap || widget.pages != oldWidget.pages) {
      _viewport = null;
    }
  }

  void _reportPage() {
    final offset = _controller!.offset + .001;
    var page = _reportedPage;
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

  void _layout(Size viewport) {
    if (_viewport == viewport) return;
    _viewport = viewport;
    final oldController = _controller;
    if (oldController != null) {
      oldController.removeListener(_reportPage);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => oldController.dispose(),
      );
    }

    _pageStarts.clear();
    var end = 0.0;
    for (final page in widget.pages) {
      _pageStarts.add(end);
      end += viewport.width / page.aspectRatio + widget.gap;
    }
    _reportedPage = widget.page;
    _controller = ScrollController(
      keepScrollOffset: false,
      initialScrollOffset: _pageStarts[widget.page],
    )..addListener(_reportPage);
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
      return Center(
        child: SizedBox(
          width: width,
          child: ListView.builder(
            key: ObjectKey(_controller),
            controller: _controller,
            padding: EdgeInsets.only(
              bottom: math.max(0, constraints.maxHeight - lastPageHeight),
            ),
            itemCount: widget.pages.length,
            itemExtentBuilder: (index, _) =>
                width / widget.pages[index].aspectRatio +
                (index == widget.pages.length - 1 ? 0 : widget.gap),
            itemBuilder: (context, index) => Padding(
              padding: EdgeInsets.only(
                bottom: index == widget.pages.length - 1 ? 0 : widget.gap,
              ),
              child: Builder(builder: widget.pages[index].builder),
            ),
          ),
        ),
      );
    },
  );
}
