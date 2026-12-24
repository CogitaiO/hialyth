@Tags(['slow'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:nekaido_pre/demo/showcase_fixtures.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/library_screen.dart';
import 'package:nekaido_pre/presentation/library/library_components.dart';
import 'package:nekaido_pre/presentation/library/phone_library_header.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _UnusedRepository extends Fake implements AnimeRepository {}

List<Anime> _library([int count = 2]) => [
  for (var i = 1; i <= count; i++)
    Anime()
      ..id = i
      ..title = switch (i) {
        1 => 'Orbit',
        2 => 'Rain',
        _ => 'Anime $i',
      }
      ..status = i == 1 ? AnimeStatus.watching : AnimeStatus.planned,
];

List<int> _resultIds(ProviderContainer container) =>
    container.read(filteredAnimeProvider).map((anime) => anime.id).toList();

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

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    List<Anime> animes = const [],
    Size size = const Size(390, 800),
    double textScale = 1.0,
    bool disableAnimations = false,
    bool listView = false,
    List<NavigationNotification>? navNotifications,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({
      'has_seen_vpn_warning': true,
      'library_list': listView,
    });
    final prefs = await SharedPreferences.getInstance();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const windowChannel = MethodChannel('window_manager');
    messenger.setMockMethodCallHandler(windowChannel, (call) async {
      return [
            'isMaximized',
            'isFullScreen',
            'isAlwaysOnTop',
          ].contains(call.method)
          ? false
          : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(windowChannel, null));

    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        scannerProvider.overrideWithValue(
          FileDiscoveryService(_UnusedRepository()),
        ),
        libraryProvider.overrideWith((ref) => Stream.value(animes)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(accent: Colors.green),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) {
            Widget current = MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(textScale),
                disableAnimations: disableAnimations,
              ),
              child: child!,
            );
            if (navNotifications != null) {
              current = NotificationListener<NavigationNotification>(
                onNotification: (notification) {
                  navNotifications.add(notification);
                  return false;
                },
                child: current,
              );
            }
            return current;
          },
          home: const LibraryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> openWithSwipe(WidgetTester tester) async {
    await tester.dragFrom(const Offset(40, 420), const Offset(210, 0));
    await tester.pumpAndSettle();
  }

  testWidgets('a left-half swipe opens the library drawer', (tester) async {
    await mount(tester);
    expect(find.byType(Drawer), findsNothing);

    // A drag that starts well inside the edge (40 px) must work.
    await openWithSwipe(tester);
    expect(find.byType(Drawer), findsOneWidget);
    final drawer = tester.getRect(find.byType(Drawer));
    expect(drawer.left, 0);
    expect(drawer.width, greaterThan(260));

    await tester.tapAt(const Offset(360, 420));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);

    // The activation strip now reaches the horizontal middle of the page.
    await tester.dragFrom(const Offset(170, 420), const Offset(210, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    await tester.tapAt(const Offset(360, 420));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);

    // A drag that starts past the middle still belongs to the content.
    await tester.dragFrom(const Offset(220, 420), const Offset(180, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);

    // Vertical scrolls that begin near the edge stay scrolls.
    await tester.dragFrom(const Offset(40, 420), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
  });

  testWidgets('the header shrinks and keeps filters pinned while scrolling', (
    tester,
  ) async {
    final animes = [
      for (var i = 1; i <= 10; i++)
        Anime()
          ..id = i
          ..title = 'Anime $i'
          ..status = i.isEven ? AnimeStatus.watching : AnimeStatus.planned
          ..episodePaths = ['/missing/episode-$i.mkv'],
    ];
    await mount(tester, animes: animes);
    final header = find.byKey(const ValueKey('phone-library-header'));
    expect(
      tester.getSize(header).height,
      closeTo(kPhoneLibraryHeaderExpanded, .5),
    );
    expect(find.byType(TextField).hitTestable(), findsOneWidget);

    await tester.dragFrom(const Offset(200, 620), const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(header).height,
      closeTo(kPhoneLibraryHeaderCollapsed, .5),
    );
    expect(find.byType(TextField).hitTestable(), findsNothing);
    expect(find.text('All titles').hitTestable(), findsOneWidget);

    await tester.dragFrom(const Offset(200, 300), const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(header).height,
      closeTo(kPhoneLibraryHeaderExpanded, .5),
    );
  });

  testWidgets('drawer destinations switch the library and open settings', (
    tester,
  ) async {
    final container = await mount(tester);
    await openWithSwipe(tester);
    await tester.tap(
      find.descendant(of: find.byType(Drawer), matching: find.text('Watching')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(container.read(selectedSidebarIndexProvider), 1);
    expect(find.text('Watching'), findsWidgets);

    await openWithSwipe(tester);
    await tester.tap(
      find.descendant(of: find.byType(Drawer), matching: find.text('Settings')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('resizing keeps the query, results, filter, view and sort', (
    tester,
  ) async {
    final container = await mount(tester, animes: _library());
    container.read(selectedSidebarIndexProvider.notifier).select(1);
    container.read(libraryViewProvider.notifier).showList(true);
    container.read(libraryViewProvider.notifier).sortBy(LibrarySort.progress);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Orbit');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(container.read(searchQueryProvider), 'Orbit');
    expect(_resultIds(container), [1]);

    tester.view.physicalSize = const Size(800, 360);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Orbit',
    );
    expect(_resultIds(container), [1]);
    expect(container.read(selectedSidebarIndexProvider), 1);
    expect(container.read(libraryViewProvider).list, isTrue);
    expect(container.read(libraryViewProvider).sort, LibrarySort.progress);

    tester.view.physicalSize = const Size(390, 800);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Orbit',
    );
    expect(_resultIds(container), [1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('resizing during the debounce keeps the draft and commits it', (
    tester,
  ) async {
    final container = await mount(tester, animes: _library());
    await tester.enterText(find.byType(TextField), 'Orbit');
    await tester.pump(const Duration(milliseconds: 100));
    tester.view.physicalSize = const Size(800, 360);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Orbit',
    );
    expect(container.read(searchQueryProvider), '');
    tester.view.physicalSize = const Size(390, 800);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Orbit',
    );
    expect(container.read(searchQueryProvider), '');

    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(container.read(searchQueryProvider), 'Orbit');
    expect(_resultIds(container), [1]);

    await tester.enterText(find.byType(TextField), 'Rain');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(container.read(searchQueryProvider), '');
    expect(_resultIds(container), [1, 2]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reset filters cancels a pending search debounce', (
    tester,
  ) async {
    final container = await mount(tester, animes: _library());
    await tester.enterText(find.byType(TextField), 'Missing');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(container.read(searchQueryProvider), 'Missing');
    expect(find.text('Reset filters'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Orbit');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Reset filters'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(container.read(searchQueryProvider), '');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    expect(_resultIds(container), [1, 2]);
    expect(find.byType(AnimeDetailsScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden phone search releases focus and Ctrl+F reveals it', (
    tester,
  ) async {
    final container = await mount(tester, animes: _library(10));
    final field = find.byType(TextField);
    await tester.tap(field);
    await tester.pump();
    final focus = tester.widget<TextField>(field).focusNode!;
    expect(focus.hasFocus, isTrue);

    await tester.dragFrom(const Offset(200, 620), const Offset(0, -260));
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('phone-library-header'));
    expect(
      tester.getSize(header).height,
      closeTo(kPhoneLibraryHeaderCollapsed, .5),
    );
    expect(focus.hasFocus, isFalse);
    expect(focus.canRequestFocus, isFalse);

    for (var i = 0; i < 10; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    }
    expect(focus.hasFocus, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(
      tester.getSize(header).height,
      closeTo(kPhoneLibraryHeaderExpanded, .5),
    );
    expect(field.hitTestable(), findsOneWidget);
    expect(focus.hasFocus, isTrue);

    await tester.enterText(field, 'Orbit');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(container.read(searchQueryProvider), 'Orbit');
    expect(_resultIds(container), [1]);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(840, 560), const Size(1280, 720)]) {
    testWidgets('Ctrl+F, a no-match query and Reset filters work at $size', (
      tester,
    ) async {
      final container = await mount(tester, size: size, animes: _library());
      final field = find.byType(TextField);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      final decorator = tester.widget<InputDecorator>(
        find.descendant(of: field, matching: find.byType(InputDecorator)),
      );
      expect(decorator.isFocused, isTrue);

      await tester.enterText(field, 'Missing');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(container.read(searchQueryProvider), 'Missing');
      expect(container.read(filteredAnimeProvider), isEmpty);
      expect(find.text('Nothing found'), findsOneWidget);
      expect(find.textContaining('No results for "Missing"'), findsOneWidget);

      await tester.tap(find.text('Reset filters'));
      await tester.pumpAndSettle();
      expect(container.read(searchQueryProvider), '');
      expect(tester.widget<TextField>(field).controller!.text, '');
      expect(_resultIds(container), [1, 2]);
      expect(find.byType(AnimeDetailsScreen), findsNothing);
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'horizontal drags on filter chips and Resume strip scroll them without opening drawer',
    (tester) async {
      final showcase = ShowcaseFixtures.presetAnimes();
      for (var i = 0; i < showcase.length; i++) {
        showcase[i].id = i + 1;
      }
      await mount(tester, animes: showcase, listView: true);

      final chipScrollable = find.ancestor(
        of: find.text('Watching'),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
        ),
      );
      final chipPos = tester.state<ScrollableState>(chipScrollable).position;
      expect(chipPos.pixels, 0);

      final chipStripCenterY = tester.getCenter(find.text('Watching')).dy;
      await tester.dragFrom(
        Offset(120, chipStripCenterY),
        const Offset(-140, 0),
      );
      await tester.pumpAndSettle();
      expect(chipPos.pixels, greaterThan(0));
      expect(find.byType(Drawer), findsNothing);

      final afterLeftDrag = chipPos.pixels;
      await tester.dragFrom(Offset(80, chipStripCenterY), const Offset(140, 0));
      await tester.pumpAndSettle();
      expect(chipPos.pixels, lessThan(afterLeftDrag));
      expect(find.byType(Drawer), findsNothing);

      final resumeScrollable = find.descendant(
        of: find.byType(ContinueWatchingSection),
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
        ),
      );
      final resumePos = tester
          .state<ScrollableState>(resumeScrollable)
          .position;
      final resumeCenterY = tester
          .getCenter(find.byType(ContinueWatchingCard).first)
          .dy;
      await tester.dragFrom(Offset(140, resumeCenterY), const Offset(-200, 0));
      await tester.pumpAndSettle();
      expect(resumePos.pixels, greaterThan(0));
      expect(find.byType(Drawer), findsNothing);

      final afterResumeLeft = resumePos.pixels;
      await tester.dragFrom(Offset(80, resumeCenterY), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(resumePos.pixels, lessThan(afterResumeLeft));
      expect(find.byType(Drawer), findsNothing);

      // Scroll list so y=420 is ordinary list content, then verify x=40/170 open
      // drawer while x=220 and vertical drags stay in content.
      await tester.dragFrom(const Offset(200, 620), const Offset(0, -240));
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(40, 420), const Offset(210, 0));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      await tester.tapAt(const Offset(360, 420));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);

      await tester.dragFrom(const Offset(170, 420), const Offset(210, 0));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
      await tester.tapAt(const Offset(360, 420));
      await tester.pumpAndSettle();

      await tester.dragFrom(const Offset(220, 420), const Offset(180, 0));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);

      await tester.dragFrom(const Offset(40, 420), const Offset(0, -140));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
    },
  );

  testWidgets(
    'Back closes an open drawer and advertises predictive-back ownership',
    (tester) async {
      final notifications = <NavigationNotification>[];
      await mount(tester, navNotifications: notifications);
      expect(notifications.last.canHandlePop, isFalse);

      await openWithSwipe(tester);
      expect(find.byType(Drawer), findsOneWidget);
      expect(notifications.last.canHandlePop, isTrue);

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(find.byType(LibraryScreen), findsOneWidget);
      expect(notifications.last.canHandlePop, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  for (final size in [const Size(390, 800), const Size(412, 915)]) {
    testWidgets(
      'Showcase library geometry, 16dp inset, collapsed title and targets hold at $size',
      (tester) async {
        final showcase = ShowcaseFixtures.presetAnimes();
        for (var i = 0; i < showcase.length; i++) {
          showcase[i].id = i + 1;
        }
        await mount(tester, animes: showcase, size: size, listView: true);

        final firstResume = tester.getRect(
          find.byType(ContinueWatchingCard).first,
        );
        expect(firstResume.left, closeTo(16, .5));
        expect(firstResume.right, closeTo(size.width - 16, .5));

        final firstRow = tester.getRect(find.byType(AnimeListTile).first);
        expect(firstRow.left, closeTo(16, .5));
        expect(firstRow.right, closeTo(size.width - 16, .5));

        final menuFinder = find.byTooltip('Library navigation');
        final addFinder = find.byTooltip('Add folder');
        expect(tester.getSize(menuFinder).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(menuFinder).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(addFinder).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(addFinder).height, greaterThanOrEqualTo(48));

        final header = find.byKey(const ValueKey('phone-library-header'));
        expect(
          tester.getSize(header).height,
          closeTo(kPhoneLibraryHeaderExpanded, .5),
        );

        await tester.dragFrom(const Offset(200, 620), const Offset(0, -60));
        await tester.pumpAndSettle();
        final midHeight = tester.getSize(header).height;
        expect(midHeight, greaterThan(kPhoneLibraryHeaderCollapsed));
        expect(midHeight, lessThan(kPhoneLibraryHeaderExpanded));

        await tester.dragFrom(const Offset(200, 620), const Offset(0, -240));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(header).height,
          closeTo(kPhoneLibraryHeaderCollapsed, .5),
        );
        final menuCenterY = tester.getCenter(menuFinder).dy;
        final titleCenterY = tester
            .getCenter(
              find.descendant(of: header, matching: find.text('Library')),
            )
            .dy;
        expect(titleCenterY, greaterThanOrEqualTo(menuCenterY - 2));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final scale in [1.3, 2.0]) {
    testWidgets(
      '320x640 at $scale text scale keeps header, long titles and filters free of overflow',
      (tester) async {
        final showcase = ShowcaseFixtures.presetAnimes();
        for (var i = 0; i < showcase.length; i++) {
          showcase[i].id = i + 1;
        }
        await mount(
          tester,
          animes: showcase,
          size: const Size(320, 640),
          textScale: scale,
          listView: true,
        );
        expect(
          find.byTooltip('Library navigation').hitTestable(),
          findsOneWidget,
        );
        expect(find.byTooltip('Add folder').hitTestable(), findsOneWidget);
        final pageScrollable = find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first;
        final longTitle = find.descendant(
          of: find.byType(AnimeListTile),
          matching: find.textContaining(
            'A Very Long Title for Compact Layout Testing',
          ),
        );
        await tester.scrollUntilVisible(
          longTitle,
          120,
          scrollable: pageScrollable,
        );
        await tester.pumpAndSettle();
        expect(longTitle, findsOneWidget);

        await tester.scrollUntilVisible(
          longTitle,
          -120,
          scrollable: pageScrollable,
        );
        await tester.pumpAndSettle();

        final chipScrollable = find.descendant(
          of: find.byKey(const ValueKey('library-filter-strip')),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('My collections'),
          150,
          scrollable: chipScrollable,
        );
        await tester.pumpAndSettle();
        expect(find.text('My collections').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Reduce motion and TalkBack semantics cover drawer and filter activation',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await mount(tester, animes: _library(4), disableAnimations: true);

        final menu = find.byTooltip('Library navigation');
        await tester.tap(menu);
        await tester.pump();
        expect(find.byType(Drawer), findsOneWidget);

        // Covered browse controls must be excluded from semantics while drawer is open.
        expect(
          tester.getSemantics(find.text('Watching').last),
          matchesSemantics(
            label: 'Watching\n1',
            isButton: true,
            isFocusable: true,
            hasFocusAction: true,
            hasTapAction: true,
            hasSelectedState: true,
          ),
        );
        final watchingInHeader = find.descendant(
          of: find.byType(PhoneLibraryHeader),
          matching: find.text('Watching'),
        );
        expect(watchingInHeader.hitTestable(), findsNothing);

        // Activating a status inside the drawer updates selection and closes it.
        await tester.tap(find.text('Watching').last);
        await tester.pump();
        expect(find.byType(Drawer), findsNothing);
        expect(
          tester.getSemantics(find.byType(PhoneLibraryHeader)).label,
          isNot(contains('All titles')),
        );

        await tester.tap(menu);
        await tester.pump();
        expect(find.byType(Drawer), findsOneWidget);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pump();
        expect(find.byType(Drawer), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );
}
