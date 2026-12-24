import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/library/media_library_shell.dart';
import 'package:nekaido_pre/presentation/library_screen.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _UnusedAnimeRepository extends Fake implements AnimeRepository {}

Future<({ProviderContainer container, SharedPreferences prefs})> _mountShell(
  WidgetTester tester, {
  Map<String, Object> prefValues = const {},
  Size size = const Size(390, 800),
  double textScale = 1.0,
  bool disableAnimations = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const windowManager = MethodChannel('window_manager');
  messenger.setMockMethodCallHandler(windowManager, (call) async {
    return ['isMaximized', 'isFullScreen', 'isAlwaysOnTop'].contains(call.method)
        ? false
        : null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(windowManager, null),
  );

  SharedPreferences.setMockInitialValues({
    'has_seen_vpn_warning': true,
    ...prefValues,
  });
  final prefs = await SharedPreferences.getInstance();
  final repo = MemoryMangaRepository();
  final coverDir = Directory.systemTemp.createTempSync('hialyth_shell_cover_');
  addTearDown(() => coverDir.delete(recursive: true));
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      libraryProvider.overrideWith((ref) => Stream.value(<Anime>[])),
      scannerProvider.overrideWithValue(
        FileDiscoveryService(_UnusedAnimeRepository()),
      ),
      mangaRepoProvider.overrideWithValue(repo),
      mangaCoverDirectoryProvider.overrideWithValue(coverDir),
      mangaFolderPickerProvider.overrideWithValue(() async => null),
    ],
  );
  addTearDown(container.dispose);

  Widget app() => UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: const MediaLibraryShell(),
    ),
  );
  await tester.pumpWidget(app());
  await tester.pumpAndSettle();
  return (container: container, prefs: prefs);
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

  testWidgets(
    'Anime | Manga switch preserves mode in prefs and uses IndexedStack',
    (tester) async {
      final mounted = await _mountShell(tester);
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(find.byType(MangaLibraryScreen), findsNothing);
      expect(
        find.byType(MangaLibraryScreen, skipOffstage: false),
        findsOneWidget,
      );
      var stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(stack.index, 0);
      expect(stack.children, hasLength(2));

      for (final key in const ['media-mode-anime', 'media-mode-manga']) {
        final size = tester.getSize(find.byKey(ValueKey(key)));
        expect(size.height, greaterThanOrEqualTo(48), reason: key);
        expect(size.width, greaterThanOrEqualTo(48), reason: key);
      }

      final semantics = tester.ensureSemantics();
      try {
        expect(
          tester.getSemantics(find.bySemanticsLabel('Anime')),
          matchesSemantics(
            label: 'Anime',
            isButton: true,
            hasSelectedState: true,
            isSelected: true,
            hasTapAction: true,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: false,
          ),
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel('Manga')),
          matchesSemantics(
            label: 'Manga',
            isButton: true,
            hasSelectedState: true,
            isSelected: false,
            hasTapAction: true,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: false,
          ),
        );
      } finally {
        semantics.dispose();
      }

      await tester.tap(find.text('Manga'));
      await tester.pumpAndSettle();
      expect(mounted.prefs.getString('library_media_mode'), 'manga');
      expect(find.byType(MangaLibraryScreen), findsOneWidget);
      expect(find.byType(LibraryScreen), findsNothing);
      stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(stack.index, 1);

      await tester.tap(find.text('Anime'));
      await tester.pumpAndSettle();
      expect(mounted.prefs.getString('library_media_mode'), 'anime');
      expect(find.byType(LibraryScreen), findsOneWidget);

      // Switching back to Manga persists the new mode in the same key.
      await tester.tap(find.text('Manga'));
      await tester.pumpAndSettle();
      expect(mounted.prefs.getString('library_media_mode'), 'manga');
      expect(find.byType(MangaLibraryScreen), findsOneWidget);
    },
  );

  testWidgets('saved library_media_mode=manga opens the manga tab directly', (
    tester,
  ) async {
    await _mountShell(
      tester,
      prefValues: {'library_media_mode': 'manga'},
    );
    expect(find.byType(MangaLibraryScreen), findsOneWidget);
    expect(find.byType(LibraryScreen), findsNothing);
    expect(
      tester.widget<IndexedStack>(find.byType(IndexedStack)).index,
      1,
    );
  });

  for (final size in const [Size(320, 640), Size(390, 800), Size(800, 360)]) {
    testWidgets(
      'media switch fits and stays 48 dp at ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        await _mountShell(
          tester,
          size: size,
          textScale: size.width == 320 ? 2.0 : 1.0,
        );
        for (final key in const ['media-mode-anime', 'media-mode-manga']) {
          final target = tester.getSize(find.byKey(ValueKey(key)));
          expect(target.height, greaterThanOrEqualTo(48), reason: key);
          expect(target.width, greaterThanOrEqualTo(48), reason: key);
        }
        await tester.tap(find.text('Manga'));
        await tester.pumpAndSettle();
        expect(find.byType(MangaLibraryScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Anime'));
        await tester.pumpAndSettle();
        expect(find.byType(LibraryScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('reduced motion switch keeps both libraries reachable', (
    tester,
  ) async {
    await _mountShell(tester, disableAnimations: true);
    await tester.tap(find.text('Manga'));
    await tester.pumpAndSettle();
    expect(find.byType(MangaLibraryScreen), findsOneWidget);
    await tester.tap(find.text('Anime'));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
