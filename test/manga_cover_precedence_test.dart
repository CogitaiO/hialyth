import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/manga_cover.dart';

import 'manga_test_support.dart';

Manga _manga({String? coverPath, String? metadataPath, String? sourceKey}) =>
    Manga()
      ..id = 1
      ..sourceKey = '/library::Series'
      ..title = 'Series'
      ..coverCachePath = coverPath
      ..metadataCoverCachePath = metadataPath
      ..coverSourceKey = sourceKey;

Widget _host(MangaCover cover) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Center(child: SizedBox(width: 120, height: 180, child: cover)),
  ),
);

String? _displayedCoverPath(WidgetTester tester) {
  for (final image in tester.widgetList<Image>(find.byType(Image))) {
    final provider = switch (image.image) {
      ResizeImage(:final imageProvider) => imageProvider,
      final source => source,
    };
    if (provider is FileImage) return provider.file.path;
  }
  return null;
}

Future<void> _waitForCoverPath(
  WidgetTester tester,
  String expected,
  List<MangaCoverState> states,
) async {
  for (var i = 0; i < 100; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
    if (states.isNotEmpty &&
        states.last.isReady &&
        _displayedCoverPath(tester) == expected) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('manual cover wins, then valid metadata cache, then scanned cover', () {
    final dir = Directory.systemTemp.createTempSync('hialyth_cover_order_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final manual = File('${dir.path}/manual.png')
      ..writeAsBytesSync(buildPng(width: 10, height: 15));
    final metadata = File('${dir.path}/metadata.png')
      ..writeAsBytesSync(buildPng(width: 20, height: 30));
    final scanned = File('${dir.path}/scanned.png')
      ..writeAsBytesSync(buildPng(width: 30, height: 45));

    final withManual = MangaCoverCache.resolveState(
      _manga(
        coverPath: manual.path,
        metadataPath: metadata.path,
        sourceKey: 'manual:right',
      ),
    );
    expect(withManual.status, MangaCoverStatus.loading);
    expect(withManual.origin, MangaCoverOrigin.manual);
    expect(withManual.path, manual.path);
    expect(withManual.focus, MangaCoverFocus.right);
    expect(withManual.hasCachedFile, isTrue);

    final metadataOverScanned = MangaCoverCache.resolveState(
      _manga(
        coverPath: scanned.path,
        metadataPath: metadata.path,
        sourceKey: 'image:cover.png',
      ),
    );
    expect(metadataOverScanned.origin, MangaCoverOrigin.metadata);
    expect(metadataOverScanned.path, metadata.path);
    expect(metadataOverScanned.focus, MangaCoverFocus.left);

    final scannedOnly = MangaCoverCache.resolveState(
      _manga(coverPath: scanned.path, sourceKey: 'image:cover.png'),
    );
    expect(scannedOnly.origin, MangaCoverOrigin.scanned);
    expect(scannedOnly.path, scanned.path);

    final missingManual = MangaCoverCache.resolveState(
      _manga(
        coverPath: '${dir.path}/missing.png',
        metadataPath: metadata.path,
        sourceKey: 'manual',
      ),
    );
    expect(missingManual.origin, MangaCoverOrigin.metadata);
    expect(missingManual.path, metadata.path);
  });

  test('bad cached cover bytes fall through to a valid local cover', () {
    final dir = Directory.systemTemp.createTempSync('hialyth_cover_bad_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bad = File('${dir.path}/bad.cover')..writeAsBytesSync([1, 2, 3]);
    final metadata = File('${dir.path}/metadata.png')
      ..writeAsBytesSync(buildPng(width: 20, height: 30));
    final scanned = File('${dir.path}/scanned.png')
      ..writeAsBytesSync(buildPng(width: 30, height: 45));

    final badMetadata = MangaCoverCache.resolveState(
      _manga(
        coverPath: scanned.path,
        metadataPath: bad.path,
        sourceKey: 'image:cover.png',
      ),
    );
    expect(badMetadata.origin, MangaCoverOrigin.scanned);
    expect(badMetadata.path, scanned.path);

    final badManual = MangaCoverCache.resolveState(
      _manga(
        coverPath: bad.path,
        metadataPath: metadata.path,
        sourceKey: 'manual',
      ),
    );
    expect(badManual.origin, MangaCoverOrigin.metadata);
    expect(badManual.path, metadata.path);
  });

  testWidgets('malformed metadata cache does not hide the scanned cover', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('hialyth_cover_w_bad_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bad = File('${dir.path}/bad.cover')..writeAsBytesSync([1, 2, 3]);
    final scanned = File('${dir.path}/scanned.png')
      ..writeAsBytesSync(buildPng(width: 120, height: 180));
    final states = <MangaCoverState>[];
    await tester.pumpWidget(
      _host(
        MangaCover(
          manga: _manga(
            coverPath: scanned.path,
            metadataPath: bad.path,
            sourceKey: 'image:cover.png',
          ),
          onStateChanged: states.add,
        ),
      ),
    );
    await _waitForCoverPath(tester, scanned.path, states);
    expect(find.byKey(const ValueKey('manga-cover-error')), findsNothing);
    expect(_displayedCoverPath(tester), scanned.path);
    expect(states.last.status, MangaCoverStatus.ready);
    expect(states.last.origin, MangaCoverOrigin.scanned);
    expect(states.last.path, scanned.path);
  });

  testWidgets('decode failure in metadata cache falls back to scanned cover', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('hialyth_cover_w_dec_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // Keep the complete PNG header so the probe succeeds, but omit image data
    // so actual decoding fails and exercises the widget fallback.
    final corrupt = buildPng(width: 120, height: 180).sublist(0, 33);
    final bad = File('${dir.path}/bad.png')..writeAsBytesSync(corrupt);
    final scanned = File('${dir.path}/scanned.png')
      ..writeAsBytesSync(buildPng(width: 120, height: 180));
    final states = <MangaCoverState>[];
    await tester.pumpWidget(
      _host(
        MangaCover(
          manga: _manga(
            coverPath: scanned.path,
            metadataPath: bad.path,
            sourceKey: 'image:cover.png',
          ),
          onStateChanged: states.add,
        ),
      ),
    );
    await _waitForCoverPath(tester, scanned.path, states);
    expect(_displayedCoverPath(tester), scanned.path);
    expect(find.byKey(const ValueKey('manga-cover-error')), findsNothing);
    expect(states.last.status, MangaCoverStatus.ready);
    expect(states.last.origin, MangaCoverOrigin.scanned);
    expect(states.last.path, scanned.path);
  });
}
