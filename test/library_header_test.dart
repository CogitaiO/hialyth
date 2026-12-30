import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/library/library_mode_tiles.dart';
import 'package:nekaido_pre/presentation/library/library_toolbar.dart';
import 'package:nekaido_pre/presentation/library/media_library_shell.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _UnusedAnimeRepository extends Fake implements AnimeRepository {}

Future<void> _mountShell(
  WidgetTester tester, {
  Size size = const Size(390, 800),
  double textScale = 1,
  Map<String, Object> prefValues = const {},
  List<Anime> animes = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({
    'has_seen_vpn_warning': true,
    ...prefValues,
  });
  final prefs = await SharedPreferences.getInstance();
  final coverDir = Directory.systemTemp.createTempSync('hialyth_header_');
  addTearDown(() => coverDir.deleteSync(recursive: true));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        libraryProvider.overrideWith((ref) => Stream.value(animes)),
        scannerProvider.overrideWithValue(
          FileDiscoveryService(_UnusedAnimeRepository()),
        ),
        mangaRepoProvider.overrideWithValue(MemoryMangaRepository()),
        mangaCoverDirectoryProvider.overrideWithValue(coverDir),
        mangaFolderPickerProvider.overrideWithValue(() async => null),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const MediaLibraryShell(),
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

  for (final (size, scale) in [
    (const Size(390, 800), 1.0),
    (const Size(360, 800), 1.3),
    (const Size(320, 640), 2.0),
  ]) {
    testWidgets(
      'shared 56 dp header fits at ${size.width.toInt()}x${size.height.toInt()} x$scale',
      (tester) async {
        await _mountShell(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        final toolbar = find.byKey(const ValueKey('library-toolbar'));
        expect(toolbar, findsOneWidget);
        expect(
          tester.getSize(toolbar).height,
          closeTo(kLibraryToolbarHeight, .5),
        );
        expect(
          tester.getSize(find.byKey(const ValueKey('library-menu-button'))),
          const Size(48, 48),
        );
        final toolbarRect = tester.getRect(toolbar);
        final menuRect = tester.getRect(
          find.byKey(const ValueKey('library-menu-button')),
        );
        final menuOffsetFromToolbar = menuRect.top - toolbarRect.top;
        void checkOrder(String prefix, String add) {
          double last = menuRect.right;
          for (final key in [
            '$prefix-genre-filter-button',
            '$prefix-search-button',
            '$prefix-view-toggle',
            add,
          ]) {
            final rect = tester.getRect(find.byKey(ValueKey(key)));
            expect(rect.left, greaterThanOrEqualTo(last));
            expect(rect.height, greaterThanOrEqualTo(48));
            last = rect.right;
          }
        }

        checkOrder('library', 'anime-add-folder');
        for (final key in const [
          'media-mode-anime',
          'media-mode-manga',
          'library-genre-filter-button',
          'anime-add-folder',
          'view',
          'search',
        ]) {
          final finder = switch (key) {
            'view' => find.byTooltip('List view'),
            'search' => find.byKey(const ValueKey('library-search-button')),
            _ => find.byKey(ValueKey(key)),
          };
          expect(finder, findsOneWidget, reason: key);
          final target = tester.getSize(finder);
          expect(target.width, greaterThanOrEqualTo(48), reason: key);
          expect(target.height, greaterThanOrEqualTo(48), reason: key);
        }
        expect(find.text('Anime').hitTestable(), findsOneWidget);
        expect(find.text('Manga').hitTestable(), findsOneWidget);
        expect(
          find.descendant(
            of: toolbar,
            matching: find.byKey(const ValueKey('media-mode-anime')),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: toolbar,
            matching: find.byKey(const ValueKey('media-mode-manga')),
          ),
          findsNothing,
        );
        final animeTile = tester.getRect(
          find.byKey(const ValueKey('media-mode-anime')),
        );
        final mangaTile = tester.getRect(
          find.byKey(const ValueKey('media-mode-manga')),
        );
        expect(animeTile.left, closeTo(16, .5));
        expect(mangaTile.right, closeTo(size.width - 16, .5));
        expect(mangaTile.left - animeTile.right, closeTo(12, .5));
        expect(animeTile.width, closeTo(mangaTile.width, .5));
        expect(animeTile.height, closeTo(kLibraryModeTileHeight, .5));
        expect(animeTile.top, closeTo(mangaTile.top, .5));
        expect(animeTile.bottom, closeTo(size.height - 16, .5));
        expect(
          tester
              .widget<Icon>(
                find.descendant(
                  of: find.byKey(const ValueKey('media-mode-anime')),
                  matching: find.byType(Icon),
                ),
              )
              .icon,
          AppIcons.videoLibrarySelected,
        );
        expect(
          tester
              .widget<Icon>(
                find.descendant(
                  of: find.byKey(const ValueKey('media-mode-manga')),
                  matching: find.byType(Icon),
                ),
              )
              .icon,
          AppIcons.image,
        );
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
        } finally {
          semantics.dispose();
        }

        await tester.tap(find.byKey(const ValueKey('library-search-button')));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('library-search-button')));
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);

        await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
        await tester.pumpAndSettle();
        expect(find.byType(MangaLibraryScreen), findsOneWidget);
        final mangaToolbar = tester.getRect(
          find.byKey(const ValueKey('library-toolbar')),
        );
        final mangaMenu = tester.getRect(
          find.byKey(const ValueKey('library-menu-button')),
        );
        expect(mangaMenu.left, menuRect.left);
        expect(mangaMenu.top - mangaToolbar.top, menuOffsetFromToolbar);
        expect(
          tester.getSize(find.byKey(const ValueKey('library-menu-button'))),
          const Size(48, 48),
        );
        expect(
          tester.getSize(find.byKey(const ValueKey('media-mode-manga'))).width,
          greaterThanOrEqualTo(48),
        );
        expect(find.byTooltip('Add manga folder'), findsOneWidget);
        checkOrder('manga', 'manga-toolbar-add-folder');
        expect(find.byTooltip('Sort library'), findsNothing);
        expect(find.byTooltip('List view'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('menu opens a mode-aware drawer in Anime and Manga', (
    tester,
  ) async {
    await _mountShell(tester);
    await tester.tap(find.byKey(const ValueKey('library-menu-button')));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    for (final label in [
      'Anime',
      'Anime folders',
      'All titles',
      'My collections',
      'Browse',
      'Status',
      'Watching',
      'Add folder',
    ]) {
      expect(
        find.descendant(of: find.byType(Drawer), matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }
    expect(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.text('Rescan Anime'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(Drawer), matching: find.text('Settings')),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(370, 400));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);

    await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-menu-button')));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    for (final label in [
      'Browse',
      'Status',
      'All titles',
      'My collections',
      'Reading',
      'Planned',
      'Completed',
      'Dropped',
      'Add manga folder',
      'Rescan manga',
      'Manga folders',
      'Settings',
    ]) {
      expect(
        find.descendant(of: find.byType(Drawer), matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }
    expect(
      find.descendant(of: find.byType(Drawer), matching: find.text('Watching')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
