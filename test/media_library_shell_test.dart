import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_duplicates.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/domain/media_status.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/main.dart' show MyApp, StartupErrorApp;
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/library/media_library_shell.dart';
import 'package:nekaido_pre/presentation/library_screen.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/presentation/manga/manga_details_screen.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/providers/media_collections.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/custom_title_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:talker_flutter/talker_flutter.dart' show TalkerScreen;

import 'manga_test_support.dart';
import 'manga_navigation.dart';

class _UnusedAnimeRepository extends Fake implements AnimeRepository {}

class _TrackingMangaRepository extends MemoryMangaRepository {
  int libraryListeners = 0;

  @override
  Stream<List<Manga>> watchLibrary() {
    final source = super.watchLibrary();
    return Stream<List<Manga>>.multi((listener) {
      libraryListeners++;
      var active = true;
      late final StreamSubscription<List<Manga>> subscription;
      subscription = source.listen(
        listener.add,
        onError: listener.addError,
        onDone: () {
          if (!active) return;
          active = false;
          libraryListeners--;
          listener.close();
        },
      );
      listener.onCancel = () {
        if (!active) return Future<void>.value();
        active = false;
        libraryListeners--;
        return subscription.cancel();
      };
      listener.onPause = subscription.pause;
      listener.onResume = subscription.resume;
    });
  }
}

class _ControlledMangaScanner extends MangaScanner {
  _ControlledMangaScanner(Directory coverDir)
    : super(coverCache: MangaCoverCache(coverDir), background: false);

  int scanCalls = 0;
  Completer<MangaScanResult>? pending;
  Completer<void>? started;

  @override
  Future<MangaScanResult> scan(
    String root, {
    MangaScanOptions? options,
    List<Manga>? cachedLibrary,
    bool Function()? isCancelled,
    Future<void>? cancellation,
  }) {
    scanCalls++;
    started?.complete();
    return pending!.future;
  }
}

Future<({ProviderContainer container, SharedPreferences prefs})> _mountShell(
  WidgetTester tester, {
  Map<String, Object> prefValues = const {},
  Size size = const Size(390, 800),
  double textScale = 1.0,
  bool disableAnimations = false,
  MangaScanner? mangaScanner,
  MangaRepository? mangaRepository,
  List<Anime> anime = const [],
  Stream<List<Manga>> Function()? mangaStream,
  Widget? root,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const windowManager = MethodChannel('window_manager');
  messenger.setMockMethodCallHandler(windowManager, (call) async {
    return [
          'isMaximized',
          'isFullScreen',
          'isAlwaysOnTop',
        ].contains(call.method)
        ? false
        : null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(windowManager, null));

  SharedPreferences.setMockInitialValues({
    'has_seen_vpn_warning': true,
    ...prefValues,
  });
  final prefs = await SharedPreferences.getInstance();
  final repo = mangaRepository ?? MemoryMangaRepository();
  final coverDir = Directory.systemTemp.createTempSync('hialyth_shell_cover_');
  addTearDown(() => coverDir.delete(recursive: true));
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      libraryProvider.overrideWith((ref) => Stream.value(anime)),
      scannerProvider.overrideWithValue(
        FileDiscoveryService(_UnusedAnimeRepository()),
      ),
      mangaRepoProvider.overrideWithValue(repo),
      if (mangaStream != null)
        mangaLibraryProvider.overrideWith((ref) => mangaStream()),
      mangaCoverDirectoryProvider.overrideWithValue(coverDir),
      if (mangaScanner != null)
        mangaScannerProvider.overrideWithValue(mangaScanner),
      mangaFolderPickerProvider.overrideWithValue(() async => null),
    ],
  );
  addTearDown(container.dispose);

  Widget app() => MaterialApp(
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
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: root ?? app()),
  );
  await tester.pumpAndSettle();
  return (container: container, prefs: prefs);
}

Manga makeManga(String title) => Manga()
  ..sourceKey = '/library::$title'
  ..title = title
  ..rootPath = '/library'
  ..relativePath = title
  ..chapters = [
    MangaChapter.from(
      title: 'Ch 1',
      source: '/library/$title/Ch 1',
      stableKey: 'folder:$title/Ch 1',
      pages: [MangaPage.image(source: '/library/$title/Ch 1/01.png')],
    ),
  ];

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

  testWidgets('startup failure stays readable and retryable in landscape', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(640, 320);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    var retries = 0;
    await tester.pumpWidget(StartupErrorApp(onRetry: () => retries++));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Unable to start the application'), findsOneWidget);
    final retry = find.text('Try again');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    expect(retries, 1);
  });

  testWidgets('app localizes settings, color dialog and logs survive Back', (
    tester,
  ) async {
    await _mountShell(tester, root: const MyApp());
    final context = tester.element(find.byType(LibraryScreen));
    final strings = AppLocalizations.of(context);
    expect(strings.appTitle, 'Hialyth');
    expect(Theme.of(context).brightness, Brightness.dark);
    unawaited(
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
    );
    await tester.pumpAndSettle();
    final picker = find.byIcon(AppIcons.colorPicker);
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    expect(find.text(strings.settingsCustomColor), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    final advanced = find.widgetWithText(ChoiceChip, strings.settingsAdvanced);
    await tester.ensureVisible(advanced);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    final logs = find.text(strings.settingsViewLogs);
    await tester.scrollUntilVisible(
      logs,
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(logs);
    await tester.pumpAndSettle();
    expect(find.byType(TalkerScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(logs, findsOneWidget);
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

      await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
      await tester.pumpAndSettle();
      expect(mounted.prefs.getString('library_media_mode'), 'manga');
      expect(find.byType(MangaLibraryScreen), findsOneWidget);
      expect(find.byType(LibraryScreen), findsNothing);
      stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(stack.index, 1);

      await tester.tap(find.byKey(const ValueKey('media-mode-anime')));
      await tester.pumpAndSettle();
      expect(mounted.prefs.getString('library_media_mode'), 'anime');
      expect(find.byType(LibraryScreen), findsOneWidget);

      // Switching back to Manga persists the new mode in the same key.
      await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
      await tester.pumpAndSettle();
      expect(mounted.prefs.getString('library_media_mode'), 'manga');
      expect(find.byType(MangaLibraryScreen), findsOneWidget);
    },
  );

  testWidgets('desktop manga tab keeps the shared window title bar chrome', (
    tester,
  ) async {
    await _mountShell(
      tester,
      size: const Size(1280, 720),
      prefValues: {'library_media_mode': 'manga'},
    );
    expect(find.byType(MangaLibraryScreen), findsOneWidget);
    final titleBar = find.descendant(
      of: find.byType(MangaLibraryScreen),
      matching: find.byType(CustomTitleBar),
    );
    expect(titleBar, findsOneWidget);
    expect(tester.getSize(titleBar).height, AppSpacing.s40);
    final toolbar = find.byKey(const ValueKey('library-toolbar'));
    expect(
      tester.getRect(titleBar).bottom,
      lessThanOrEqualTo(tester.getRect(toolbar).top),
    );

    await tester.tap(find.byKey(const ValueKey('media-mode-anime')));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(find.byType(CustomTitleBar), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
    await tester.pumpAndSettle();
    expect(find.byType(MangaLibraryScreen), findsOneWidget);
    expect(titleBar, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved library_media_mode=manga opens the manga tab directly', (
    tester,
  ) async {
    await _mountShell(tester, prefValues: {'library_media_mode': 'manga'});
    expect(find.byType(MangaLibraryScreen), findsOneWidget);
    expect(find.byType(LibraryScreen), findsNothing);
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 1);
  });

  testWidgets('shared collection keeps both titles with the same database id', (
    tester,
  ) async {
    final manga = makeManga('Book')
      ..id = 1
      ..readingStatus = MediaStatus.dropped
      ..customCollections = ['Shared', 'Books'];
    final anime = Anime()
      ..id = 1
      ..title = 'Show'
      ..customCollections = ['Shared'];
    final mounted = await _mountShell(
      tester,
      anime: [anime],
      mangaStream: () => Stream.value([manga, makeManga('Other')..id = 2]),
      prefValues: {'library_media_mode': 'manga'},
    );
    final container = mounted.container;
    final menu = find
        .byKey(const ValueKey('library-menu-button'))
        .hitTestable();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('manga-filter-dropped')));
    await tester.pumpAndSettle();
    expect(find.text('Book'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.text('My collections'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Shared'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shared'));
    await tester.pumpAndSettle();
    expect(find.text('Book'), findsOneWidget);
    expect(find.text('Show'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    expect(find.text('2 titles'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('media-mode-anime')));
    container.read(selectedSidebarIndexProvider.notifier).select(5);
    container.read(selectedCollectionProvider.notifier).select('Shared');
    await tester.pumpAndSettle();
    expect(container.read(mediaCollectionNamesProvider), ['Books', 'Shared']);
    expect(find.text('Book'), findsOneWidget);
    expect(find.text('Show'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    container.read(selectedCollectionProvider.notifier).select('Books');
    await tester.pumpAndSettle();
    expect(find.text('Book'), findsOneWidget);
    expect(find.text('Show'), findsNothing);
  });

  testWidgets('hidden manga tab keeps the library stream paused', (
    tester,
  ) async {
    final repository = _TrackingMangaRepository();
    await _mountShell(tester, mangaRepository: repository);
    expect(repository.libraryListeners, 0);

    await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
    await tester.pumpAndSettle();
    expect(repository.libraryListeners, 1);

    await tester.tap(find.byKey(const ValueKey('media-mode-anime')));
    await tester.pumpAndSettle();
    expect(repository.libraryListeners, 0);

    await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
    await tester.pumpAndSettle();
    expect(repository.libraryListeners, 1);
  });

  testWidgets(
    'bottom mode tiles are equal-width, inset and sit above library content',
    (tester) async {
      await _mountShell(tester, size: const Size(390, 800));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('library-toolbar')),
          matching: find.byKey(const ValueKey('media-mode-anime')),
        ),
        findsNothing,
      );
      final anime = tester.getRect(
        find.byKey(const ValueKey('media-mode-anime')),
      );
      final manga = tester.getRect(
        find.byKey(const ValueKey('media-mode-manga')),
      );
      expect(anime.left, closeTo(16, .5));
      expect(manga.right, closeTo(390 - 16, .5));
      expect(manga.left - anime.right, closeTo(12, .5));
      expect(anime.width, closeTo(manga.width, .5));
      expect(anime.height, greaterThanOrEqualTo(48));
      expect(anime.top, closeTo(manga.top, .5));
      expect(anime.bottom, closeTo(800 - 16, .5));
      final content = tester.getRect(find.byType(CustomScrollView));
      expect(content.bottom, lessThanOrEqualTo(anime.top));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('bottom mode tiles hide while the keyboard is open', (
    tester,
  ) async {
    await _mountShell(tester);
    expect(find.byKey(const ValueKey('media-mode-anime')), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('media-mode-anime')), findsNothing);
    expect(find.byKey(const ValueKey('media-mode-manga')), findsNothing);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('media-mode-anime')), findsOneWidget);
    expect(find.byKey(const ValueKey('media-mode-manga')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bottom mode tiles stay centered on wide screens', (
    tester,
  ) async {
    await _mountShell(tester, size: const Size(1280, 720));
    final anime = tester.getRect(
      find.byKey(const ValueKey('media-mode-anime')),
    );
    final manga = tester.getRect(
      find.byKey(const ValueKey('media-mode-manga')),
    );
    expect(manga.right - anime.left, closeTo(480, .5));
    expect(anime.left, closeTo((1280 - 480) / 2, .5));
    expect(manga.right, closeTo((1280 + 480) / 2, .5));
    expect(anime.bottom, closeTo(720 - 16, .5));
    expect(tester.takeException(), isNull);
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
        await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
        await tester.pumpAndSettle();
        expect(find.byType(MangaLibraryScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('media-mode-anime')));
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
    await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
    await tester.pumpAndSettle();
    expect(find.byType(MangaLibraryScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('media-mode-anime')));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'hidden manga tab and pushed route keep scan active once and refresh when visible',
    (tester) async {
      final coverDir = Directory.systemTemp.createTempSync(
        'hialyth_shell_scan_',
      );
      addTearDown(() => coverDir.deleteSync(recursive: true));
      final scanner = _ControlledMangaScanner(coverDir);
      await _mountShell(
        tester,
        prefValues: {
          'library_media_mode': 'manga',
          'manga_folders': ['/library'],
        },
        mangaScanner: scanner,
      );

      // 1. Start scan in Manga tab, switch to Anime, finish, and switch back.
      scanner.started = Completer<void>();
      scanner.pending = Completer<MangaScanResult>();
      await openMangaFolders(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('manga-rescan')));
      await scanner.started!.future;
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('media-mode-anime')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(LibraryScreen), findsOneWidget);

      scanner.pending!.complete(
        MangaScanResult(mangas: [makeManga('Hidden Scan Series')]),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
      await tester.pumpAndSettle();
      expect(scanner.scanCalls, 1);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Hidden Scan Series'), findsOneWidget);

      // 2. Start scan, push an opaque route, finish off-route, and pop back.
      scanner.started = Completer<void>();
      scanner.pending = Completer<MangaScanResult>();
      await openMangaFolders(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('manga-rescan')));
      await scanner.started!.future;
      await tester.pump();

      final navContext = tester.element(find.byType(MangaLibraryScreen));
      unawaited(
        Navigator.of(navContext).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Reader Route')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reader Route'), findsOneWidget);

      scanner.pending!.complete(
        MangaScanResult(mangas: [makeManga('Route Scan Series')]),
      );
      await tester.pump();
      await tester.pump();

      Navigator.of(tester.element(find.text('Reader Route'))).pop();
      await tester.pumpAndSettle();
      expect(scanner.scanCalls, 2);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Route Scan Series'), findsOneWidget);
      expect(find.text('Hidden Scan Series'), findsNothing);
    },
  );

  testWidgets(
    'global retry opt-out surfaces library errors immediately without pending timers',
    (tester) async {
      SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
      final prefs = await SharedPreferences.getInstance();
      final repo = MemoryMangaRepository();
      final coverDir = Directory.systemTemp.createTempSync(
        'hialyth_shell_err_',
      );
      addTearDown(() => coverDir.deleteSync(recursive: true));

      var attempts = 0;
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            libraryProvider.overrideWith(
              (ref) => ++attempts == 1
                  ? Stream<List<Anime>>.error(StateError('db broken'))
                  : Stream.value(<Anime>[]),
            ),
            scannerProvider.overrideWithValue(
              FileDiscoveryService(_UnusedAnimeRepository()),
            ),
            mangaRepoProvider.overrideWithValue(repo),
            mangaCoverDirectoryProvider.overrideWithValue(coverDir),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MediaLibraryShell(),
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('db broken'), findsNothing);
      expect(find.text('Couldn’t load the library.'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('Couldn’t load the library.'), findsNothing);
      expect(find.text('Add folder'), findsOneWidget);
    },
  );

  testWidgets(
    'a failed live manga stream retains titles until retry succeeds',
    (tester) async {
      final stream = StreamController<List<Manga>>();
      addTearDown(stream.close);
      var attempts = 0;
      stream.add([makeManga('Saved series')]);
      await _mountShell(
        tester,
        prefValues: {'library_media_mode': 'manga'},
        size: const Size(320, 640),
        textScale: 1.3,
        mangaStream: () => switch (++attempts) {
          1 => stream.stream,
          2 => Stream.error(StateError('content://private')),
          _ => Stream.value([makeManga('Updated series')]),
        },
      );
      expect(find.text('Saved series'), findsOneWidget);
      stream.addError(StateError('content://private'));
      await tester.pumpAndSettle();
      expect(find.textContaining('private'), findsNothing);
      expect(find.text('Saved series'), findsOneWidget);
      expect(find.text('Showing saved data. Updates failed.'), findsOneWidget);
      // Re-entering the tab creates a new subscription without a prior value.
      await tester.tap(find.byKey(const ValueKey('media-mode-anime')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('media-mode-manga')));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(find.text('Saved series'), findsOneWidget);
      expect(find.text('Showing saved data. Updates failed.'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Updated series'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(attempts, 3);
    },
  );

  testWidgets(
    'a partial scan hides raw warnings and stays usable with the keyboard',
    (tester) async {
      final covers = Directory.systemTemp.createTempSync('hialyth_scan_ui_');
      addTearDown(() => covers.deleteSync(recursive: true));
      final scanner = _ControlledMangaScanner(covers)
        ..pending = Completer<MangaScanResult>();
      final mounted = await _mountShell(
        tester,
        prefValues: {
          'library_media_mode': 'manga',
          'manga_folders': ['/library'],
        },
        size: const Size(568, 320),
        textScale: 1.3,
        mangaScanner: scanner,
      );
      final scan = mounted.container
          .read(mangaScanProvider.notifier)
          .rescanAll();
      scanner.pending!.complete(
        MangaScanResult(
          mangas: [makeManga('Readable')],
          failures: const [
            MangaScanFailure(
              location: 'content://private/Volume.cbz',
              relativePath: 'private/Volume.cbz',
              message: 'FileSystemException: content://private',
            ),
          ],
          warnings: const ['Failed cover: /private/image'],
        ),
      );
      await scan;
      await tester.pumpAndSettle();
      expect(find.textContaining('private'), findsNothing);
      expect(find.text('Skipped: Volume.cbz'), findsOneWidget);
      expect(find.text('1 warning during scan'), findsOneWidget);
      expect(find.text('Try again').hitTestable(), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('manga-search-button')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 130);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('private'), findsNothing);
      expect(
        find.byKey(const ValueKey('manga-search-field')).hitTestable(),
        findsOneWidget,
      );
    },
  );

  for (final manga in [false, true]) {
    testWidgets(
      '${manga ? "manga" : "anime"} details distinguish read failure from missing title',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(568, 320);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        var attempts = 0;
        Stream<T?> read<T>() => ++attempts == 1
            ? Stream<T?>.error(StateError('/private/path'))
            : Stream<T?>.value(null);
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              animeDetailsProvider(7).overrideWith((ref) => read<Anime>()),
              mangaByIdProvider(7).overrideWith((ref) => read<Manga>()),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: manga
                  ? const MangaDetailsScreen(mangaId: 7)
                  : const AnimeDetailsScreen(animeId: 7, heroTag: 'test'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('private'), findsNothing);
        expect(find.text('Title not found'), findsNothing);
        expect(find.text('Couldn’t load title details.'), findsOneWidget);
        expect(find.byTooltip('Back'), findsOneWidget);
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(attempts, 2);
        expect(find.text('Title not found'), findsOneWidget);
        expect(find.text('Try again'), findsNothing);
        expect(find.byTooltip('Back'), findsOneWidget);
      },
    );
  }
}
