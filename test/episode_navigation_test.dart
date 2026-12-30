import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/player/player_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/widgets/current_row_highlight.dart';
import 'package:nekaido_pre/theme/app_motion.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

const _animeId = 1;
const _checkDelay = Duration(milliseconds: 300);
const _secondTapDelay = Duration(milliseconds: 80);

class _PageObserver extends NavigatorObserver {
  final pages = <PageRoute<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute<dynamic>) pages.add(route);
  }
}

class _NavigationBackend extends player_fakes.Backend {}

class _NavigationNotifier extends PlayerNotifier {
  _NavigationNotifier(super.repository, super.prefs)
    : super(
        engine: _NavigationBackend(),
        discordService: player_fakes.Presence(),
      ) {
    // Use compact player chrome at phone width on the desktop test host.
    state = state.copyWith(ui: state.ui.copyWith(isPiP: true));
  }
}

class _DetailsFixture {
  final _observer = _PageObserver();
  final _repository = player_fakes.Repository();
  final _updates = StreamController<Anime?>.broadcast();
  final paths = List.generate(
    12,
    (i) => 'content://audit/document/orbit-${i + 1}.mp4',
  );
  final idleProbes = <String>{};
  final tapChecks = <String>[];
  final missingOnTap = <String>{};
  final probeOverrides = <String, Object?>{};
  bool delayChecks = false;

  PageRoute<dynamic> get detailsRoute => _observer.pages[1];
  Iterable<PageRoute<dynamic>> get playerPushes => _observer.pages.skip(2);

  void setEpisodes(
    List<String> paths, {
    List<PlaybackEntry> playbackPositions = const [],
    List<String> watchedEpisodes = const [],
  }) {
    final anime = Anime()
      ..id = _animeId
      ..title = 'Orbit'
      ..episodePaths = paths
      ..watchedEpisodes = watchedEpisodes
      ..playbackPositions = playbackPositions;
    _repository.records[_animeId] = anime;
    _updates.add(anime);
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 800),
    double textScale = 1.0,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(_updates.close);
    setEpisodes(paths);

    const documents = MethodChannel('hialyth/android_documents');
    const window = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(documents, (call) async {
      expect(call.method, 'exists');
      final path = call.arguments['uri'] as String;
      if (detailsRoute.isCurrent && probeOverrides.containsKey(path)) {
        tapChecks.add(path);
        final reply = probeOverrides.remove(path);
        if (reply is PlatformException) throw reply;
        return reply;
      }
      // The player's own load check also uses this channel.
      if (delayChecks && detailsRoute.isCurrent) {
        tapChecks.add(path);
        final available = !missingOnTap.contains(path);
        return Future<Object>.delayed(
          _checkDelay,
          () => available ? 'available' : 'missing',
        );
      }
      idleProbes.add(path);
      return true;
    });
    messenger.setMockMethodCallHandler(window, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(documents, null));
    addTearDown(() => messenger.setMockMethodCallHandler(window, null));

    SharedPreferences.setMockInitialValues({'pref_discord': false});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          animeRepoProvider.overrideWithValue(_repository),
          sharedPrefsProvider.overrideWithValue(prefs),
          animeDetailsProvider(_animeId).overrideWith((ref) async* {
            yield _repository.records[_animeId];
            yield* _updates.stream;
          }),
          playerProvider.overrideWith(
            () => _NavigationNotifier(_repository, prefs),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [_observer],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  AppMotion.pageRoute<void>(
                    context,
                    builder: (_) => const AnimeDetailsScreen(
                      animeId: _animeId,
                      heroTag: 'episode-navigation',
                    ),
                  ),
                ),
                child: const Text('Open details'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open details'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      _episode(3),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(_episode(3)),
      alignment: .65,
      duration: Duration.zero,
    );
    await tester.pumpAndSettle();
    expect(idleProbes, containsAll([paths[1], paths[2]]));
  }
}

ScrollPosition _scrollPosition(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position;

Finder _episode(int number) => find.text('Episode $number');

Finder _row(int number) =>
    find.ancestor(of: _episode(number), matching: find.byType(ListTile));

Finder _pendingCue(int number) => find.descendant(
  of: _row(number),
  matching: find.byType(CircularProgressIndicator),
);

void _expectPlayer(_DetailsFixture fixture, WidgetTester tester, String path) {
  expect(fixture.playerPushes, hasLength(1));
  expect(fixture.playerPushes.single.isCurrent, isTrue);
  final player = tester.widget<PlayerScreen>(find.byType(PlayerScreen));
  expect(player.animeId, _animeId);
  expect(player.videoPath, path);
}

void main() {
  for (final second in [2, 3]) {
    testWidgets(
      'episode 2 owns the check when the second tap selects episode $second',
      (tester) async {
        final fixture = _DetailsFixture();
        await fixture.open(tester);
        fixture.delayChecks = true;
        final offset = _scrollPosition(tester).pixels;
        expect(offset, greaterThan(0));

        await tester.tap(_episode(2));
        await tester.pump();
        expect(_pendingCue(2).hitTestable(), findsOneWidget);
        expect(_pendingCue(3), findsNothing);
        expect(_episode(3).hitTestable(), findsOneWidget);

        await tester.pump(_secondTapDelay);
        await tester.tap(_episode(second));
        expect(fixture.tapChecks, [fixture.paths[1]]);

        const beforeResult = Duration(milliseconds: 1);
        await tester.pump(_checkDelay - _secondTapDelay - beforeResult);
        expect(fixture.playerPushes, isEmpty);
        await tester.pump(beforeResult);
        expect(fixture.playerPushes, hasLength(1));
        await tester.pump(_secondTapDelay);
        await tester.pumpAndSettle();
        _expectPlayer(fixture, tester, fixture.paths[1]);
        expect(fixture.tapChecks, [fixture.paths[1]]);

        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(fixture.detailsRoute.isCurrent, isTrue);
        expect(find.byType(PlayerScreen, skipOffstage: false), findsNothing);
        expect(_scrollPosition(tester).pixels, offset);
        expect(_episode(2).hitTestable(), findsOneWidget);
        expect(_pendingCue(2), findsNothing);
      },
    );
  }

  testWidgets(
    'a result during the Details reverse transition cannot open playback',
    (tester) async {
      final fixture = _DetailsFixture();
      await fixture.open(tester);
      fixture.delayChecks = true;

      await tester.tap(_episode(2));
      const reverseElapsed = Duration(milliseconds: 30);
      await tester.pump(_checkDelay - reverseElapsed);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      await tester.pump(reverseElapsed);

      expect(fixture.detailsRoute.animation!.status, AnimationStatus.reverse);
      expect(
        find.byType(AnimeDetailsScreen, skipOffstage: false),
        findsOneWidget,
      );
      expect(fixture.tapChecks, [fixture.paths[1]]);
      expect(fixture.playerPushes, isEmpty);
      await tester.pumpAndSettle();
      expect(find.text('Open details').hitTestable(), findsOneWidget);
      expect(find.byType(PlayerScreen, skipOffstage: false), findsNothing);
      expect(fixture.playerPushes, isEmpty);
    },
  );

  testWidgets('access denial is distinct from absence and retries in place', (
    tester,
  ) async {
    final fixture = _DetailsFixture();
    await fixture.open(tester);
    fixture.probeOverrides[fixture.paths[1]] = PlatformException(
      code: 'access_denied',
      message: 'revoked',
    );

    await tester.tap(_episode(2));
    await tester.pumpAndSettle();
    expect(fixture.detailsRoute.isCurrent, isTrue);
    expect(fixture.playerPushes, isEmpty);
    expect(
      find.descendant(of: _row(2), matching: find.text('File access denied')),
      findsOneWidget,
    );

    fixture.probeOverrides[fixture.paths[1]] = 'available';
    await tester.tap(find.byKey(ValueKey('episode-retry-${fixture.paths[1]}')));
    await tester.pumpAndSettle();
    expect(find.text('File access denied'), findsNothing);
    await tester.tap(_episode(2));
    await tester.pumpAndSettle();
    _expectPlayer(fixture, tester, fixture.paths[1]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'a missing selection stays on Details and another episode opens',
    (tester) async {
      final fixture = _DetailsFixture();
      await fixture.open(tester);
      fixture.missingOnTap.add(fixture.paths[1]);
      fixture.delayChecks = true;

      await tester.tap(_episode(2));
      await tester.pump(_checkDelay);
      await tester.pumpAndSettle();
      expect(fixture.detailsRoute.isCurrent, isTrue);
      expect(fixture.playerPushes, isEmpty);
      expect(
        find.descendant(of: _row(2), matching: find.text('File missing')),
        findsOneWidget,
      );
      expect(find.text('File missing'), findsOneWidget);
      expect(_pendingCue(2), findsNothing);

      await tester.tap(_episode(3));
      await tester.pump(_checkDelay);
      await tester.pumpAndSettle();
      _expectPlayer(fixture, tester, fixture.paths[2]);
      expect(fixture.tapChecks, [fixture.paths[1], fixture.paths[2]]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('removing the selected path makes the pending result stale', (
    tester,
  ) async {
    final fixture = _DetailsFixture();
    await fixture.open(tester);
    final selected = fixture.paths[1];
    fixture.delayChecks = true;
    await tester.tap(_episode(2));
    await tester.pump();
    expect(_pendingCue(2), findsOneWidget);

    fixture.setEpisodes(
      fixture.paths.where((path) => path != selected).toList(),
    );
    // Deliver both snapshots before the next frame; the path still went stale.
    await tester.idle();
    fixture.setEpisodes(fixture.paths);
    await tester.pump();
    expect(find.text('orbit-2.mp4').hitTestable(), findsOneWidget);
    expect(_pendingCue(2), findsNothing);

    await tester.tap(_episode(3));
    await tester.pump(_checkDelay);
    await tester.pumpAndSettle();
    expect(fixture.playerPushes, isEmpty);
    expect(fixture.tapChecks, [selected]);

    await tester.tap(_episode(3));
    await tester.pump(_checkDelay);
    await tester.pumpAndSettle();
    _expectPlayer(fixture, tester, fixture.paths[2]);
    expect(fixture.tapChecks, [selected, fixture.paths[2]]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('episode rows lead with number and resume and decode SAF names', (
    tester,
  ) async {
    final fixture = _DetailsFixture();
    await fixture.open(tester);
    const first =
        'content://com.android.externalstorage.documents/document/'
        'primary%3ADownload%2FSeason%201%2F01.mkv';
    const second =
        'content://com.android.externalstorage.documents/document/'
        'primary%3ADownload%2FSeason%202%2F01.mkv';
    const third =
        'content://com.android.externalstorage.documents/document/'
        'primary%3ADownload%2F%D0%90%D0%BD%D0%B8%D0%BC%D0%B5%2F'
        '%D0%A1%D0%B5%D1%80%D0%B8%D1%8F%2002%20-%20'
        '%D0%AF%D0%BF%D0%BE%D0%BD%D1%81%D0%BA%D0%B8%D0%B9.mkv';
    fixture.setEpisodes(
      [first, second, third],
      playbackPositions: [
        PlaybackEntry()
          ..path = second
          ..position = 125,
      ],
    );
    _scrollPosition(tester).jumpTo(_scrollPosition(tester).maxScrollExtent);
    await tester.pumpAndSettle();

    expect(find.text('Episode 2'), findsOneWidget);
    expect(find.text('Resume at 2:05'), findsOneWidget);
    expect(find.text('Season 1 / 01.mkv'), findsOneWidget);
    expect(find.text('Season 2 / 01.mkv'), findsOneWidget);
    expect(find.text('Серия 02 - Японский.mkv'), findsOneWidget);
    expect(find.textContaining('%3A'), findsNothing);
    expect(find.textContaining('content://'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Resume at 2:05')).dy,
      lessThan(tester.getTopLeft(find.text('Season 2 / 01.mkv')).dy),
    );
    final current = find.ancestor(
      of: find.text('Episode 3'),
      matching: find.byType(CurrentRowHighlight),
    );
    expect(current, findsOneWidget);
    expect(find.byKey(const ValueKey('current-row-bar')), findsOneWidget);
    final currentTile = tester.widget<ListTile>(_row(3));
    expect(currentTile.selected, isTrue);
    expect(currentTile.selectedTileColor, Colors.transparent);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip &&
            widget.message == 'primary:Download/Season 2/01.mkv',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('details primary CTA starts the first episode', (tester) async {
    final fixture = _DetailsFixture();
    await fixture.open(tester);
    _scrollPosition(tester).jumpTo(0);
    await tester.pumpAndSettle();

    final cta = find.byKey(const ValueKey('anime-details-continue'));
    expect(cta, findsOneWidget);
    expect(find.text('Start from episode 1'), findsOneWidget);
    expect(tester.getSize(cta).height, greaterThanOrEqualTo(48));
    await tester.tap(cta);
    await tester.pumpAndSettle();
    _expectPlayer(fixture, tester, fixture.paths.first);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('details primary CTA continues from the next unwatched episode', (
    tester,
  ) async {
    final fixture = _DetailsFixture();
    await fixture.open(tester);
    fixture.setEpisodes(fixture.paths, watchedEpisodes: [fixture.paths.first]);
    _scrollPosition(tester).jumpTo(0);
    await tester.pumpAndSettle();

    final cta = find.byKey(const ValueKey('anime-details-continue'));
    expect(cta, findsOneWidget);
    expect(find.text('Continue from episode 2'), findsOneWidget);
    await tester.tap(cta);
    await tester.pumpAndSettle();
    _expectPlayer(fixture, tester, fixture.paths[1]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('details primary CTA fits 320 dp at 200 percent text', (
    tester,
  ) async {
    final fixture = _DetailsFixture();
    await fixture.open(tester, size: const Size(320, 640), textScale: 2.0);
    _scrollPosition(tester).jumpTo(0);
    await tester.pumpAndSettle();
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
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
