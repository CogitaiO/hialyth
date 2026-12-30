import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/left_control_panel.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/right_info_panel.dart';
import 'package:nekaido_pre/providers/color_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/utils/os_utils.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _UnusedRepository extends Fake implements AnimeRepository {}

Future<void> _pumpDetails(
  WidgetTester tester, {
  required Size size,
  required TargetPlatform platform,
  required Anime anime,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  SharedPreferences.setMockInitialValues({'pref_discord': false});
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        animeRepoProvider.overrideWithValue(_UnusedRepository()),
        sharedPrefsProvider.overrideWithValue(prefs),
        animeDetailsProvider(anime.id)
            .overrideWith((ref) => Stream.value(anime)),
        animeColorProvider(animeColorTarget(anime))
            .overrideWith((ref) async => null),
      ],
      child: MaterialApp(
        theme: AppTheme.dark().copyWith(platform: platform),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AnimeDetailsScreen(animeId: anime.id, heroTag: 'm6-${anime.id}'),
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
    const documents = MethodChannel('hialyth/android_documents');
    const window = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(documents, (call) async {
      if (call.method == 'exists') return true;
      return null;
    });
    messenger.setMockMethodCallHandler(window, (_) async => false);
  });

  tearDown(() {
    OSUtils.setLauncherForTest(null);
    const documents = MethodChannel('hialyth/android_documents');
    const window = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(documents, null);
    messenger.setMockMethodCallHandler(window, null);
  });

  testWidgets(
    'episode menu previews a correction without changing the library',
    (tester) async {
      final anime = Anime()
        ..id = 1
        ..title = 'Orbit'
        ..episodePaths = ['content://example/document/Orbit%20S01E02.mkv'];
      await _pumpDetails(
        tester,
        size: const Size(390, 800),
        platform: TargetPlatform.android,
        anime: anime,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(EpisodeRow).first,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report a parsing error'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Episode'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '3');
      await tester.ensureVisible(find.text('Preview JSON'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview JSON'));
      await tester.pumpAndSettle();
      final text = tester
          .widget<Text>(find.byKey(const ValueKey('feedback-json')))
          .data!;
      expect(text, contains('"expected": 3'));
      expect(text, contains('"value": 2'));
      expect(text, isNot(contains('Orbit')));
      expect(text, isNot(contains('content:')));
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(anime.title, 'Orbit');
      expect(anime.episodePaths.single, contains('S01E02'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Android details omits open-location actions for content URIs while keeping metadata',
    (tester) async {
      final launched = <String>[];
      OSUtils.setLauncherForTest((path) async => launched.add(path));

      final anime = Anime()
        ..id = 1
        ..title = 'Orbit'
        ..folderPath =
            'content://com.android.externalstorage/tree/primary%3AAnime'
        ..episodePaths = [
          'content://com.android.externalstorage/document/orbit-01.mp4',
        ];

      await _pumpDetails(
        tester,
        size: const Size(390, 800),
        platform: TargetPlatform.android,
        anime: anime,
      );

      expect(find.text('1 episode'), findsOneWidget);
      expect(find.text('Open folder'), findsNothing);

      final titleMore = find.descendant(
        of: find.byType(LeftControlPanel),
        matching: find.byKey(const ValueKey('anime-details-more')),
      );
      await tester.tap(titleMore);
      await tester.pumpAndSettle();
      expect(find.text('Statistics'), findsOneWidget);
      expect(find.text('Open folder in file manager'), findsNothing);

      await tester.tap(find.text('Statistics'));
      await tester.pumpAndSettle();
      expect(find.text('Folder:'), findsOneWidget);
      expect(find.text(anime.folderPath!), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      final episodeMore = find.descendant(
        of: find.byType(EpisodeRow).first,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(episodeMore);
      await tester.pumpAndSettle();
      expect(find.text('Mark as watched'), findsOneWidget);
      expect(find.text('Open file location'), findsNothing);
      expect(launched, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Android details omits open-location actions even for file-path fixtures',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('hialyth-m6-android-');
      addTearDown(() => dir.delete(recursive: true));
      final episode = File('${dir.path}/Orbit - 01.mkv')..createSync();
      final anime = Anime()
        ..id = 2
        ..title = 'Orbit Local'
        ..folderPath = dir.path
        ..episodePaths = [episode.path];

      await _pumpDetails(
        tester,
        size: const Size(390, 800),
        platform: TargetPlatform.android,
        anime: anime,
      );

      expect(find.text('Open folder'), findsNothing);

      final titleMore = find.descendant(
        of: find.byType(LeftControlPanel),
        matching: find.byKey(const ValueKey('anime-details-more')),
      );
      await tester.tap(titleMore);
      await tester.pumpAndSettle();
      expect(find.text('Open folder in file manager'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      final episodeMore = find.descendant(
        of: find.byType(EpisodeRow).first,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(episodeMore);
      await tester.pumpAndSettle();
      expect(find.text('Open file location'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Details without folderPath omits title folder actions on desktop and Android',
    (tester) async {
      for (final entry in [
        (const Size(390, 800), TargetPlatform.android),
        (const Size(1280, 720), TargetPlatform.linux),
      ]) {
        final anime = Anime()
          ..id = 3
          ..title = 'No Folder'
          ..folderPath = null
          ..episodePaths = const [];

        await _pumpDetails(
          tester,
          size: entry.$1,
          platform: entry.$2,
          anime: anime,
        );

        expect(find.text('Open folder'), findsNothing);
        final titleMore = find.descendant(
          of: find.byType(LeftControlPanel),
          matching: find.byKey(const ValueKey('anime-details-more')),
        );
        await tester.tap(titleMore);
        await tester.pumpAndSettle();
        expect(find.text('Statistics'), findsOneWidget);
        expect(find.text('Open folder in file manager'), findsNothing);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Linux details at 1280x720 shows folder actions and passes local paths to file manager',
    (tester) async {
      final launched = <String>[];
      OSUtils.setLauncherForTest((path) async => launched.add(path));

      final dir = Directory.systemTemp.createTempSync('hialyth-m6-linux-');
      addTearDown(() => dir.delete(recursive: true));
      final episode = File('${dir.path}/Orbit - 01.mkv')..createSync();
      final anime = Anime()
        ..id = 4
        ..title = 'Orbit Linux'
        ..folderPath = dir.path
        ..episodePaths = [episode.path];

      await _pumpDetails(
        tester,
        size: const Size(1280, 720),
        platform: TargetPlatform.linux,
        anime: anime,
      );

      final openFolderChip = find.text('Open folder');
      expect(openFolderChip, findsOneWidget);
      await tester.tap(openFolderChip);
      await tester.pumpAndSettle();

      final titleMore = find.descendant(
        of: find.byType(LeftControlPanel),
        matching: find.byKey(const ValueKey('anime-details-more')),
      );
      await tester.tap(titleMore);
      await tester.pumpAndSettle();
      final openManager = find.text('Open folder in file manager');
      expect(openManager, findsOneWidget);
      await tester.tap(openManager);
      await tester.pumpAndSettle();

      final episodeMore = find.descendant(
        of: find.byType(EpisodeRow).first,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(episodeMore);
      await tester.pumpAndSettle();
      final openLocation = find.text('Open file location');
      expect(openLocation, findsOneWidget);
      await tester.tap(openLocation);
      await tester.pumpAndSettle();

      expect(launched, [dir.path, dir.path, dir.path]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'failed status change stays on details and reports a local error',
    (tester) async {
      final anime = Anime()
        ..id = 5
        ..title = 'Orbit Status'
        ..status = AnimeStatus.planned
        ..episodePaths = const ['/anime/01.mkv'];
      await _pumpDetails(
        tester,
        size: const Size(390, 800),
        platform: TargetPlatform.android,
        anime: anime,
      );

      await tester.tap(find.text('Planned').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Completed').last);
      await tester.pumpAndSettle();

      expect(find.byType(AnimeDetailsScreen), findsOneWidget);
      expect(
        find.text('The operation could not be completed. Try again.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'OSUtils guards document URIs, empty paths, and non-desktop platforms',
    () async {
      final launched = <String>[];
      OSUtils.setLauncherForTest((path) async => launched.add(path));

      expect(
        OSUtils.canOpenFolder(
          'content://audit/tree/root',
          platform: TargetPlatform.linux,
        ),
        isFalse,
      );
      expect(
        OSUtils.canOpenFolder('   ', platform: TargetPlatform.linux),
        isFalse,
      );
      expect(
        OSUtils.canOpenFolder('/tmp/anime', platform: TargetPlatform.android),
        isFalse,
      );
      expect(
        OSUtils.canOpenFileLocation(
          'content://audit/document/orbit.mp4',
          platform: TargetPlatform.linux,
        ),
        isFalse,
      );
      expect(
        OSUtils.canOpenFileLocation(
          '/tmp/anime/01.mkv',
          platform: TargetPlatform.android,
        ),
        isFalse,
      );
      expect(
        OSUtils.fileLocationPath(
          '/tmp/anime/01.mkv',
          platform: TargetPlatform.linux,
        ),
        '/tmp/anime',
      );

      await OSUtils.openFolder(
        'content://audit/tree/root',
        platform: TargetPlatform.linux,
      );
      await OSUtils.openFolder('/tmp/anime', platform: TargetPlatform.android);
      await OSUtils.openFolder(' /tmp/anime ', platform: TargetPlatform.linux);
      expect(launched, ['/tmp/anime']);
    },
  );

  test(
    'OSUtils reports failed launchers and nonzero exits without throwing',
    () async {
      OSUtils.setLauncherForTest((path) async {
        throw StateError('launcher unavailable');
      });
      expect(
        await OSUtils.openFolder('/tmp/anime', platform: TargetPlatform.linux),
        isFalse,
      );

      OSUtils.setLauncherForTest(null);
      OSUtils.setProcessRunnerForTest(
        (executable, arguments) async => ProcessResult(1, 2, '', ''),
      );
      addTearDown(() => OSUtils.setProcessRunnerForTest(null));
      expect(
        await OSUtils.openFolder('/tmp/anime', platform: TargetPlatform.linux),
        isFalse,
      );

      OSUtils.setProcessRunnerForTest(
        (executable, arguments) async => ProcessResult(1, 1, '', ''),
      );
      expect(
        await OSUtils.openFolder(r'C:\Anime', platform: TargetPlatform.windows),
        isTrue,
      );
      expect(
        await OSUtils.openFolder('/tmp/anime', platform: TargetPlatform.macOS),
        isFalse,
      );

      OSUtils.setProcessRunnerForTest(
        (executable, arguments) async => ProcessResult(1, 0, '', ''),
      );
      expect(
        await OSUtils.openFolder('/tmp/anime', platform: TargetPlatform.linux),
        isTrue,
      );
    },
  );

  testWidgets(
    'Linux details reports a localized message when the folder launcher fails',
    (tester) async {
      OSUtils.setLauncherForTest((path) async {
        throw StateError('launcher unavailable');
      });
      final dir = Directory.systemTemp.createTempSync('hialyth-m6-fail-');
      addTearDown(() => dir.delete(recursive: true));
      final episode = File('${dir.path}/Orbit - 01.mkv')..createSync();
      final anime = Anime()
        ..id = 6
        ..title = 'Orbit Launcher Failure'
        ..folderPath = dir.path
        ..episodePaths = [episode.path];

      await _pumpDetails(
        tester,
        size: const Size(1280, 720),
        platform: TargetPlatform.linux,
        anime: anime,
      );

      await tester.tap(find.text('Open folder'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not open the folder. Make sure a file manager is available and try again.',
        ),
        findsOneWidget,
      );

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final episodeMore = find.descendant(
        of: find.byType(EpisodeRow).first,
        matching: find.byType(PopupMenuButton<String>),
      );
      await tester.tap(episodeMore);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open file location'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not open the folder. Make sure a file manager is available and try again.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'details title menu reports a localized message when the folder launcher fails',
    (tester) async {
      OSUtils.setLauncherForTest((path) async {
        throw StateError('launcher unavailable');
      });
      final dir = Directory.systemTemp.createTempSync('hialyth-m6-fail-menu-');
      addTearDown(() => dir.delete(recursive: true));
      final episode = File('${dir.path}/Orbit - 01.mkv')..createSync();
      final anime = Anime()
        ..id = 7
        ..title = 'Orbit Menu Launcher Failure'
        ..folderPath = dir.path
        ..episodePaths = [episode.path];

      await _pumpDetails(
        tester,
        size: const Size(1280, 720),
        platform: TargetPlatform.linux,
        anime: anime,
      );

      final titleMore = find.descendant(
        of: find.byType(LeftControlPanel),
        matching: find.byKey(const ValueKey('anime-details-more')),
      );
      await tester.tap(titleMore);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open folder in file manager'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Could not open the folder. Make sure a file manager is available and try again.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
