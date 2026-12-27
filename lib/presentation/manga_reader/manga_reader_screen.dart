// Adapted from Sunfire's reader screen, tap zones and reading-mode controls:
// https://github.com/just-for-death/sunfire/tree/84438103f38710179180d6b77fbf8f9d11136f9b/lib/src/features/reader
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/localization/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/app_back_button.dart';
import '../../widgets/escapable.dart';
import 'reader_behavior.dart';
import 'reader_page.dart';
import 'reader_strip.dart';
import 'reader_zoom_scope.dart';

class MangaReaderScreen extends StatefulWidget {
  const MangaReaderScreen({
    super.key,
    required this.title,
    this.chapterTitle,
    this.chapterIndex,
    this.chapterCount,
    required this.pages,
    this.initialPage = 0,
    this.initialMode = ReadingMode.pagedRtl,
    this.onPageChanged,
    this.onModeChanged,
    this.onChooseChapter,
    this.onNextChapter,
    this.onFinishManga,
    this.isLastChapter = false,
    this.isCompleted = false,
  }) : assert(pages.length > 0);

  final String title;
  final String? chapterTitle;
  final int? chapterIndex;
  final int? chapterCount;
  final List<ReaderPage> pages;
  final int initialPage;
  final ReadingMode initialMode;
  final ValueChanged<int>? onPageChanged;
  final ValueChanged<ReadingMode>? onModeChanged;
  final VoidCallback? onChooseChapter;
  final VoidCallback? onNextChapter;
  final VoidCallback? onFinishManga;
  final bool isLastChapter;
  final bool isCompleted;

  @override
  State<MangaReaderScreen> createState() => _MangaReaderScreenState();
}

class _MangaReaderScreenState extends State<MangaReaderScreen> {
  final _stripKey = GlobalKey<ReaderStripState>();
  GlobalKey<ReaderPagerState> _pagerKey = GlobalKey();
  final _zoomNotifier = ValueNotifier<double>(1);
  late ReadingMode _mode = widget.initialMode;
  late int _page = widget.initialPage.clamp(0, widget.pages.length - 1);
  bool _controlsVisible = true;
  Offset _doubleTapPosition = Offset.zero;

  @override
  void dispose() {
    _zoomNotifier.dispose();
    super.dispose();
  }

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
    _zoomNotifier.value = 1;
    setState(() {
      _pagerKey = GlobalKey();
      _mode = mode;
    });
    widget.onModeChanged?.call(mode);
  }

  Widget? _endAction(BuildContext context) {
    final l10n = context.l10n;
    final hasNext = widget.onNextChapter != null;
    final canFinish = widget.onFinishManga != null;
    if (!hasNext && !canFinish) return null;
    if (hasNext) {
      return FilledButton.icon(
        key: const ValueKey('reader-next-chapter'),
        style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
        onPressed: widget.onNextChapter,
        icon: const Icon(AppIcons.next, size: 18),
        label: Text(l10n.mangaNextChapter),
      );
    }
    if (widget.isCompleted) {
      return FilledButton.tonalIcon(
        key: const ValueKey('reader-completed'),
        style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
        onPressed: null,
        icon: const Icon(AppIcons.selected, size: 18),
        label: Text(l10n.libraryCompleted),
      );
    }
    return FilledButton.icon(
      key: const ValueKey('reader-finish-manga'),
      style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
      onPressed: widget.onFinishManga,
      icon: const Icon(AppIcons.check, size: 18),
      label: Text(l10n.mangaFinishManga),
    );
  }

  String _modeLabel(BuildContext context, ReadingMode mode) => switch (mode) {
    ReadingMode.pagedRtl => context.l10n.readerModeRtl,
    ReadingMode.pagedLtr => context.l10n.readerModeLtr,
    ReadingMode.pagedVertical => context.l10n.readerModeVertical,
    ReadingMode.longStrip => context.l10n.readerModeStrip,
    ReadingMode.longStripGaps => context.l10n.readerModeStripGaps,
  };

  static final RegExp _genericChapterTitle = RegExp(
    r'^(chapter|ch\.?|глава|гл\.?|том|vol\.?|volume)\s*[-#]?\s*\d+.*$',
    caseSensitive: false,
  );

  String _chapterLabel(BuildContext context) {
    final rawTitle = widget.chapterTitle?.trim() ?? '';
    final index = widget.chapterIndex;
    final count = widget.chapterCount;
    final hasPosition =
        index != null &&
        count != null &&
        count > 0 &&
        index >= 0 &&
        index < count;
    if (!hasPosition) return rawTitle;
    final position = context.l10n.mangaReaderChapterPosition(index + 1, count);
    if (rawTitle.isEmpty || _genericChapterTitle.hasMatch(rawTitle)) {
      return position;
    }
    return '$rawTitle · $position';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    final rtl = _mode.isRtl;
    final chapterLabel = _chapterLabel(context);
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
                  ReaderZoomScope(
                    notifier: _zoomNotifier,
                    child: GestureDetector(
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
                              footer: _endAction(context),
                            )
                          : ReaderPager(
                              key: _pagerKey,
                              pages: widget.pages,
                              page: _page,
                              mode: _mode,
                              onPageChanged: _reportPage,
                              zoomNotifier: _zoomNotifier,
                            ),
                    ),
                  ),
                  if (!_controlsVisible &&
                      !_mode.isStrip &&
                      _page == widget.pages.length - 1 &&
                      _endAction(context) != null)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: _endAction(context),
                      ),
                    ),
                  if (_controlsVisible) ...[
                    Align(
                      alignment: Alignment.topCenter,
                      child: Material(
                        color: tokens.titleBarSurface,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: tokens.borderSubtle),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xxs,
                            ),
                            child: Row(
                              children: [
                                const AppBackButton(),
                                const SizedBox(width: AppSpacing.xxs),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (chapterLabel.isNotEmpty)
                                        Text(
                                          chapterLabel,
                                          key: const ValueKey(
                                            'reader-chapter-label',
                                          ),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: tokens.textSecondary,
                                              ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  ),
                                ),
                                if (widget.onChooseChapter != null)
                                  Tooltip(
                                    message: l10n.mangaChooseChapter,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 132,
                                      ),
                                      child: TextButton(
                                        key: const ValueKey(
                                          'reader-chapters-button',
                                        ),
                                        style: TextButton.styleFrom(
                                          minimumSize: const Size(48, 48),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: AppSpacing.xs,
                                          ),
                                        ),
                                        onPressed: widget.onChooseChapter,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              AppIcons.chapters,
                                              size: 20,
                                            ),
                                            const SizedBox(
                                              width: AppSpacing.xxs,
                                            ),
                                            Flexible(
                                              child: Text(
                                                l10n.mangaChaptersButton,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                PopupMenuButton<ReadingMode>(
                                  popUpAnimationStyle: AppMotion.popup(context),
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
                                                    ? const Icon(
                                                        AppIcons.selected,
                                                      )
                                                    : null,
                                              ),
                                              const SizedBox(
                                                width: AppSpacing.sm,
                                              ),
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
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Material(
                        color: tokens.titleBarSurface,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!_mode.isStrip &&
                                _page == widget.pages.length - 1 &&
                                _endAction(context) != null)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.xs,
                                ),
                                child: _endAction(context),
                              ),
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
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge,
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
