import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga/manga_details_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';
import 'manga_navigation.dart';

class _FailingCoverRepository extends MemoryMangaRepository {
  int attempts = 0;

  @override
  Future<void> setManualCover(
    int id,
    String? path, {
    MangaCoverFocus focus = MangaCoverFocus.left,
  }) async {
    attempts++;
    throw StateError('disk full at /private/path');
  }
}

Manga _manga({String? coverSourceKey}) {
  return Manga()
    ..sourceKey = '/library::Series'
    ..title = 'Series'
    ..rootPath = '/library'
    ..relativePath = 'Series'
    ..coverSourceKey = coverSourceKey
    ..chapters = [
      MangaChapter.from(
        title: 'Ch 1',
        source: '/library/Series/Ch 1',
        stableKey: 'folder:Series/Ch 1',
        pages: [
          MangaPage.image(source: '/library/Series/Ch 1/01.png'),
          MangaPage.image(source: '/library/Series/Ch 1/02.png'),
        ],
      ),
    ];
}

Future<void> _pumpDetails(
  WidgetTester tester, {
  required Manga manga,
  required Directory coverDir,
  required MemoryMangaRepository repository,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
  final prefs = await SharedPreferences.getInstance();
  await tester.runAsync(() async {
    await repository.reconcileScan('/library', [manga]);
  });
  final saved = repository.mangasForTest.single;
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      mangaRepoProvider.overrideWithValue(repository),
      mangaCoverDirectoryProvider.overrideWithValue(coverDir),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MangaDetailsScreen(mangaId: saved.id),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await (FontLoader('packages/iconsax_flutter/FlutterIconsax')..addFont(
          rootBundle.load('packages/iconsax_flutter/fonts/FlutterIconsax.ttf'),
        ))
        .load();
    for (final font in ['Inter', 'JetBrainsMono']) {
      await (FontLoader(
        font,
      )..addFont(rootBundle.load('assets/fonts/$font-Variable.ttf'))).load();
    }
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('hialyth/android_documents'),
          (call) async => null,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('hialyth/android_documents'),
          null,
        );
  });

  testWidgets(
    'cover dialog shows field validation separately from load errors',
    (tester) async {
      final coverDir = Directory.systemTemp.createTempSync(
        'hialyth_cover_feedback_',
      );
      addTearDown(() => coverDir.deleteSync(recursive: true));

      await _pumpDetails(
        tester,
        manga: _manga(),
        coverDir: coverDir,
        repository: MemoryMangaRepository(),
      );
      await tapMangaAction(tester, 'manga-details-more');
      await tester.tap(find.byKey(const ValueKey('manga-set-cover')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('manga-cover-page')),
        '99',
      );
      await tester.tap(find.byKey(const ValueKey('manga-cover-save')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('manga-cover-dialog')), findsOneWidget);
      expect(find.text('Enter a valid page number.'), findsOneWidget);
      expect(find.text('Could not load this cover'), findsNothing);
    },
  );

  testWidgets(
    'cover persistence failure reports a save error, not load error',
    (tester) async {
      final coverDir = Directory.systemTemp.createTempSync(
        'hialyth_cover_feedback_',
      );
      addTearDown(() => coverDir.deleteSync(recursive: true));
      final repository = _FailingCoverRepository();

      await _pumpDetails(
        tester,
        manga: _manga(coverSourceKey: 'manual'),
        coverDir: coverDir,
        repository: repository,
      );
      await tapMangaAction(tester, 'manga-details-more');
      await tester.tap(find.byKey(const ValueKey('manga-set-cover')));
      await tester.pumpAndSettle();

      final reset = find.byKey(const ValueKey('manga-reset-cover'));
      await tester.scrollUntilVisible(
        reset,
        80,
        scrollable: find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(reset);
      await tester.pumpAndSettle();

      expect(repository.attempts, 1);
      expect(
        find.text('Could not save the cover change. Try again.'),
        findsOneWidget,
      );
      expect(find.text('Could not load this cover'), findsNothing);
      expect(find.textContaining('private'), findsNothing);
    },
  );
}
