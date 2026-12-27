import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/left_control_panel.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/right_info_panel.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/metadata_tags.dart';
import 'package:shared_preferences/shared_preferences.dart';

Anime _anime({
  String title = 'Frieren: Beyond Journey’s End',
  List<String> genres = const ['Экшен', 'Драма'],
  String description = 'A journey through memories and friendships.',
  bool watched = true,
}) {
  final paths = ['/anime/Show - 01.mkv', '/anime/Show - 02.mkv'];
  return Anime()
    ..id = 1
    ..title = title
    ..episodePaths = paths
    ..watchedEpisodes = watched ? [paths.first] : const []
    ..status = AnimeStatus.planned
    ..descripion = description
    ..genres = genres
    ..metadataSource = 'anilist'
    ..metadataExternalId = '16498'
    ..ambientColorValue = const Color(0xFF2563EB).toARGB32();
}

Future<void> _mountDetails(
  WidgetTester tester,
  Anime anime, {
  Size size = const Size(390, 800),
  double textScale = 1.0,
  TargetPlatform platform = TargetPlatform.android,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
  final prefs = await SharedPreferences.getInstance();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('window_manager'), (
        call,
      ) async {
        return [
              'isMaximized',
              'isFullScreen',
              'isAlwaysOnTop',
            ].contains(call.method)
            ? false
            : null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null),
  );
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      animeDetailsProvider(anime.id).overrideWith((ref) => Stream.value(anime)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.dark().copyWith(platform: platform),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AnimeDetailsScreen(animeId: anime.id, heroTag: 'test-details'),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('anime details shows progress, genres and metadata source', (
    tester,
  ) async {
    final anime = _anime();
    await _mountDetails(tester, anime);
    expect(tester.takeException(), isNull);

    final progress = find.byKey(const ValueKey('anime-details-progress'));
    expect(progress, findsOneWidget);
    expect(
      tester.widget<LinearProgressIndicator>(progress).value,
      closeTo(.5, .001),
    );
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);

    final genres = find.byKey(const ValueKey('anime-details-genres'));
    expect(genres, findsOneWidget);
    expect(
      find.descendant(of: genres, matching: find.text('Экшен')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: genres, matching: find.text('Драма')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: genres, matching: find.byType(MetadataTag)),
      findsNWidgets(2),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('anime-metadata-source')))
          .data,
      'Source: AniList',
    );
    expect(find.text('Continue from episode 2'), findsOneWidget);
  });

  testWidgets('anime details fits 320 dp at 200 percent text with genres', (
    tester,
  ) async {
    final anime = _anime(
      title: 'A very long anime title with mixed scripts 日本語 that wraps on narrow screens',
      description: List.filled(
        8,
        'A long description with Cyrillic text and 日本語 подробностями, '
        'which wraps across several lines without overflowing.',
      ).join(' '),
      genres: const ['Экшен', 'Приключения', 'Slice of Life'],
      watched: false,
    );
    await _mountDetails(
      tester,
      anime,
      size: const Size(320, 640),
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
    final cta = find.byKey(const ValueKey('anime-details-continue'));
    expect(cta, findsOneWidget);
    final label = find.descendant(
      of: cta,
      matching: find.text('Start from episode 1'),
    );
    expect(label, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
      isFalse,
    );
    expect(
      find.byKey(const ValueKey('anime-details-progress')),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('anime-details-genres')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Приключения'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('anime details uses a two-column desktop layout', (tester) async {
    final anime = _anime();
    await _mountDetails(
      tester,
      anime,
      size: const Size(1280, 720),
      platform: TargetPlatform.linux,
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(LeftControlPanel), findsOneWidget);
    expect(find.byType(RightInfoPanel), findsOneWidget);
    final cta = find.byKey(const ValueKey('anime-details-continue'));
    final description = find.text('Description');
    expect(cta, findsOneWidget);
    expect(description, findsOneWidget);
    expect(
      tester.getRect(cta).right,
      lessThan(tester.getRect(description).left),
    );
    expect(find.byKey(const ValueKey('anime-details-genres')), findsOneWidget);
    expect(find.text('Экшен'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('anime-metadata-source')))
          .data,
      'Source: AniList',
    );
  });
}
