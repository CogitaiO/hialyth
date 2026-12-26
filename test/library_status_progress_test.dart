import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/library/library_components.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpCard(
  WidgetTester tester,
  Anime anime, {
  Size size = const Size(390, 800),
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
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
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 340,
            height: 200,
            child: ContinueWatchingCard(anime: anime),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Continue Watching shows the next episode and saved resume time',
    (tester) async {
      final anime = Anime()
        ..id = 1
        ..title = 'Orbit'
        ..episodePaths = ['/show/1.mkv', '/show/2.mkv', '/show/3.mkv']
        ..watchedEpisodes = ['/show/1.mkv']
        ..playbackPositions = [
          PlaybackEntry()
            ..path = '/show/2.mkv'
            ..position = 125,
        ];
      await _pumpCard(tester, anime);

      expect(find.text('Ep. 2 · 2:05'), findsOneWidget);
      expect(find.byTooltip('Continue from episode 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Continue Watching shows the starting time when no position is saved',
    (tester) async {
      final anime = Anime()
        ..id = 1
        ..title = 'Orbit'
        ..episodePaths = ['/show/1.mkv', '/show/2.mkv']
        ..watchedEpisodes = ['/show/1.mkv'];
      await _pumpCard(tester, anime);

      expect(find.text('Ep. 2 · 0:00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Continue Watching resume label fits compact large-text card', (
    tester,
  ) async {
    final anime = Anime()
      ..id = 1
      ..title = 'A Very Long Title for Compact Layout Testing'
      ..episodePaths = List.generate(12, (i) => '/show/$i.mkv')
      ..watchedEpisodes = List.generate(9, (i) => '/show/$i.mkv')
      ..playbackPositions = [
        PlaybackEntry()
          ..path = '/show/9.mkv'
          ..position = 8 * 60 + 24,
      ];
    await _pumpCard(tester, anime, size: const Size(320, 640), textScale: 2);

    expect(find.text('Ep. 10 · 8:24'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('status counters and Continue Watching update when progress promotes a title', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final stream = StreamController<List<Anime>>();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        libraryProvider.overrideWith((ref) => stream.stream),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await stream.close();
    });
    final countsSub = container.listen(libraryStatusCountsProvider, (_, _) {});
    final resumeSub = container.listen(continueWatchingProvider, (_, _) {});
    addTearDown(countsSub.close);
    addTearDown(resumeSub.close);

    stream.add([
      Anime()
        ..id = 1
        ..title = 'Planned Show'
        ..status = AnimeStatus.planned
        ..episodePaths = ['/show/1.mkv', '/show/2.mkv'],
    ]);
    await Future<void>.delayed(Duration.zero);
    var counts = container.read(libraryStatusCountsProvider);
    expect(counts.countFor(AnimeStatus.planned), 1);
    expect(counts.countFor(AnimeStatus.watching), 0);
    expect(container.read(continueWatchingProvider), isEmpty);

    stream.add([
      Anime()
        ..id = 1
        ..title = 'Planned Show'
        ..status = AnimeStatus.watching
        ..episodePaths = ['/show/1.mkv', '/show/2.mkv']
        ..watchedEpisodes = ['/show/1.mkv']
        ..lastWatchedAt = DateTime(2026, 1, 2)
        ..playbackPositions = [
          PlaybackEntry()
            ..path = '/show/2.mkv'
            ..position = 125,
        ],
    ]);
    await Future<void>.delayed(Duration.zero);
    counts = container.read(libraryStatusCountsProvider);
    expect(counts.countFor(AnimeStatus.planned), 0);
    expect(counts.countFor(AnimeStatus.watching), 1);
    final resumable = container.read(continueWatchingProvider);
    expect(resumable, hasLength(1));
    final next = resumable.single.nextEpisodeToPlay!;
    expect(resumable.single.savedSecondsFor(next), 125);
  });
}
