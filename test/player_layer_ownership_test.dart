import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/player_screen.dart';
import 'package:nekaido_pre/presentation/player/widgets/mobile_player_overlay.dart';
import 'package:nekaido_pre/presentation/player/widgets/playback_timeline.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_controls.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_dock.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_overlay.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_sidebar.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_status_overlay.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/glass_surface.dart';
import 'package:nekaido_pre/widgets/play_pause_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

class _Backend extends player_fakes.Backend {}

class _ScreenNotifier extends PlayerNotifier {
  _ScreenNotifier(
    super.repository,
    super.prefs, {
    player_fakes.Backend? engine,
  }) : super(
         engine: engine ?? _Backend(),
         discordService: player_fakes.Presence(),
       );

  @override
  Future<void> loadVideo(int animeId, String path) async {}
}

PlayerNotifier _readyNotifier(
  SharedPreferences prefs, {
  required bool sidebarOpen,
  bool isLoading = false,
  String? errorCode,
}) {
  final notifier = PlayerNotifier(
    player_fakes.Repository(),
    prefs,
    engine: _Backend(),
    discordService: player_fakes.Presence(),
  );
  notifier.state = notifier.state.copyWith(
    playback: notifier.state.playback.copyWith(
      videoPath: '/episode.mkv',
      playlist: const ['/episode.mkv', '/episode-2.mkv'],
      position: const Duration(seconds: 20),
      duration: const Duration(seconds: 100),
      playbackSpeed: 1.25,
      isLoading: isLoading,
      errorCode: errorCode,
      isPlaying: false,
    ),
    ui: notifier.state.ui.copyWith(
      isUiVisible: true,
      isPiP: false,
      isSidebarOpen: sidebarOpen,
    ),
  );
  return notifier;
}

Future<SharedPreferences> _prefs([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues({
    'pref_discord': false,
    'has_seen_vpn_warning': true,
    ...values,
  });
  return SharedPreferences.getInstance();
}

Widget _app(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.dark(accent: Colors.green),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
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
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null);
  });

  testWidgets(
    'desktop overlay is hidden, non-interactive and out of semantics while sidebar is open',
    (tester) async {
      final prefs = await _prefs();
      final notifier = _readyNotifier(prefs, sidebarOpen: true);
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: _app(
            Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {},
                  ),
                  const PlayerOverlay(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PlayerDock), findsNothing);
      expect(find.byType(PlayPauseButton), findsNothing);
      expect(find.byType(PlayerControlButton), findsNothing);
      expect(find.byKey(const ValueKey('desktop-player-skip')), findsNothing);
      expect(find.bySemanticsLabel('Play/Pause'), findsNothing);
      expect(find.bySemanticsLabel('Back'), findsNothing);
      expect(tester.takeException(), isNull);

      notifier.toggleSideBar();
      await tester.pumpAndSettle();

      expect(notifier.state.isSidebarOpen, isFalse);
      expect(notifier.state.isUiVisible, isTrue);
      expect(notifier.state.playbackSpeed, 1.25);
      expect(find.byType(PlayerDock), findsOneWidget);
      expect(find.byType(PlayPauseButton), findsOneWidget);
      expect(find.byKey(const ValueKey('desktop-player-back')), findsOneWidget);
      expect(find.byTooltip('Play/Pause'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets(
    'mobile overlay is hidden while sidebar is open and restores controls on close',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final prefs = await _prefs();
      final notifier = _readyNotifier(prefs, sidebarOpen: true);
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: _app(
            const Scaffold(body: MobilePlayerOverlay(title: 'Playback')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('mobile-player-play')), findsNothing);
      expect(find.byKey(const ValueKey('mobile-player-back')), findsNothing);
      expect(find.byType(PlaybackTimeline), findsNothing);
      expect(find.byType(PlayerControlButton), findsNothing);

      notifier.toggleSideBar();
      await tester.pumpAndSettle();

      expect(notifier.state.isSidebarOpen, isFalse);
      expect(notifier.state.playbackSpeed, 1.25);
      expect(find.byKey(const ValueKey('mobile-player-play')), findsOneWidget);
      expect(find.byKey(const ValueKey('mobile-player-back')), findsOneWidget);
      expect(find.byType(PlaybackTimeline), findsOneWidget);
    },
  );

  testWidgets(
    'desktop overlay resolves reduceTransparency into the dock and hides it with the sidebar',
    (tester) async {
      final prefs = await _prefs({'pref_reduce_transparency': true});
      final notifier = _readyNotifier(prefs, sidebarOpen: false);
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: _app(const Scaffold(body: PlayerOverlay())),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<GlassSurface>(
              find.descendant(
                of: find.byType(PlayerDock),
                matching: find.byType(GlassSurface),
              ),
            )
            .reduceTransparency,
        isTrue,
      );
      notifier.toggleSideBar();
      await tester.pumpAndSettle();
      expect(find.byType(PlayerDock), findsNothing);
      expect(find.byType(GlassSurface), findsNothing);
    },
  );

  testWidgets(
    'PlayerScreen hides overlay controls while sidebar is open, tap closes it, and Back closes sidebar before route',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final prefs = await _prefs();
      final notifier = _ScreenNotifier(player_fakes.Repository(), prefs);
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          videoPath: '/episode.mkv',
          playlist: const ['/episode.mkv', '/episode-2.mkv'],
          position: const Duration(seconds: 20),
          duration: const Duration(seconds: 100),
          playbackSpeed: 1.25,
          isLoading: false,
        ),
        ui: notifier.state.ui.copyWith(
          isUiVisible: true,
          isPiP: false,
          isSidebarOpen: true,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: _app(
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PlayerScreen(
                          animeId: 1,
                          videoPath: '/episode.mkv',
                        ),
                      ),
                    ),
                    child: const Text('Open player'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open player'));
      await tester.pumpAndSettle();

      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('fake-video-output')), findsOneWidget);
      expect(find.byType(PlayerSidebar), findsOneWidget);
      expect(find.byType(PlayerOverlay), findsNothing);
      expect(find.byType(PlayerDock), findsNothing);
      expect(find.byKey(const ValueKey('desktop-player-back')), findsNothing);

      // A tap outside the panel closes the sidebar instead of hitting controls.
      await tester.tapAt(const Offset(120, 320));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(notifier.state.isSidebarOpen, isFalse);
      expect(find.byType(PlayerOverlay), findsOneWidget);
      expect(find.byType(PlayerDock), findsOneWidget);
      expect(notifier.state.playbackSpeed, 1.25);
      expect(notifier.state.isUiVisible, isTrue);

      // Reopen and close once with system Back; the second Back pops the route.
      notifier.toggleSideBar();
      await tester.pumpAndSettle();
      expect(find.byType(PlayerOverlay), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PlayerScreen), findsOneWidget);
      expect(notifier.state.isSidebarOpen, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(PlayerScreen, skipOffstage: false), findsNothing);
    },
  );

  testWidgets(
    'PlayerScreen keeps live chrome hidden and subtitles off during loading and error states',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final prefs = await _prefs();
      final notifier = _ScreenNotifier(player_fakes.Repository(), prefs);
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          videoPath: '/episode.mkv',
          playlist: const ['/episode.mkv'],
          isLoading: true,
        ),
        ui: notifier.state.ui.copyWith(
          isUiVisible: true,
          isPiP: false,
          isSidebarOpen: false,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: _app(
            const Scaffold(
              body: PlayerScreen(animeId: 1, videoPath: '/episode.mkv'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(PlayerStatusOverlay), findsOneWidget);
      expect(find.byType(PlayerOverlay), findsNothing);
      expect(find.byType(PlayerDock), findsNothing);
      expect(find.byType(PlayPauseButton), findsNothing);
      final loadingBack = find.byKey(const ValueKey('player-status-back'));
      expect(loadingBack, findsOneWidget);
      expect(tester.getSize(loadingBack), const Size(48, 48));
      expect(tester.takeException(), isNull);

      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          isLoading: false,
          errorCode: 'load',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(PlayerStatusOverlay), findsOneWidget);
      expect(find.byType(PlayerOverlay), findsNothing);
      expect(
        tester.getSize(find.widgetWithText(OutlinedButton, 'Back')).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.widgetWithText(FilledButton, 'Try again')).height,
        greaterThanOrEqualTo(48),
      );
      expect(find.byType(PlayerDock), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PlayerScreen renders and disposes the backend-owned fake video output',
    (tester) async {
      final prefs = await _prefs();
      final backend = _Backend();
      final notifier = _ScreenNotifier(
        player_fakes.Repository(),
        prefs,
        engine: backend,
      );
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: _app(
            const Scaffold(
              body: PlayerScreen(animeId: 1, videoPath: '/episode.mkv'),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('fake-video-output')), findsOneWidget);
      expect(backend.videoOutputs, hasLength(1));
      expect(
        backend.videoOutputs.single.config?.hardwareDecoderProfile,
        'auto-safe',
      );
      expect(backend.videoOutputs.single.disposed, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(backend.videoOutputs.single.disposed, isTrue);
    },
  );
}
