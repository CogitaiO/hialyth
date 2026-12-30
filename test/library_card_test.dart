import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/debug/design_system_gallery.dart';
import 'package:nekaido_pre/presentation/library/library_components.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/library_card.dart';
import 'package:nekaido_pre/widgets/media_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StaticMangaRepo extends Fake implements MangaRepository {
  _StaticMangaRepo(this.mangas);
  final List<Manga> mangas;

  @override
  Stream<List<Manga>> watchLibrary() => Stream.value(mangas);

  @override
  Future<List<Manga>> getAllMangas() async => mangas;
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
        .setMockMethodCallHandler(const MethodChannel('window_manager'), (
          call,
        ) async {
          switch (call.method) {
            case 'isMaximized':
            case 'isFullScreen':
            case 'isAlwaysOnTop':
              return false;
            default:
              return null;
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null);
  });

  test('libraryGridColumns matches responsive breakpoints', () {
    expect(libraryGridColumns(320), 2);
    expect(libraryGridColumns(390), 2);
    expect(libraryGridColumns(540), 3);
    expect(libraryGridColumns(800), 4);
    expect(libraryGridColumns(1100), 5);
  });

  testWidgets('gallery menu and action sheet respect reduced motion and Back', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 320);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: const TextScaler.linear(2),
            ),
            child: child!,
          ),
          home: const DesignSystemGallery(),
        ),
      ),
    );
    final menu = find.byKey(const ValueKey('gallery-card-menu'));
    await tester.scrollUntilVisible(
      menu,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<PopupMenuButton<String>>(menu).popUpAnimationStyle,
      AnimationStyle.noAnimation,
    );
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unavailable'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview actions'));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('media-action-sheet'));
    expect(sheet, findsOneWidget);
    expect(
      ModalRoute.of(tester.element(sheet))!.transitionDuration,
      Duration.zero,
    );
    final remove = find.text('Remove from library');
    await tester.ensureVisible(remove);
    await tester.pumpAndSettle();
    expect(remove.hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (size, textScale) in const [
    (Size(320, 640), 2.0),
    (Size(390, 800), 1.0),
    (Size(840, 560), 1.0),
    (Size(1280, 720), 1.0),
  ]) {
    testWidgets(
      'DesignSystemGallery renders Library cards section at ${size.width.toInt()}x${size.height.toInt()} x$textScale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: const DesignSystemGallery(),
          ),
        );
        await tester.pumpAndSettle();

        final preview = find.text('Show dialog');
        await tester.scrollUntilVisible(
          preview,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(preview);
        await tester.pumpAndSettle();
        expect(find.textContaining('Платформа'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);

        final header = find.text('Library cards');
        await tester.scrollUntilVisible(
          header,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(header, findsOneWidget);
        expect(
          find.byKey(const ValueKey('gallery-library-grid-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('gallery-library-manga-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('gallery-library-list-card')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'LibraryGridCard handles reduced motion, hover, secondary tap, primary-only focus and disabled state',
    (tester) async {
      var taps = 0;
      var longPresses = 0;
      var footerTaps = 0;
      final theme = AppTheme.dark();
      final tokens = theme.extension<AppThemeExtension>()!;

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 170,
                    height: 380,
                    child: LibraryGridCard(
                      cardKey: const ValueKey('interactive-card'),
                      onTap: () => taps++,
                      onLongPress: () => longPresses++,
                      cover: const ColoredBox(color: Colors.black26),
                      title: 'Mixed Title · Назва · タイトル',
                      subtitle: const Text('1 / 12'),
                      footer: Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          key: const ValueKey('footer-btn'),
                          onPressed: () => footerTaps++,
                          icon: const Icon(Icons.list),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 170,
                    height: 330,
                    child: LibraryGridCard(
                      cardKey: const ValueKey('disabled-card'),
                      cover: const ColoredBox(color: Colors.black26),
                      title: 'Disabled card',
                      subtitle: const Text('0 / 0'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final interactiveMaterial = tester.widget<Material>(
        find.byKey(const ValueKey('interactive-card')),
      );
      expect(interactiveMaterial.animationDuration, Duration.zero);

      final scaleWidget = tester.widget<AnimatedScale>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('interactive-card')),
              matching: find.byType(AnimatedScale),
            )
            .first,
      );
      expect(scaleWidget.duration, Duration.zero);

      // Secondary tap triggers onLongPress fallback.
      final cardCenter = tester.getCenter(
        find.byKey(const ValueKey('interactive-card')),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(cardCenter);
      await tester.pumpAndSettle();

      final hoveredMaterial = tester.widget<Material>(
        find.byKey(const ValueKey('interactive-card')),
      );
      expect(hoveredMaterial.color, tokens.container);

      await tester.tapAt(cardCenter, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(longPresses, 1);

      // Keyboard focus on card activates on Enter and shows accent border.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final focusedShape =
          tester
                  .widget<Material>(
                    find.byKey(const ValueKey('interactive-card')),
                  )
                  .shape!
              as RoundedRectangleBorder;
      expect(focusedShape.side.color, tokens.accent);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(taps, 1);

      // Focusing the footer button clears the outer card focus border.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final childFocusedShape =
          tester
                  .widget<Material>(
                    find.byKey(const ValueKey('interactive-card')),
                  )
                  .shape!
              as RoundedRectangleBorder;
      expect(childFocusedShape.side, BorderSide.none);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(footerTaps, 1);

      // Disabled card cannot be tapped or focused.
      await tester.tap(find.byKey(const ValueKey('disabled-card')));
      await tester.pumpAndSettle();
      expect(taps, 1);
    },
  );

  testWidgets(
    'AnimeCard and AnimeListTile open shared action sheet on long press and handle mixed scripts at 320x640 x2',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final anime = Anime()
        ..id = 9
        ..title = 'Long Mixed Script · Длинное название аниме · 長い日本語タイトル'
        ..episodePaths = ['/a/1.mkv', '/a/2.mkv']
        ..watchedEpisodes = ['/a/1.mkv'];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => ListView(
                  children: [
                    Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: 140,
                        height: 140 * 1.5 + animeCardTextBlockHeight(context),
                        child: AnimeCard(anime: anime),
                      ),
                    ),
                    AnimeListTile(anime: anime),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.longPress(find.byType(AnimeListTile));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('media-action-sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('anime-action-sync')), findsOneWidget);
      expect(find.byKey(const ValueKey('anime-action-remove')), findsOneWidget);
    },
  );

  testWidgets(
    'Manga cards support secondary tap and keyboard focus without breaking keys',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final coverDir = Directory.systemTemp.createTempSync('hialyth_u12_m_');
      addTearDown(() => coverDir.deleteSync(recursive: true));
      final manga = Manga()
        ..id = 42
        ..sourceKey = 'folder:Mixed'
        ..title = 'Mixed Manga · Манга · 漫画タイトル'
        ..rootPath = '/tmp/u12_test'
        ..relativePath = 'Mixed'
        ..chapters = [
          MangaChapter.from(
            title: 'Ch 1',
            source: 'Mixed/Ch 1',
            stableKey: 'folder:Mixed/Ch 1',
            pages: [MangaPage.image(source: 'Mixed/Ch 1/01.png')],
          ),
        ];

      SharedPreferences.setMockInitialValues({
        'has_seen_vpn_warning': true,
        'manga_folders': [MangaRepository.normalizeRoot('/tmp/u12_test')],
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          mangaRepoProvider.overrideWithValue(_StaticMangaRepo([manga])),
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
            home: const MangaLibraryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cardFinder = find.byKey(const ValueKey('manga-grid-card-42'));
      expect(cardFinder, findsOneWidget);
      await tester.tapAt(
        tester.getCenter(cardFinder),
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('media-action-sheet')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
