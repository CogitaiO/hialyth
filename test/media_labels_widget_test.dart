import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/right_info_panel.dart';
import 'package:nekaido_pre/presentation/manga/manga_library_screen.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/color_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_navigation.dart';

class _EmptyMangaRepository extends Fake implements MangaRepository {
  @override
  Stream<List<Manga>> watchLibrary() async* {
    yield const [];
  }
}

class _UnusedAnimeRepository extends Fake implements AnimeRepository {}

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('manga folder sheet shows readable disambiguated labels', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    const download =
        'content://com.android.externalstorage.documents/tree/'
        'primary%3ADownload%2FManga';
    const anime =
        'content://com.android.externalstorage.documents/tree/'
        'primary%3AAnime%2FManga';
    SharedPreferences.setMockInitialValues({
      'has_seen_vpn_warning': true,
      'manga_folders': [download, anime],
    });
    final prefs = await SharedPreferences.getInstance();
    final coverDir = Directory.systemTemp.createTempSync(
      'hialyth_labels_cover_',
    );
    addTearDown(() => coverDir.delete(recursive: true));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          mangaRepoProvider.overrideWithValue(_EmptyMangaRepository()),
          mangaCoverDirectoryProvider.overrideWithValue(coverDir),
          mangaFolderPickerProvider.overrideWithValue(() async => null),
        ],
        child: _app(const MangaLibraryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await openMangaFolders(tester);
    await tester.pumpAndSettle();

    expect(find.text('Manga folders'), findsOneWidget);
    expect(find.text('Download / Manga'), findsOneWidget);
    expect(find.text('Anime / Manga'), findsOneWidget);
    expect(find.textContaining('content://'), findsNothing);
    expect(find.textContaining('%3A'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip && widget.message == 'primary:Download/Manga',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings library folders show readable disambiguated labels', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const window = MethodChannel('window_manager');
    messenger.setMockMethodCallHandler(
      window,
      (call) async =>
          ['isMaximized', 'isFullScreen', 'isAlwaysOnTop'].contains(call.method)
          ? false
          : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(window, null));

    const download =
        'content://com.android.externalstorage.documents/tree/'
        'primary%3ADownload%2FAnime%2FManga';
    const archive =
        'content://com.android.externalstorage.documents/tree/'
        'primary%3AArchive%2FAnime%2FManga';
    const cyrillic =
        'content://com.android.externalstorage.documents/tree/'
        'primary%3A%D0%9C%D0%B0%D0%BD%D0%B3%D0%B0%2F'
        '%D0%A1%D0%B5%D1%80%D0%B8%D0%B8';
    SharedPreferences.setMockInitialValues({
      'has_seen_vpn_warning': true,
      'library_folders': [download, archive, cyrillic],
    });
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          animeRepoProvider.overrideWithValue(_UnusedAnimeRepository()),
        ],
        child: _app(const SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Library'));
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();

    expect(find.text('Library folders'), findsOneWidget);
    expect(find.text('Download / Anime / Manga'), findsOneWidget);
    expect(find.text('Archive / Anime / Manga'), findsOneWidget);
    expect(find.text('Манга / Серии'), findsOneWidget);
    expect(find.text('Anime / Manga'), findsNothing);
    expect(find.textContaining('content://'), findsNothing);
    expect(find.textContaining('%3A'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip &&
            widget.message == 'primary:Download/Anime/Manga',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('episode rows keep resume and label readable at 200% text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const documents = MethodChannel('hialyth/android_documents');
    messenger.setMockMethodCallHandler(
      documents,
      (call) async => call.method == 'exists' ? true : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    const window = MethodChannel('window_manager');
    messenger.setMockMethodCallHandler(
      window,
      (call) async =>
          ['isMaximized', 'isFullScreen', 'isAlwaysOnTop'].contains(call.method)
          ? false
          : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(window, null));

    SharedPreferences.setMockInitialValues({
      'has_seen_vpn_warning': true,
      'pref_discord': false,
    });
    final prefs = await SharedPreferences.getInstance();
    const first =
        'content://com.android.externalstorage.documents/document/'
        'primary%3ADownload%2FSeason%201%2F01.mkv';
    const second =
        'content://com.android.externalstorage.documents/document/'
        'primary%3ADownload%2FSeason%202%2F01.mkv';
    final anime = Anime()
      ..id = 1
      ..title = 'A very long anime title that tests wrapping on a narrow phone'
      ..episodePaths = [first, second]
      ..playbackPositions = [
        PlaybackEntry()
          ..path = second
          ..position = 125,
      ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          animeRepoProvider.overrideWithValue(_UnusedAnimeRepository()),
          animeDetailsProvider(1).overrideWith((ref) => Stream.value(anime)),
          animeColorProvider(animeColorTarget(anime))
              .overrideWith((ref) async => null),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const AnimeDetailsScreen(
            animeId: 1,
            heroTag: 'media-labels-scale',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final scroll = find
        .descendant(
          of: find.byType(RightInfoPanel),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Episode 2'),
      160,
      scrollable: scroll,
    );
    await tester.pumpAndSettle();

    expect(find.text('Episode 2'), findsOneWidget);
    expect(find.text('Resume at 2:05'), findsOneWidget);
    expect(find.text('Season 2 / 01.mkv'), findsOneWidget);
    expect(find.textContaining('%3A'), findsNothing);
    expect(find.textContaining('content://'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
