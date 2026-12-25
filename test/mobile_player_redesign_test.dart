import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:nekaido_pre/data/services/aniskip_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/widgets/mobile_player_overlay.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_dock.dart';
import 'package:nekaido_pre/presentation/player/widgets/skip_interval_track_shape.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/player_tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

class _FakePlayerStream extends Fake implements PlayerStream {
  @override
  Stream<Duration> get position => const Stream.empty();
}

class _FakePlayer extends Fake implements Player {
  @override
  PlayerStream get stream => _FakePlayerStream();
}

class _TrackingBackend extends player_fakes.Backend {
  final seeks = <Duration>[];
  int playOrPauseCalls = 0;

  @override
  Player get player => _FakePlayer();

  @override
  Future<void> playOrPause() async => playOrPauseCalls++;

  @override
  Future<void> seek(Duration value) async => seeks.add(value);
}

class _TrackingNotifier extends PlayerNotifier {
  _TrackingNotifier(super.repository, super.prefs, _TrackingBackend backend)
    : super(engine: backend, discordService: player_fakes.Presence());

  final loadedPaths = <String>[];

  @override
  Future<void> loadVideo(int animeId, String path) async {
    loadedPaths.add(path);
    final idx = state.playlist.indexOf(path);
    state = state.copyWith(
      playback: state.playback.copyWith(
        animeId: animeId,
        videoPath: path,
        isLoading: false,
      ),
    );
    if (idx < 0) return;
  }
}

Widget _buildPreviewFrame({
  required PlayerNotifier notifier,
  required SharedPreferences prefs,
  required String title,
  required String episodeLabel,
  VoidCallback? onVideoTap,
}) {
  return ProviderScope(
    overrides: [
      playerProvider.overrideWith(() => notifier),
      sharedPrefsProvider.overrideWithValue(prefs),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              key: const ValueKey('video-surface'),
              behavior: HitTestBehavior.opaque,
              onTap: onVideoTap ?? notifier.toggleUi,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF172730),
                      Color(0xFF28414C),
                      Color(0xFF47374A),
                      Color(0xFF1A2229),
                    ],
                  ),
                ),
              ),
            ),
            MobilePlayerOverlay(title: title, episodeLabel: episodeLabel),
          ],
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await (FontLoader('packages/iconsax_flutter/FlutterIconsax')..addFont(
          rootBundle.load('packages/iconsax_flutter/fonts/FlutterIconsax.ttf'),
        ))
        .load();
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'))).load();
    await (FontLoader('JetBrainsMono')
          ..addFont(rootBundle.load('assets/fonts/JetBrainsMono-Variable.ttf')))
        .load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'pref_discord': false,
      'has_seen_vpn_warning': true,
    });
  });

  group('SkipIntervalTrackShape inline chapters', () {
    test('leaves 2dp gaps on both ends of interior skip segments', () {
      final op = SkipIntervalDb()
        ..startTime = 120
        ..endTime = 210;
      final ed = SkipIntervalDb()
        ..startTime = 1380
        ..endTime = 1470;
      final pieces = SkipIntervalTrackShape.computeInlinePieces(
        trackLeft: 0,
        trackRight: 788,
        durationInSeconds: 1525,
        intervals: [op, ed],
        segmentGap: 2,
      );
      expect(pieces.length, 5);
      expect(pieces[0].isSkip, isFalse);
      expect(pieces[1].isSkip, isTrue);
      expect(pieces[2].isSkip, isFalse);
      expect(pieces[3].isSkip, isTrue);
      expect(pieces[4].isSkip, isFalse);

      expect(pieces[1].left - pieces[0].right, closeTo(2.0, 0.001));
      expect(pieces[2].left - pieces[1].right, closeTo(2.0, 0.001));
      expect(pieces[3].left - pieces[2].right, closeTo(2.0, 0.001));
      expect(pieces[4].left - pieces[3].right, closeTo(2.0, 0.001));
    });

    test('handles segments at start and end edges without outer gaps', () {
      final op = SkipIntervalDb()
        ..startTime = 0
        ..endTime = 90;
      final ed = SkipIntervalDb()
        ..startTime = 900
        ..endTime = 1000;
      final pieces = SkipIntervalTrackShape.computeInlinePieces(
        trackLeft: 10,
        trackRight: 510,
        durationInSeconds: 1000,
        intervals: [op, ed],
        segmentGap: 2,
      );
      expect(pieces.length, 3);
      expect(pieces[0].isSkip, isTrue);
      expect(pieces[0].left, 10);
      expect(pieces[1].isSkip, isFalse);
      expect(pieces[2].isSkip, isTrue);
      expect(pieces[2].right, 510);
      expect(pieces[1].left - pieces[0].right, closeTo(2.0, 0.001));
      expect(pieces[2].left - pieces[1].right, closeTo(2.0, 0.001));
    });
  });

  group('Mobile landscape player verification states', () {
    final skipIntervals = [
      SkipInterval(type: 'op', startTime: 120, endTime: 210),
      SkipInterval(type: 'ed', startTime: 1380, endTime: 1470),
    ];

    Future<(_TrackingBackend, _TrackingNotifier, SharedPreferences)> seed({
      required bool isPlaying,
      required String videoPath,
      required Duration position,
    }) async {
      final prefs = await SharedPreferences.getInstance();
      final backend = _TrackingBackend();
      final notifier = _TrackingNotifier(
        player_fakes.Repository(),
        prefs,
        backend,
      );
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          animeId: 1,
          videoPath: videoPath,
          playlist: const ['/ep1.mkv', '/ep2.mkv', '/ep3.mkv'],
          position: position,
          duration: const Duration(seconds: 1525), // 25:25
          isPlaying: isPlaying,
          isLoading: false,
          skipIntervals: skipIntervals,
        ),
        ui: notifier.state.ui.copyWith(isUiVisible: true),
      );
      return (backend, notifier, prefs);
    }

    testWidgets(
      '1. paused state stays visible with new center & bottom chrome',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(844, 390);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final (_, notifier, prefs) = await seed(
          isPlaying: false,
          videoPath: '/ep2.mkv',
          position: const Duration(seconds: 747), // 12:27
        );
        addTearDown(() {
          if (notifier.mounted) notifier.dispose();
        });

        await tester.pumpWidget(
          _buildPreviewFrame(
            notifier: notifier,
            prefs: prefs,
            title: 'Chainsaw Man',
            episodeLabel: 'Episode 2',
          ),
        );
        await tester.pumpAndSettle();

        // Paused controls remain visible after 4 seconds.
        await tester.pump(const Duration(seconds: 4));
        expect(notifier.state.isUiVisible, isTrue);

        // Dock panel is completely removed.
        expect(find.byType(PlayerDock), findsNothing);

        // Top bar kept.
        expect(
          find.byKey(const ValueKey('mobile-player-back')),
          findsOneWidget,
        );
        expect(find.text('Episode 2'), findsOneWidget);
        expect(find.text('Chainsaw Man'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('mobile-player-subtitles')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('mobile-player-settings')),
          findsOneWidget,
        );

        // Center buttons geometry & styling.
        final prev = find.byKey(const ValueKey('mobile-player-previous'));
        final play = find.byKey(const ValueKey('mobile-player-play'));
        final next = find.byKey(const ValueKey('mobile-player-next'));
        expect(tester.getSize(prev), const Size(48, 48));
        expect(tester.getSize(play), const Size(64, 64));
        expect(tester.getSize(next), const Size(48, 48));
        expect(tester.getCenter(play).dx, closeTo(422, 0.5));
        expect(
          tester.getRect(play).left - tester.getRect(prev).right,
          closeTo(44, 0.5),
        );
        expect(
          tester.getRect(next).left - tester.getRect(play).right,
          closeTo(44, 0.5),
        );
        expect(
          find.descendant(
            of: play,
            matching: find.byIcon(AppIcons.transportPlay),
          ),
          findsOneWidget,
        );

        final playBtn = tester.widget<IconButton>(
          find.descendant(of: play, matching: find.byType(IconButton)),
        );
        expect(
          playBtn.style!.backgroundColor!.resolve({}),
          PlayerTokens.mobileTransportFill,
        );

        // Bottom time & bar aligned with top bar width.
        final timeFinder = find.text('12:27 / 25:25');
        expect(timeFinder, findsOneWidget);
        final sliderRect = tester.getRect(find.byType(Slider));
        final backRect = tester.getRect(
          find.byKey(const ValueKey('mobile-player-back')),
        );
        final settingsRect = tester.getRect(
          find.byKey(const ValueKey('mobile-player-settings')),
        );
        expect(sliderRect.left, closeTo(backRect.left, 0.5));
        expect(sliderRect.right, closeTo(settingsRect.right, 0.5));
        expect(sliderRect.height, greaterThanOrEqualTo(48));

        final theme = SliderTheme.of(tester.element(find.byType(Slider)));
        expect(theme.trackHeight, 3);
        expect(
          (theme.thumbShape! as RoundSliderThumbShape).enabledThumbRadius,
          6,
        );
        expect(theme.inactiveTrackColor, PlayerTokens.mobileTrackInactive);
        expect(
          (theme.trackShape! as SkipIntervalTrackShape).inlineSegments,
          isTrue,
        );
      },
    );

    testWidgets(
      '2. playing state shows pause icon, auto-hides in 3s, tap toggles',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(844, 390);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final (_, notifier, prefs) = await seed(
          isPlaying: true,
          videoPath: '/ep2.mkv',
          position: const Duration(seconds: 747),
        );
        addTearDown(() {
          if (notifier.mounted) notifier.dispose();
        });

        await tester.pumpWidget(
          _buildPreviewFrame(
            notifier: notifier,
            prefs: prefs,
            title: 'Chainsaw Man',
            episodeLabel: 'Episode 2',
          ),
        );
        await tester.pumpAndSettle();

        final play = find.byKey(const ValueKey('mobile-player-play'));
        expect(
          find.descendant(
            of: play,
            matching: find.byIcon(AppIcons.transportPause),
          ),
          findsOneWidget,
        );

        // Trigger 3s auto-hide timer (same flow as playback start).
        notifier.showUi();
        await tester.pump(const Duration(seconds: 3));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(notifier.state.isUiVisible, isFalse);
        expect(play.hitTestable(), findsNothing);

        // Tapping the video brings controls back.
        await tester.tapAt(const Offset(160, 195));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(notifier.state.isUiVisible, isTrue);
        expect(play.hitTestable(), findsOneWidget);

        // Tapping the video again hides controls.
        await tester.tapAt(const Offset(160, 195));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(notifier.state.isUiVisible, isFalse);
        expect(play.hitTestable(), findsNothing);
      },
    );

    testWidgets(
      '3. dragging the thumb grows it to 18dp and updates scrub time',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(844, 390);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final (backend, notifier, prefs) = await seed(
          isPlaying: true,
          videoPath: '/ep2.mkv',
          position: const Duration(seconds: 747),
        );
        addTearDown(() {
          if (notifier.mounted) notifier.dispose();
        });

        await tester.pumpWidget(
          _buildPreviewFrame(
            notifier: notifier,
            prefs: prefs,
            title: 'Chainsaw Man',
            episodeLabel: 'Episode 2',
          ),
        );
        await tester.pumpAndSettle();

        final sliderFinder = find.byType(Slider);
        final rect = tester.getRect(sliderFinder);
        final startX = rect.left + rect.width * (747 / 1525);
        final targetX = rect.left + rect.width * (1000 / 1525);
        final drag = await tester.startGesture(Offset(startX, rect.center.dy));
        await drag.moveTo(Offset(targetX, rect.center.dy));
        await tester.pump();

        final draggingTheme = SliderTheme.of(tester.element(sliderFinder));
        expect(
          (draggingTheme.thumbShape! as RoundSliderThumbShape)
              .enabledThumbRadius,
          9,
        );
        expect(find.text('12:27 / 25:25'), findsNothing);
        expect(find.text('16:40 / 25:25'), findsOneWidget);

        await drag.up();
        await tester.pumpAndSettle();
        expect(backend.seeks, isNotEmpty);
        final releasedTheme = SliderTheme.of(tester.element(sliderFinder));
        expect(
          (releasedTheme.thumbShape! as RoundSliderThumbShape)
              .enabledThumbRadius,
          6,
        );
      },
    );

    testWidgets(
      '4. first episode keeps previous in place dimmed at 35% and untappable',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(844, 390);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final (_, notifier, prefs) = await seed(
          isPlaying: false,
          videoPath: '/ep1.mkv',
          position: const Duration(seconds: 747),
        );
        addTearDown(() {
          if (notifier.mounted) notifier.dispose();
        });

        await tester.pumpWidget(
          _buildPreviewFrame(
            notifier: notifier,
            prefs: prefs,
            title: 'Chainsaw Man',
            episodeLabel: 'Episode 1',
          ),
        );
        await tester.pumpAndSettle();

        final prev = find.byKey(const ValueKey('mobile-player-previous'));
        final play = find.byKey(const ValueKey('mobile-player-play'));
        final next = find.byKey(const ValueKey('mobile-player-next'));
        expect(prev, findsOneWidget);
        expect(
          tester.getRect(play).left - tester.getRect(prev).right,
          closeTo(44, 0.5),
        );
        expect(
          tester
              .widget<Opacity>(
                find.descendant(of: prev, matching: find.byType(Opacity)),
              )
              .opacity,
          0.35,
        );
        expect(
          tester
              .widget<IconButton>(
                find.descendant(of: prev, matching: find.byType(IconButton)),
              )
              .onPressed,
          isNull,
        );
        await tester.tap(prev);
        await tester.pumpAndSettle();
        expect(notifier.loadedPaths, isEmpty);

        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(notifier.loadedPaths, ['/ep2.mkv']);
      },
    );

    testWidgets(
      '5. thumb inside a yellow segment renders played & unplayed yellow',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(844, 390);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final (_, notifier, prefs) = await seed(
          isPlaying: false,
          videoPath: '/ep2.mkv',
          position: const Duration(seconds: 165), // 02:45 inside 02:00-03:30 OP
        );
        addTearDown(() {
          if (notifier.mounted) notifier.dispose();
        });

        await tester.pumpWidget(
          _buildPreviewFrame(
            notifier: notifier,
            prefs: prefs,
            title: 'Chainsaw Man',
            episodeLabel: 'Episode 2',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('02:45 / 25:25'), findsOneWidget);
        final theme = SliderTheme.of(tester.element(find.byType(Slider)));
        final shape = theme.trackShape! as SkipIntervalTrackShape;
        expect(shape.inlineSegments, isTrue);
        expect(shape.skipColor, PlayerTokens.cue);
      },
    );
  });
}
