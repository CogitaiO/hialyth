// Adapted from Sunfire's reader screen, tap zones and reading-mode controls:
// https://github.com/just-for-death/sunfire/tree/84438103f38710179180d6b77fbf8f9d11136f9b/lib/src/features/reader
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/localization/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/escapable.dart';
import 'reader_behavior.dart';
import 'reader_page.dart';
import 'reader_strip.dart';

class MangaReaderScreen extends StatefulWidget {
  const MangaReaderScreen({
    super.key,
    required this.title,
    required this.pages,
    this.initialPage = 0,
    this.initialMode = ReadingMode.pagedRtl,
    this.onPageChanged,
    this.onModeChanged,
    this.onChooseChapter,
  }) : assert(pages.length > 0);

  final String title;
  final List<ReaderPage> pages;
  final int initialPage;
  final ReadingMode initialMode;
  final ValueChanged<int>? onPageChanged;
  final ValueChanged<ReadingMode>? onModeChanged;
  final VoidCallback? onChooseChapter;

  @override
  State<MangaReaderScreen> createState() => _MangaReaderScreenState();
}

class _MangaReaderScreenState extends State<MangaReaderScreen> {
  final _stripKey = GlobalKey<ReaderStripState>();
  GlobalKey<ReaderPagerState> _pagerKey = GlobalKey();
  late ReadingMode _mode = widget.initialMode;
  late int _page = widget.initialPage.clamp(0, widget.pages.length - 1);
  bool _controlsVisible = true;
  Offset _doubleTapPosition = Offset.zero;

  void _reportPage(int page) {
    if (page == _page) return;
    setState(() => _page = page);
    widget.onPageChanged?.call(page);
  }

  void _goTo(int page) {
    if (page < 0 || page >= widget.pages.length || page == _page) return;
    if (_mode.isStrip) {
      _stripKey.currentState?.jumpTo(page);
    } else {
      _pagerKey.currentState?.jumpTo(page);
    }
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
  }

  void _selectMode(ReadingMode mode) {
    if (mode == _mode) return;
    setState(() {
      _pagerKey = GlobalKey();
      _mode = mode;
    });
    widget.onModeChanged?.call(mode);
  }

  String _modeLabel(BuildContext context, ReadingMode mode) => switch (mode) {
    ReadingMode.pagedRtl => context.l10n.readerModeRtl,
    ReadingMode.pagedLtr => context.l10n.readerModeLtr,
    ReadingMode.pagedVertical => context.l10n.readerModeVertical,
    ReadingMode.longStrip => context.l10n.readerModeStrip,
    ReadingMode.longStripGaps => context.l10n.readerModeStripGaps,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    final rtl = _mode.isRtl;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _goTo(_page + (rtl ? 1 : -1)),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _goTo(_page + (rtl ? -1 : 1)),
        if (_mode.isVertical) ...{
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _goTo(_page - 1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _goTo(_page + 1),
        },
      },
      child: Escapable(
        child: Scaffold(
          backgroundColor: tokens.pageSurface,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTapDown: _mode.isStrip
                        ? null
                        : (details) =>
                              _doubleTapPosition = details.localPosition,
                    onDoubleTap: _mode.isStrip
                        ? null
                        : () => _pagerKey.currentState?.toggleZoom(
                            _doubleTapPosition,
                            constraints.biggest,
                          ),
                    onTapUp: (details) {
                      switch (readerTap(
                        details.localPosition.dx / constraints.maxWidth,
                        _mode,
                      )) {
                        case ReaderTap.previous:
                          _goTo(_page - 1);
                        case ReaderTap.controls:
                          _toggleControls();
                        case ReaderTap.next:
                          _goTo(_page + 1);
                      }
                    },
                    child: _mode.isStrip
                        ? ReaderStrip(
                            key: _stripKey,
                            pages: widget.pages,
                            page: _page,
                            gap: _mode.pageGap,
                            onPageChanged: _reportPage,
                          )
                        : ReaderPager(
                            key: _pagerKey,
                            pages: widget.pages,
                            page: _page,
                            mode: _mode,
                            onPageChanged: _reportPage,
                          ),
                  ),
                  if (_controlsVisible) ...[
                    Align(
                      alignment: Alignment.topCenter,
                      child: Material(
                        color: tokens.titleBarSurface,
                        child: Row(
                          children: [
                            const BackButton(),
                            Expanded(
                              child: Text(
                                widget.title,
                                style: Theme.of(context).textTheme.titleMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (widget.onChooseChapter != null)
                              IconButton(
                                tooltip: l10n.mangaChooseChapter,
                                icon: const Icon(AppIcons.playlist),
                                constraints: const BoxConstraints.tightFor(
                                  width: 48,
                                  height: 48,
                                ),
                                padding: EdgeInsets.zero,
                                onPressed: widget.onChooseChapter,
                              ),
                            PopupMenuButton<ReadingMode>(
                              tooltip: l10n.readerReadingMode,
                              icon: const Icon(AppIcons.settings),
                              initialValue: _mode,
                              onSelected: _selectMode,
                              itemBuilder: (context) => [
                                for (final mode in ReadingMode.values)
                                  PopupMenuItem(
                                    value: mode,
                                    child: Semantics(
                                      selected: mode == _mode,
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: AppSpacing.lg,
                                            child: mode == _mode
                                                ? const Icon(AppIcons.selected)
                                                : null,
                                          ),
                                          const SizedBox(width: AppSpacing.sm),
                                          Flexible(
                                            child: Text(
                                              _modeLabel(context, mode),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Material(
                        color: tokens.titleBarSurface,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              label: l10n.readerGoToPage,
                              child: Directionality(
                                textDirection: rtl
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                child: Slider(
                                  value: _page.toDouble(),
                                  max: (widget.pages.length - 1).toDouble(),
                                  divisions: widget.pages.length > 1
                                      ? widget.pages.length - 1
                                      : null,
                                  semanticFormatterCallback: (value) =>
                                      l10n.readerPageOf(
                                        value.round() + 1,
                                        widget.pages.length,
                                      ),
                                  onChanged: widget.pages.length > 1
                                      ? (value) => _goTo(value.round())
                                      : null,
                                ),
                              ),
                            ),
                            Directionality(
                              textDirection: rtl
                                  ? TextDirection.rtl
                                  : TextDirection.ltr,
                              child: Row(
                                children: [
                                  IconButton(
                                    tooltip: l10n.readerPreviousPage,
                                    icon: Icon(
                                      rtl
                                          ? Icons.chevron_right
                                          : Icons.chevron_left,
                                    ),
                                    onPressed: _page == 0
                                        ? null
                                        : () => _goTo(_page - 1),
                                  ),
                                  Expanded(
                                    child: Text(
                                      l10n.readerPageOf(
                                        _page + 1,
                                        widget.pages.length,
                                      ),
                                      textDirection: Directionality.of(context),
                                      textAlign: TextAlign.center,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.labelLarge,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: l10n.readerNextPage,
                                    icon: Icon(
                                      rtl
                                          ? Icons.chevron_left
                                          : Icons.chevron_right,
                                    ),
                                    onPressed: _page == widget.pages.length - 1
                                        ? null
                                        : () => _goTo(_page + 1),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
