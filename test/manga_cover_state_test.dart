import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/cover_image.dart';
import 'package:nekaido_pre/widgets/manga_cover.dart';

import 'manga_test_support.dart';

Widget _host(MangaCover cover) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Center(child: SizedBox(width: 120, height: 180, child: cover)),
  ),
);

Future<void> _waitForImage(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
    if (find.byKey(const ValueKey('manga-cover-loading')).evaluate().isEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

Manga _manga({
  String title = 'Series',
  String? coverPath,
  String? metadataCoverPath,
  String? sourceKey,
}) => Manga()
  ..id = 1
  ..sourceKey = '/library::Series'
  ..title = title
  ..coverCachePath = coverPath
  ..metadataCoverCachePath = metadataCoverPath
  ..coverSourceKey = sourceKey;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('resolves explicit cover states, origin, cache flag and focus', () {
    final dir = Directory.systemTemp.createTempSync('hialyth_cover_state_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/cover.png')
      ..writeAsBytesSync(buildPng(width: 120, height: 180));
    final missingPath = '${dir.path}/gone.png';

    final missing = MangaCoverCache.resolveState(_manga());
    expect(missing.status, MangaCoverStatus.missing);
    expect(missing.origin, MangaCoverOrigin.none);
    expect(missing.hasCachedFile, isFalse);

    final missingFile = MangaCoverCache.resolveState(
      _manga(coverPath: missingPath, sourceKey: 'archive:Series.cbz#p1'),
    );
    expect(missingFile.status, MangaCoverStatus.error);
    expect(missingFile.failure, MangaCoverFailure.fileMissing);
    expect(missingFile.hasCachedFile, isFalse);
    expect(missingFile.origin, MangaCoverOrigin.scanned);

    final cached = MangaCoverCache.resolveState(
      _manga(coverPath: file.path, sourceKey: 'image:Series/cover.png'),
    );
    expect(cached.status, MangaCoverStatus.loading);
    expect(cached.origin, MangaCoverOrigin.scanned);
    expect(cached.hasCachedFile, isTrue);
    expect(cached.path, file.path);
    expect(cached.focus, MangaCoverFocus.left);

    final manualCenter = MangaCoverCache.resolveState(
      _manga(coverPath: file.path, sourceKey: 'manual:center'),
    );
    expect(manualCenter.origin, MangaCoverOrigin.manual);
    expect(manualCenter.focus, MangaCoverFocus.center);
    expect(MangaCoverCache.isManualCoverSourceKey('manual'), isTrue);
    expect(MangaCoverCache.isManualCoverSourceKey('manual:right'), isTrue);
    expect(MangaCoverCache.isManualCoverSourceKey('archive:x'), isFalse);
    expect(MangaCoverCache.manualSourceKeyFor(MangaCoverFocus.left), 'manual');
    expect(
      MangaCoverCache.manualSourceKeyFor(MangaCoverFocus.center),
      'manual:center',
    );
    expect(
      MangaCoverCache.manualSourceKeyFor(MangaCoverFocus.right),
      'manual:right',
    );

    final fallback = MangaCoverCache.resolveState(
      _manga(
        coverPath: missingPath,
        metadataCoverPath: file.path,
        sourceKey: 'manual:right',
      ),
    );
    expect(fallback.status, MangaCoverStatus.loading);
    expect(fallback.origin, MangaCoverOrigin.metadata);
    expect(fallback.path, file.path);
    expect(fallback.focus, MangaCoverFocus.left);
    expect(fallback.hasCachedFile, isTrue);

    final missingMetadata = MangaCoverCache.resolveState(
      _manga(metadataCoverPath: missingPath),
    );
    expect(missingMetadata.status, MangaCoverStatus.error);
    expect(missingMetadata.failure, MangaCoverFailure.fileMissing);
    expect(missingMetadata.origin, MangaCoverOrigin.metadata);

    final dims = MangaCoverCache.probeDimensionsSync(file.path);
    expect(dims!.width, 120);
    expect(dims.height, 180);
    expect(
      () => MangaCoverCache.probeDimensionsSync(missingPath),
      throwsA(isA<FileSystemException>()),
    );
  });

  test(
    'async cover probe matches sync parsing, caches by stat and refreshes',
    () async {
      final dir = Directory.systemTemp.createTempSync('hialyth_cover_async_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/cover.png')
        ..writeAsBytesSync(buildPng(width: 120, height: 180));
      final sync = MangaCoverCache.probeDimensionsSync(file.path)!;
      final first = await MangaCoverCache.probeDimensionsAsync(file.path);
      expect(first!.width, sync.width);
      expect(first.height, sync.height);
      final cached = await MangaCoverCache.probeDimensionsAsync(file.path);
      expect(cached!.width, 120);
      expect(cached.height, 180);

      file
        ..writeAsBytesSync(buildPng(width: 240, height: 360))
        ..setLastModifiedSync(DateTime.utc(2026, 2, 2));
      final refreshed = await MangaCoverCache.probeDimensionsAsync(file.path);
      expect(refreshed!.width, 240);
      expect(refreshed.height, 360);

      file.writeAsBytesSync([1, 2, 3, 4]);
      expect(await MangaCoverCache.probeDimensionsAsync(file.path), isNull);
      await expectLater(
        MangaCoverCache.probeDimensionsAsync('${dir.path}/gone.png'),
        throwsA(isA<FileSystemException>()),
      );
    },
  );

  testWidgets(
    'cached cover reports loading before asynchronous dimensions resolve',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync(
        'hialyth_cover_async_ui_',
      );
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/cover.png')
        ..writeAsBytesSync(buildPng(width: 300, height: 200));
      final states = <MangaCoverState>[];
      await tester.pumpWidget(
        _host(
          MangaCover(
            manga: _manga(coverPath: file.path, sourceKey: 'image:cover.png'),
            onStateChanged: states.add,
          ),
        ),
      );
      expect(states, isNotEmpty);
      expect(states.first.status, MangaCoverStatus.loading);
      expect(states.first.dimensions, isNull);

      await _waitForImage(tester);
      expect(states.last.status, MangaCoverStatus.ready);
      expect(states.last.dimensions?.width, 300);
      expect(states.last.dimensions?.height, 200);
    },
  );

  test('decodes enough resolution for landscape front-half crops', () {
    const frame = BoxConstraints.tightFor(width: 120, height: 180);
    final spread = coverDecodeBoxForAspect(frame, 1, 1.5);
    expect(spread.height, greaterThanOrEqualTo(180));
    expect(spread.width, greaterThanOrEqualTo(240));
    final portrait = coverDecodeBoxForAspect(frame, 1, 2 / 3);
    expect(portrait.width, greaterThanOrEqualTo(120));
    expect(portrait.height, greaterThanOrEqualTo(180));
    final tall = coverDecodeBoxForAspect(frame, 1, 0.4);
    expect(tall.width, greaterThanOrEqualTo(120));
    expect(tall.height, greaterThanOrEqualTo(300));
  });

  testWidgets('rescan restores a missing cover at the same path', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('hialyth_rescan_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/generated.cover');
    Widget library([DateTime? lastScan]) => _host(
      MangaCover(
        lastScan: lastScan,
        manga: _manga(coverPath: file.path, sourceKey: 'image:cover.png'),
      ),
    );
    await tester.pumpWidget(library());
    final original = tester.state(find.byType(MangaCover));
    expect(find.byKey(const ValueKey('manga-cover-error')), findsOneWidget);
    file.writeAsBytesSync(buildPng(width: 120, height: 180));
    await tester.pumpWidget(library(DateTime(2026)));
    await _waitForImage(tester);
    expect(tester.state(find.byType(MangaCover)), same(original));
    expect(find.byKey(const ValueKey('manga-cover-error')), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('a new scan retries a failed decode at a stable path', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('hialyth_decode_retry_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/generated.cover')..writeAsBytesSync([1, 2]);
    final manga = _manga(coverPath: file.path, sourceKey: 'image:cover.png');
    final states = <MangaCoverState>[];
    Widget library(int scan) => _host(
      MangaCover(
        manga: manga,
        lastScan: DateTime(2026, 1, scan),
        onStateChanged: states.add,
      ),
    );
    await tester.pumpWidget(library(1));
    await _waitForImage(tester);
    expect(states.last.failure, MangaCoverFailure.decodeFailed);
    file.writeAsBytesSync(buildPng(width: 120, height: 180));
    await tester.pumpWidget(library(1));
    expect(find.byKey(const ValueKey('manga-cover-error')), findsOneWidget);
    await tester.pumpWidget(library(2));
    await _waitForImage(tester);
    expect(states.last.isReady, isTrue);
  });

  testWidgets('missing covers show a monogram instead of an error', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(_host(MangaCover(manga: _manga())));
      await tester.pump();
      expect(find.byKey(const ValueKey('manga-cover-missing')), findsOneWidget);
      expect(find.byKey(const ValueKey('manga-cover-loading')), findsNothing);
      expect(find.byKey(const ValueKey('manga-cover-error')), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(find.text('S'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('No cover')), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'cached covers pass through loading to ready and keep alignment',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('hialyth_cover_ui_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/spread.png')
        ..writeAsBytesSync(buildPng(width: 300, height: 200));
      final manga = _manga(coverPath: file.path, sourceKey: 'manual');
      final states = <MangaCoverState>[];
      await tester.pumpWidget(
        _host(MangaCover(manga: manga, onStateChanged: states.add)),
      );
      expect(find.byKey(const ValueKey('manga-cover-loading')), findsOneWidget);
      expect(find.byKey(const ValueKey('manga-cover-missing')), findsNothing);
      expect(find.byKey(const ValueKey('manga-cover-error')), findsNothing);

      await _waitForImage(tester);
      expect(find.byKey(const ValueKey('manga-cover-loading')), findsNothing);
      expect(find.byKey(const ValueKey('manga-cover-error')), findsNothing);
      expect(states.first.isLoading, isTrue);
      expect(states.first.hasCachedFile, isTrue);
      expect(states.last.isReady, isTrue);
      expect(states.last.hasCachedFile, isTrue);
      expect(states.last.dimensions?.width, 300);
      expect(states.last.dimensions?.height, 200);
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.alignment, Alignment.centerLeft);
      final resize = image.image as ResizeImage;
      expect(resize.width, greaterThanOrEqualTo(240));
      final fileImage = resize.imageProvider as FileImage;
      expect(fileImage.file.path, file.path);
    },
  );

  testWidgets(
    'landscape focus chooses center or right crop and portrait stays centered',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('hialyth_cover_focus_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final spread = File('${dir.path}/spread.png')
        ..writeAsBytesSync(buildPng(width: 300, height: 200));
      final portrait = File('${dir.path}/portrait.png')
        ..writeAsBytesSync(buildPng(width: 120, height: 180));

      for (final entry in const [
        ('manual:center', Alignment.center),
        ('manual:right', Alignment.centerRight),
      ]) {
        await tester.pumpWidget(
          _host(
            MangaCover(
              manga: _manga(coverPath: spread.path, sourceKey: entry.$1),
            ),
          ),
        );
        await _waitForImage(tester);
        expect(tester.widget<Image>(find.byType(Image)).alignment, entry.$2);
      }

      await tester.pumpWidget(
        _host(
          MangaCover(
            manga: _manga(coverPath: portrait.path, sourceKey: 'manual:right'),
          ),
        ),
      );
      await _waitForImage(tester);
      expect(
        tester.widget<Image>(find.byType(Image)).alignment,
        Alignment.center,
      );
    },
  );

  testWidgets('missing cached file and decode errors use the error state', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('hialyth_cover_error_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final corrupt = File('${dir.path}/corrupt.png')
      ..writeAsBytesSync([1, 2, 3, 4]);

    await tester.pumpWidget(
      _host(
        MangaCover(
          manga: _manga(
            coverPath: '${dir.path}/gone.png',
            sourceKey: 'archive:Series.cbz#p1',
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('manga-cover-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('manga-cover-missing')), findsNothing);
    expect(find.byKey(const ValueKey('manga-cover-loading')), findsNothing);

    await tester.pumpWidget(
      _host(
        MangaCover(
          manga: _manga(
            coverPath: corrupt.path,
            sourceKey: 'image:Series/cover.png',
          ),
        ),
      ),
    );
    await _waitForImage(tester);
    expect(find.byKey(const ValueKey('manga-cover-error')), findsOneWidget);
    expect(find.byKey(const ValueKey('manga-cover-missing')), findsNothing);
    expect(find.byKey(const ValueKey('manga-cover-loading')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final viewport in const [Size(390, 800), Size(320, 640)]) {
    testWidgets(
      'cover states keep the 2:3 frame at ${viewport.width.toInt()}x${viewport.height.toInt()}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = viewport;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final dir = Directory.systemTemp.createTempSync('hialyth_cover_frame_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final file = File('${dir.path}/cover.png')
          ..writeAsBytesSync(buildPng(width: 200, height: 300));
        final cardWidth = (viewport.width - 32 - 8) / 2;
        final frame = Size(cardWidth, cardWidth * 1.5);
        Future<void> show(MangaCover cover) => tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: frame.width,
                  height: frame.height,
                  child: cover,
                ),
              ),
            ),
          ),
        );

        await show(MangaCover(manga: _manga()));
        expect(
          find.byKey(const ValueKey('manga-cover-missing')),
          findsOneWidget,
        );
        expect(tester.getSize(find.byType(MangaCover)), frame);

        await show(
          MangaCover(manga: _manga(coverPath: '${dir.path}/gone.png')),
        );
        expect(find.byKey(const ValueKey('manga-cover-error')), findsOneWidget);
        expect(find.byKey(const ValueKey('manga-cover-missing')), findsNothing);
        expect(tester.getSize(find.byType(MangaCover)), frame);

        await show(MangaCover(manga: _manga(coverPath: file.path)));
        expect(
          find.byKey(const ValueKey('manga-cover-loading')),
          findsOneWidget,
        );
        expect(tester.getSize(find.byType(MangaCover)), frame);
        await _waitForImage(tester);
        expect(find.byKey(const ValueKey('manga-cover-loading')), findsNothing);
        expect(find.byKey(const ValueKey('manga-cover-error')), findsNothing);
        expect(find.byType(Image), findsOneWidget);
        expect(tester.getSize(find.byType(MangaCover)), frame);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
