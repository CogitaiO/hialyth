import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_overlay.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_sidebar.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_subtitle_layer.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

class _PlayerStream extends Fake implements PlayerStream {
  @override
  Stream<Duration> get position => const Stream.empty();
}

class _Player extends Fake implements Player {
  @override
  PlayerStream get stream => _PlayerStream();
}

class _Backend extends player_fakes.Backend {
  @override
  Player get player => _Player();
}

Future<Widget> _harness({
  required bool sidebarOpen,
  required FocusNode focusNode,
}) async {
  SharedPreferences.setMockInitialValues({
    'pref_discord': false,
    'has_seen_vpn_warning': true,
  });
  final prefs = await SharedPreferences.getInstance();
  final notifier = PlayerNotifier(
    player_fakes.Repository(),
    prefs,
    engine: _Backend(),
    discordService: player_fakes.Presence(),
  );
  const playlist = [
    '/episode-1.mkv',
    '/episode-2.mkv',
    '/episode-3.mkv',
    '/episode-4.mkv',
    '/episode-5.mkv',
    '/episode-6.mkv',
  ];
  notifier.state = notifier.state.copyWith(
    playback: notifier.state.playback.copyWith(
      animeId: 1,
      videoPath: '/episode-2.mkv',
      playlist: playlist,
      position: const Duration(seconds: 42),
      duration: const Duration(minutes: 24),
      isLoading: false,
      isPlaying: false,
    ),
    ui: notifier.state.ui.copyWith(
      isUiVisible: true,
      isPiP: false,
      isSidebarOpen: sidebarOpen,
    ),
  );
  final anime = Anime()
    ..id = 1
    ..title = 'Orbit of the Quiet Star'
    ..coverUrl = null
    ..episodePaths = playlist;
  return ProviderScope(
    overrides: [
      playerProvider.overrideWith(() => notifier),
      sharedPrefsProvider.overrideWithValue(prefs),
      animeDetailsProvider(1).overrideWith((ref) => Stream.value(anime)),
    ],
    child: MaterialApp(
      theme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF1B2B35),
                    Color(0xFF3A2D3E),
                    Color(0xFF101418),
                  ],
                ),
              ),
            ),
            PlayerSubtitleLayer(
              subtitleStream: const Stream<List<String>>.empty(),
              initialSubtitle: const [
                'Первая строка субтитров',
                'Second line with mixed text',
              ],
              sidebarOpen: sidebarOpen,
            ),
            if (!sidebarOpen) const PlayerOverlay(),
            if (sidebarOpen) PlayerSidebar(playerFocusNode: focusNode),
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

  for (final state in const [
    (Size(1280, 720), false, 'player_subtitles_1280x720.png'),
    (Size(1280, 720), true, 'player_subtitles_sidebar_1280x720.png'),
    (Size(800, 360), false, 'player_subtitles_800x360.png'),
    (Size(800, 360), true, 'player_subtitles_sidebar_800x360.png'),
    (Size(390, 844), true, 'player_subtitles_sidebar_390x844.png'),
  ]) {
    testWidgets('player golden ${state.$3}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = state.$1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      await tester.pumpWidget(
        await _harness(sidebarOpen: state.$2, focusNode: focusNode),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/${state.$3}'),
      );
    });
  }
}
