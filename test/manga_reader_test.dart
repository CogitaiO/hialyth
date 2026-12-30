@Tags(['slow'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/data/services/manga_documents.dart';
import 'package:nekaido_pre/data/services/manga_page_loader.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_chapter_sheet.dart';
import 'package:nekaido_pre/presentation/manga_reader/manga_image_page.dart';
import 'package:nekaido_pre/presentation/manga_reader/manga_reader_screen.dart';
import 'package:nekaido_pre/presentation/manga_reader/reader_behavior.dart';
import 'package:nekaido_pre/presentation/manga_reader/reader_page.dart';
import 'package:nekaido_pre/presentation/manga_reader/reader_strip.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/app_back_button.dart';

import 'manga_test_support.dart';

class _PageDocument extends MangaDocuments {
  Uint8List bytes = testPngBytes.sublist(0, 24);
  int reads = 0;

  @override
  Future<Uint8List> readBytes(String uri) async {
    reads++;
    return bytes;
  }
}

List<ReaderPage> _pages({int count = 6}) => [
  for (var index = 0; index < count; index++)
    ReaderPage(
      aspectRatio: switch (index % 3) {
        1 => 1.7,
        2 => .37,
        _ => .71,
      },
      builder: (context) => ColoredBox(
        color: const Color(0xff333333),
        child: Center(child: Text('Page ${index + 1}')),
      ),
    ),
];

Widget _app(
  Widget home, {
  bool disableAnimations = false,
  double textScale = 1.0,
}) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      disableAnimations: disableAnimations,
      textScaler: TextScaler.linear(textScale),
    ),
    child: child!,
  ),
  home: home,
);

Future<void> _setSize(WidgetTester tester, Size size) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

Future<void> _selectMode(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Reading mode'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(PopupMenuItem<ReadingMode>, label));
  await tester.pumpAndSettle();
}

/// A single tap must wait out the double-tap window before onTapUp fires.
Future<void> _tapReader(WidgetTester tester, Offset position) async {
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('LTR taps, swipes and keys navigate in the expected direction', (
    tester,
  ) async {
    await _setSize(tester, const Size(390, 800));
    await tester.pumpWidget(
      _app(
        MangaReaderScreen(
          title: 'LTR',
          pages: _pages(),
          initialMode: ReadingMode.pagedLtr,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);

    await _tapReader(tester, const Offset(350, 350));
    expect(find.text('2 / 6'), findsOneWidget);

    await _tapReader(tester, const Offset(30, 350));
    expect(find.text('1 / 6'), findsOneWidget);

    await tester.fling(find.byType(PageView), const Offset(-320, 0), 1100);
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('3 / 6'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);

    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('3 / 6'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous page'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
  });

  testWidgets('RTL taps and keys mirror direction', (tester) async {
    await _setSize(tester, const Size(390, 800));
    await tester.pumpWidget(
      _app(MangaReaderScreen(title: 'RTL', pages: _pages())),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);

    await _tapReader(tester, const Offset(30, 350));
    expect(find.text('2 / 6'), findsOneWidget);
    await _tapReader(tester, const Offset(360, 350));
    expect(find.text('1 / 6'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
  });

  testWidgets('vertical pages and long strips switch modes keeping the page', (
    tester,
  ) async {
    await _setSize(tester, const Size(390, 800));
    await tester.pumpWidget(
      _app(
        MangaReaderScreen(
          title: 'Modes',
          pages: _pages(),
          initialMode: ReadingMode.pagedVertical,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);

    await _selectMode(tester, 'Webtoon with gaps');
    expect(find.text('1 / 6'), findsOneWidget);
    expect(find.byType(ReaderStrip), findsOneWidget);
    expect(tester.widget<ReaderStrip>(find.byType(ReaderStrip)).gap, 12);
    await tester.fling(find.byType(ListView), const Offset(0, -500), 900);
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);

    await _selectMode(tester, 'Webtoon');
    expect(tester.widget<ReaderStrip>(find.byType(ReaderStrip)).gap, 0);
    expect(find.text('2 / 6'), findsOneWidget);

    await _selectMode(tester, 'Left to right');
    expect(find.text('2 / 6'), findsOneWidget);
    expect(find.byType(PageView), findsOneWidget);
  });

  testWidgets('tap zones toggle controls and double tap zooms', (tester) async {
    await _setSize(tester, const Size(390, 800));
    await tester.pumpWidget(
      _app(
        MangaReaderScreen(
          title: 'Zones',
          pages: _pages(),
          initialMode: ReadingMode.pagedLtr,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _tapReader(tester, const Offset(195, 350));
    expect(find.text('1 / 6'), findsNothing);
    await _tapReader(tester, const Offset(195, 350));
    expect(find.text('1 / 6'), findsOneWidget);

    Future<void> doubleTap() async {
      await tester.tapAt(const Offset(195, 350));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(const Offset(195, 350));
      await tester.pumpAndSettle();
    }

    double scale() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();

    await doubleTap();
    expect(scale(), greaterThan(1));
    expect(find.text('1 / 6'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);

    await doubleTap();
    expect(scale(), closeTo(1, 0.001));
  });

  testWidgets('restores the initial page and reading mode', (tester) async {
    await _setSize(tester, const Size(390, 800));
    await tester.pumpWidget(
      _app(
        MangaReaderScreen(
          title: 'Restore',
          pages: _pages(),
          initialPage: 3,
          initialMode: ReadingMode.longStrip,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('4 / 6'), findsOneWidget);
    expect(find.byType(ReaderStrip), findsOneWidget);
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrollable.position.pixels, greaterThan(0));

    await _selectMode(tester, 'Right to left (manga)');
    expect(find.text('4 / 6'), findsOneWidget);
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 3);
  });

  testWidgets('denied pages retry only after folder access is renewed', (
    tester,
  ) async {
    var reads = 0;
    var allowed = false;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: MangaImagePage(
            loadBytes: () async {
              reads++;
              if (!allowed) {
                throw PlatformException(
                  code: 'access_denied',
                  message: 'private-path',
                );
              }
              return testPngBytes;
            },
            reconnect: () async => allowed,
            semanticLabel: 'Page 1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('private-path'), findsNothing);
    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    allowed = true;
    await tester.tap(find.text('Reconnect'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('image load errors show Retry and recover', (tester) async {
    await _setSize(tester, const Size(390, 800));
    var attempts = 0;
    Future<Uint8List> load() async {
      attempts++;
      if (attempts == 1) throw StateError('network-free image failure');
      return testPngBytes;
    }

    final pages = [
      ReaderPage(
        aspectRatio: 1,
        builder: (context) =>
            MangaImagePage(loadBytes: load, semanticLabel: 'Page 1'),
      ),
    ];
    await tester.pumpWidget(
      _app(MangaReaderScreen(title: 'Image error', pages: pages)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Page failed to load'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Page failed to load'), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets(
    'decoder rejection evicts the page and Retry reads a repaired document',
    (tester) async {
      final documents = _PageDocument();
      final loader = MangaPageLoader(documents: documents);
      addTearDown(loader.dispose);
      final page = MangaPage.image(source: 'content://library/secret.png');
      await loader.prefetchPages([page]);
      expect(loader.peek(page), isNotNull);
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: MangaImagePage(
              loadBytes: () => loader.load(page),
              retryBytes: () => loader.retry(page),
              onDecodeError: (bytes) => loader.reject(page, bytes),
              peekBytes: () => loader.peek(page),
              semanticLabel: 'Page',
            ),
          ),
        ),
      );
      Future<void> pumpCodecUntil(bool Function() done) async {
        for (var i = 0; i < 50 && !done(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
      }

      await pumpCodecUntil(() => find.text('Retry').evaluate().isNotEmpty);
      expect(loader.peek(page), isNull);
      await AppLog.flush();
      final failure = AppLog.recent.lastWhere(
        (record) => record.event == 'manga.page.failed',
      );
      expect(failure.data?['stage'], 'decode');
      expect(failure.data?['reason'], 'malformed');
      expect(failure.data?['operation'], 'readPage');
      documents.bytes = buildPng(width: 2, height: 3);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      bool painted() => tester
          .widgetList<RawImage>(find.byType(RawImage))
          .any((image) => image.image?.width == 2);
      await pumpCodecUntil(painted);
      expect(painted(), isTrue);
      expect(documents.reads, 2);
      expect(loader.peek(page), documents.bytes);
      expect(find.text('Retry'), findsNothing);
    },
  );

  testWidgets('Back button and Escape return to the previous screen', (
    tester,
  ) async {
    await _setSize(tester, const Size(390, 800));
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        MangaReaderScreen(title: 'Back', pages: _pages()),
                  ),
                ),
                child: const Text('Open reader'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open reader'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);
    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();
    expect(find.text('Open reader'), findsOneWidget);

    await tester.tap(find.text('Open reader'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Open reader'), findsOneWidget);
  });

  for (final size in const [Size(320, 640), Size(390, 800), Size(800, 360)]) {
    testWidgets(
      'reader stays usable without overflow at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        await _setSize(tester, size);
        await tester.pumpWidget(
          _app(
            MangaReaderScreen(
              title: 'Responsive reader with a long title',
              pages: _pages(),
              initialPage: 1,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('2 / 6'), findsOneWidget);
        await _tapReader(tester, Offset(size.width / 2, size.height / 2));
        expect(find.text('2 / 6'), findsNothing);
        await _tapReader(tester, Offset(size.width / 2, size.height / 2));
        expect(find.text('2 / 6'), findsOneWidget);
        await _selectMode(tester, 'Webtoon with gaps');
        expect(find.text('2 / 6'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scale in const [1.3, 2.0]) {
    testWidgets('reader supports text scale $scale on a 320x640 phone', (
      tester,
    ) async {
      await _setSize(tester, const Size(320, 640));
      await tester.pumpWidget(
        _app(
          MangaReaderScreen(title: 'Scaled', pages: _pages()),
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 / 6'), findsOneWidget);
      await _selectMode(tester, 'Left to right');
      expect(find.text('1 / 6'), findsOneWidget);
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('reduced motion keeps reader interactions functional', (
    tester,
  ) async {
    await _setSize(tester, const Size(390, 800));
    await tester.pumpWidget(
      _app(
        MangaReaderScreen(title: 'Reduced', pages: _pages()),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();
    await _tapReader(tester, const Offset(30, 350));
    expect(find.text('2 / 6'), findsOneWidget);
    await _tapReader(tester, const Offset(195, 350));
    expect(find.text('2 / 6'), findsNothing);
    await _tapReader(tester, const Offset(195, 350));
    expect(tester.takeException(), isNull);
  });

  testWidgets('strip reflow keeps the visible page and intra-page offset', (
    tester,
  ) async {
    await _setSize(tester, const Size(390, 800));
    var aspects = List<double>.filled(4, .72);
    final reported = <int>[];
    late StateSetter rebuild;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return ReaderStrip(
              pages: [
                for (var i = 0; i < aspects.length; i++)
                  ReaderPage(
                    aspectRatio: aspects[i],
                    builder: (context) => Center(child: Text('Page ${i + 1}')),
                  ),
              ],
              page: 0,
              gap: 0,
              onPageChanged: reported.add,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    const oldHeight = 390 / .72;
    scrollable.position.jumpTo(oldHeight * 2 + 120);
    await tester.pump();
    expect(reported.last, 2);
    final fraction = 120 / oldHeight;

    rebuild(() {
      aspects = List<double>.filled(4, .5);
    });
    await tester.pump();
    await tester.pumpAndSettle();

    const newHeight = 390 / .5;
    final expected = newHeight * 2 + fraction * newHeight;
    expect(scrollable.position.pixels, closeTo(expected, 2));
    expect(reported.last, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('double tap zoom uses the page intrinsic geometry', (
    tester,
  ) async {
    await _setSize(tester, const Size(390, 800));
    final pages = [
      ReaderPage(
        aspectRatio: 0.3,
        builder: (context) => const ColoredBox(color: Color(0xff333333)),
      ),
    ];
    await tester.pumpWidget(
      _app(
        MangaReaderScreen(
          title: 'Tall',
          pages: pages,
          initialMode: ReadingMode.pagedLtr,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(195, 350));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(const Offset(195, 350));
    await tester.pumpAndSettle();
    final scale = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    expect(
      scale,
      closeTo(
        readerDoubleTapScale(viewportAspect: 390 / 800, pageAspect: 0.3),
        0.001,
      ),
    );
  });

  testWidgets('end of chapter shows next chapter and finish actions', (
    tester,
  ) async {
    await _setSize(tester, const Size(390, 800));
    var nextTaps = 0;
    var finishTaps = 0;
    Widget screen({bool last = false, bool completed = false}) =>
        MangaReaderScreen(
          title: 'End',
          pages: _pages(count: 2),
          initialPage: 1,
          initialMode: ReadingMode.pagedLtr,
          onNextChapter: last ? null : () => nextTaps++,
          onFinishManga: last ? () => finishTaps++ : null,
          isLastChapter: last,
          isCompleted: completed,
        );

    await tester.pumpWidget(_app(screen()));
    await tester.pumpAndSettle();
    expect(find.text('Next chapter'), findsOneWidget);
    await tester.tap(find.text('Next chapter'));
    await tester.pumpAndSettle();
    expect(nextTaps, 1);
    expect(find.text('Finish'), findsNothing);

    await tester.pumpWidget(_app(screen(last: true)));
    await tester.pumpAndSettle();
    expect(find.text('Finish'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(finishTaps, 1);

    await tester.pumpWidget(_app(screen(last: true, completed: true)));
    await tester.pumpAndSettle();
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Finish'), findsNothing);
  });

  testWidgets(
    'reader overlay exposes an obvious chapters button and chapter info',
    (tester) async {
      for (final size in const [Size(320, 640), Size(800, 360)]) {
        await _setSize(tester, size);
        var chosen = 0;
        await tester.pumpWidget(
          _app(
            MangaReaderScreen(
              title: 'Responsive reader with a long title',
              chapterTitle: 'Chapter 022',
              chapterIndex: 1,
              chapterCount: 10,
              pages: _pages(),
              onChooseChapter: () => chosen++,
            ),
            textScale: 2.0,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('reader-chapters-button')),
          findsOneWidget,
        );
        expect(find.text('Chapters'), findsOneWidget);
        expect(find.text('Chapter 2 of 10'), findsOneWidget);
        expect(find.textContaining('2/10'), findsNothing);
        expect(find.textContaining('Chapter 022'), findsNothing);
        final button = find.byKey(const ValueKey('reader-chapters-button'));
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        await tester.tap(button);
        expect(chosen, 1);
        expect(tester.takeException(), isNull, reason: '$size overflowed');
      }
    },
  );

  testWidgets(
    'reader header keeps a single chapter label and preserves page progress',
    (tester) async {
      await _setSize(tester, const Size(390, 800));
      await tester.pumpWidget(
        _app(
          MangaReaderScreen(
            title: 'A long manga title that never duplicates its chapter label',
            chapterTitle: 'Prologue',
            chapterIndex: 1,
            chapterCount: 12,
            pages: _pages(),
          ),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Prologue · Chapter 2 of 12'), findsOneWidget);
      expect(find.text('1 / 6'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _app(
          MangaReaderScreen(
            title: 'Untitled chapter',
            chapterTitle: '',
            chapterIndex: 0,
            chapterCount: 3,
            pages: _pages(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chapter 1 of 3'), findsOneWidget);
      expect(find.text('1 / 6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'chapter sheet highlights current chapter, shows progress and quick nav',
    (tester) async {
      await _setSize(tester, const Size(390, 800));
      final manga = Manga()
        ..title = 'Sheet'
        ..chapters = [
          for (var index = 0; index < 3; index++)
            MangaChapter.from(
              title: 'Ch ${index + 1}',
              source: '/lib/Ch ${index + 1}',
              stableKey: 'folder:Ch ${index + 1}',
              pages: [
                for (var page = 0; page < index + 2; page++)
                  MangaPage.image(source: '/lib/Ch ${index + 1}/$page.jpg'),
              ],
            ),
        ]
        ..currentChapterKey = 'folder:Ch 2'
        ..currentChapter = 1
        ..currentPage = 1
        ..lastReadAt = DateTime(2026, 1, 1);
      int? selected;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () async {
                    selected = await showMangaChapterSheet(
                      context,
                      manga,
                      currentChapter: 1,
                    );
                  },
                  child: const Text('Open sheet'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open sheet'));
      await tester.pumpAndSettle();
      final currentTile = find.ancestor(
        of: find.text('Ch 2'),
        matching: find.byType(ListTile),
      );
      expect(tester.widget<ListTile>(currentTile).selected, isTrue);
      expect(
        find.descendant(
          of: currentTile,
          matching: find.byIcon(AppIcons.chapters),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(AppIcons.fileFormat), findsNothing);
      expect(find.textContaining('Saved page 2'), findsOneWidget);
      final previous = find.byKey(const ValueKey('manga-chapter-previous'));
      final next = find.byKey(const ValueKey('manga-chapter-next'));
      expect(previous, findsOneWidget);
      expect(next, findsOneWidget);
      final previousRect = tester.getRect(previous);
      final nextRect = tester.getRect(next);
      expect(previousRect.width, closeTo(nextRect.width, 0.01));
      expect(previousRect.height, greaterThanOrEqualTo(48));
      expect(nextRect.height, greaterThanOrEqualTo(48));
      expect(previousRect.top, closeTo(nextRect.top, 0.01));
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(selected, 2);
    },
  );

  testWidgets('strip mode exposes the end action after the last page', (
    tester,
  ) async {
    await _setSize(tester, const Size(390, 800));
    await tester.pumpWidget(
      _app(
        MangaReaderScreen(
          title: 'Strip end',
          pages: _pages(count: 2),
          initialMode: ReadingMode.longStrip,
          onNextChapter: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('Next chapter'), findsOneWidget);
  });
}
