import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/aniskip_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/widgets/mobile_player_overlay.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_control_fade.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_overlay.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_sidebar.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_status_overlay.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

class _FadeHarness extends StatefulWidget {
  const _FadeHarness({super.key});

  @override
  State<_FadeHarness> createState() => _FadeHarnessState();
}

class _FadeHarnessState extends State<_FadeHarness> {
  bool visible = true;

  void toggle() => setState(() => visible = !visible);

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextButton(
        key: const ValueKey('toggle-fade'),
        onPressed: toggle,
        child: const Text('Toggle'),
      ),
      PlayerControlFade(
        visible: visible,
        duration: const Duration(milliseconds: 300),
        child: TextButton(
          key: const ValueKey('fading-control'),
          onPressed: () {},
          child: const Text('Control'),
        ),
      ),
    ],
  );
}

class _RecordingBackend extends player_fakes.Backend {
  final seeks = <Duration>[];

  @override
  Future<void> seek(Duration value) async => seeks.add(value);
}

Future<PlayerNotifier> _notifier(SharedPreferences prefs) async =>
    PlayerNotifier(
      player_fakes.Repository(),
      prefs,
      engine: player_fakes.Backend(),
      discordService: player_fakes.Presence(),
    );

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'pref_discord': false});
  });

  testWidgets(
    'transparent controls do not hit-test and fade reverses in place',
    (tester) async {
      final harnessKey = GlobalKey<_FadeHarnessState>();
      await tester.pumpWidget(_app(_FadeHarness(key: harnessKey)));
      final control = find.byKey(const ValueKey('fading-control'));

      harnessKey.currentState!.toggle();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final fade = tester.widget<FadeTransition>(
        find.byKey(const ValueKey('player-control-fade')),
      );
      final opacityBeforeReverse = fade.opacity.value;

      harnessKey.currentState!.toggle();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final reversedFade = tester.widget<FadeTransition>(
        find.byKey(const ValueKey('player-control-fade')),
      );
      expect(reversedFade.opacity.value, greaterThan(opacityBeforeReverse));
      expect(tester.getSemantics(control), isNotNull);

      harnessKey.currentState!.toggle();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FadeTransition>(
              find.byKey(const ValueKey('player-control-fade')),
            )
            .opacity
            .value,
        0,
      );
      expect(
        tester
            .widget<IgnorePointer>(
              find
                  .ancestor(of: control, matching: find.byType(IgnorePointer))
                  .first,
            )
            .ignoring,
        isTrue,
      );
      harnessKey.currentState!.toggle();
      await tester.pump();
      expect(
        tester
            .widget<IgnorePointer>(
              find
                  .ancestor(of: control, matching: find.byType(IgnorePointer))
                  .first,
            )
            .ignoring,
        isTrue,
        reason: 'a newly shown control at zero opacity must not hit-test',
      );
      await tester.pump(const Duration(milliseconds: 1));
      expect(
        tester
            .widget<IgnorePointer>(
              find
                  .ancestor(of: control, matching: find.byType(IgnorePointer))
                  .first,
            )
            .ignoring,
        isFalse,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('hidden mobile controls pass taps through to the video', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final notifier = await _notifier(prefs);
    notifier.toggleUi();
    var videoTaps = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(() => notifier),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: _app(
          Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => videoTaps++,
              ),
              const MobilePlayerOverlay(title: 'Playback'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getCenter(find.byType(Stack).last));
    expect(videoTaps, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('desktop skip control is not tappable while overlay is hidden', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final backend = player_fakes.Backend();
    final notifier = PlayerNotifier(
      player_fakes.Repository(),
      prefs,
      engine: backend,
      discordService: player_fakes.Presence(),
    );
    notifier.state = notifier.state.copyWith(
      playback: notifier.state.playback.copyWith(
        activeSkip: SkipInterval(type: 'op', startTime: 10, endTime: 20),
      ),
      ui: notifier.state.ui.copyWith(isUiVisible: false),
    );
    var videoTaps = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(() => notifier),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: _app(
          Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => videoTaps++,
              ),
              const PlayerOverlay(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final skip = find.byKey(const ValueKey('desktop-player-skip'));
    expect(skip, findsOneWidget);
    await tester.tap(skip, warnIfMissed: false);
    expect(videoTaps, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('seek restores hidden controls and resets the auto-hide timer', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final backend = _RecordingBackend();
    final notifier = PlayerNotifier(
      player_fakes.Repository(),
      prefs,
      engine: backend,
      discordService: player_fakes.Presence(),
    );
    notifier.state = notifier.state.copyWith(
      playback: notifier.state.playback.copyWith(isPlaying: true),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    notifier.showUi();
    await tester.pump(const Duration(seconds: 2));
    notifier.seek(const Duration(seconds: 42));
    await tester.pump();

    expect(backend.seeks, [const Duration(seconds: 42)]);
    expect(notifier.state.isUiVisible, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(notifier.state.isUiVisible, isTrue);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(notifier.state.isUiVisible, isFalse);
    notifier.beginUiInteraction();
    expect(notifier.state.isUiVisible, isTrue);
    await tester.pump(const Duration(seconds: 4));
    expect(notifier.state.isUiVisible, isTrue);
    notifier.endUiInteraction();
    await tester.pump(const Duration(milliseconds: 2999));
    expect(notifier.state.isUiVisible, isTrue);
    await tester.pump(const Duration(milliseconds: 1));
    expect(notifier.state.isUiVisible, isFalse);
    notifier.dispose();
  });

  testWidgets(
    'hidden PlayerControlFade excludes focus as well as taps and semantics',
    (tester) async {
      final harnessKey = GlobalKey<_FadeHarnessState>();
      await tester.pumpWidget(_app(_FadeHarness(key: harnessKey)));
      final control = find.byKey(const ValueKey('fading-control'));
      harnessKey.currentState!.toggle();
      await tester.pumpAndSettle();

      final excludeFocus = tester.widget<ExcludeFocus>(
        find.ancestor(of: control, matching: find.byType(ExcludeFocus)).first,
      );
      expect(excludeFocus.excluding, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(Focus.of(tester.element(control)).hasFocus, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'mobile overlay enforces 48dp targets, JetBrainsMono timecode, scrub preview, and neutral track dialog',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final prefs = await SharedPreferences.getInstance();
      final backend = _RecordingBackend();
      final notifier = PlayerNotifier(
        player_fakes.Repository(),
        prefs,
        engine: backend,
        discordService: player_fakes.Presence(),
      );
      final audio = PlaybackAudioTrack('eng', 'English', 'eng');
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          animeId: 1,
          videoPath: '/ep2.mkv',
          playlist: ['/ep1.mkv', '/ep2.mkv', '/ep3.mkv'],
          position: const Duration(seconds: 20),
          duration: const Duration(seconds: 100),
          isLoading: false,
        ),
        tracks: notifier.state.tracks.copyWith(
          audioTracks: [audio],
          currentAudio: audio,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(accent: Colors.green),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: MobilePlayerOverlay(title: 'Test')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final key in [
        'mobile-player-back',
        'mobile-player-subtitles',
        'mobile-player-settings',
        'mobile-player-previous',
        'mobile-player-play',
        'mobile-player-next',
      ]) {
        final size = tester.getSize(find.byKey(ValueKey(key)));
        expect(size.width, greaterThanOrEqualTo(48), reason: '$key width');
        expect(size.height, greaterThanOrEqualTo(48), reason: '$key height');
      }
      expect(
        tester.getSize(find.byType(Slider)).height,
        greaterThanOrEqualTo(48),
      );

      final timeLabel = tester.widget<Text>(find.text('00:20 / 01:40'));
      expect(timeLabel.style?.fontFamily, 'JetBrainsMono');
      expect(
        timeLabel.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );

      // Scrub preview updates timecode without seeking, and cancel restores it.
      final sliderRect = tester.getRect(find.byType(Slider));
      final drag = await tester.startGesture(
        sliderRect.centerLeft + const Offset(40, 0),
      );
      await drag.moveBy(const Offset(160, 0));
      await tester.pump();
      expect(backend.seeks, isEmpty);
      expect(find.text('00:20 / 01:40'), findsNothing);
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(backend.seeks, isEmpty);
      expect(find.text('00:20 / 01:40'), findsOneWidget);

      // Opening the track selector resolves the app accent instead of white.
      await tester.tap(find.byKey(const ValueKey('mobile-player-subtitles')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Tab).first);
      await tester.pumpAndSettle();
      final selectedText = tester.widget<Text>(find.text('English'));
      final accent = Theme.of(tester.element(find.text('English')))
          .colorScheme
          .primary;
      expect(selectedText.style?.color, accent);
      expect(selectedText.style?.color, isNot(Colors.white));
      Navigator.of(tester.element(find.text('English'))).pop();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('PlayerStatusOverlay buttons satisfy 48dp touch target height', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        PlayerStatusOverlay(
          loading: false,
          errorCode: 'missing',
          onRetry: () {},
          onBack: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.widgetWithText(OutlinedButton, 'Back')).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.widgetWithText(FilledButton, 'Try again')).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets(
    'PlayerStatusOverlay distinguishes missing, denied and unavailable',
    (tester) async {
      const cases = {
        'missing': ('File missing', 'The file was not found'),
        'accessDenied': ('File access denied', 'Storage access was denied'),
        'unavailable': (
          'Video temporarily unavailable',
          'Storage did not respond',
        ),
        'timeout': ('Video temporarily unavailable', 'Storage did not respond'),
        'incomplete': ('Could not verify this video', 'incomplete details'),
      };
      for (final entry in cases.entries) {
        await tester.pumpWidget(
          _app(
            PlayerStatusOverlay(
              loading: false,
              errorCode: entry.key,
              onRetry: () {},
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(entry.value.$1), findsOneWidget);
        expect(find.textContaining(entry.value.$2), findsOneWidget);
      }
    },
  );

  testWidgets(
    'closed PlayerSidebar excludes focus and Back closes open sidebar before popping',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final notifier = await _notifier(prefs);
      final anime = Anime()
        ..id = 1
        ..title = 'Sidebar Test'
        ..episodePaths = ['/ep1.mkv', '/ep2.mkv'];
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          animeId: 1,
          videoPath: '/ep1.mkv',
          playlist: ['/ep1.mkv', '/ep2.mkv'],
        ),
      );
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(prefs),
            animeDetailsProvider(1).overrideWith((ref) => Stream.value(anime)),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => Consumer(
                        builder: (ctx, ref, _) {
                          final isSidebarOpen = ref.watch(
                            playerProvider.select((s) => s.isSidebarOpen),
                          );
                          return PopScope(
                            canPop: !isSidebarOpen,
                            onPopInvokedWithResult: (didPop, _) {
                              if (!didPop && isSidebarOpen) {
                                notifier.toggleSideBar();
                              }
                            },
                            child: Scaffold(
                              body: Stack(
                                children: [
                                  Focus(
                                    focusNode: focusNode,
                                    autofocus: true,
                                    child: const SizedBox.expand(),
                                  ),
                                  PlayerSidebar(playerFocusNode: focusNode),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  child: const Text('Push'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Push'));
      await tester.pumpAndSettle();

      // Closed sidebar excludes focus.
      expect(
        tester
            .widget<ExcludeFocus>(
              find
                  .descendant(
                    of: find.byType(PlayerSidebar),
                    matching: find.byType(ExcludeFocus),
                  )
                  .first,
            )
            .excluding,
        isTrue,
      );

      // Open sidebar, first Back closes sidebar without leaving player.
      notifier.toggleSideBar();
      await tester.pumpAndSettle();
      expect(notifier.state.isSidebarOpen, isTrue);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(notifier.state.isSidebarOpen, isFalse);
      expect(find.byType(PlayerSidebar), findsOneWidget);

      // Second Back pops the player route.
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byType(PlayerSidebar), findsNothing);
    },
  );

  testWidgets('sidebar decodes SAF labels and disambiguates duplicate names', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final prefs = await SharedPreferences.getInstance();
    final notifier = await _notifier(prefs);
    String safDocument(String path) =>
        'content://com.android.externalstorage.documents/document/'
        '${Uri.encodeComponent('primary:$path')}';
    final first = safDocument(
      'Download/Season 1/[NC-Raws] Show - 01 [1080p].mkv',
    );
    final second = safDocument(
      'Download/Season 2/[NC-Raws] Show - 01 [1080p].mkv',
    );
    final third = safDocument('Download/Аниме/Серия 02 - Японский.mkv');
    final anime = Anime()
      ..id = 1
      ..title = 'Sidebar Labels'
      ..episodePaths = [first, second, third];
    notifier.state = notifier.state.copyWith(
      playback: notifier.state.playback.copyWith(
        animeId: 1,
        videoPath: first,
        playlist: [first, second, third],
        isLoading: false,
        isPlaying: false,
      ),
      ui: notifier.state.ui.copyWith(isUiVisible: true, isSidebarOpen: true),
    );
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith(() => notifier),
          sharedPrefsProvider.overrideWithValue(prefs),
          animeDetailsProvider(1).overrideWith((ref) => Stream.value(anime)),
        ],
        child: _app(
          Stack(children: [PlayerSidebar(playerFocusNode: focusNode)]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Season 1 / [NC-Raws] Show - 01 [1080p].mkv'),
      findsOneWidget,
    );
    expect(
      find.text('Season 2 / [NC-Raws] Show - 01 [1080p].mkv'),
      findsOneWidget,
    );
    expect(find.text('Серия 02 - Японский.mkv'), findsOneWidget);
    expect(find.textContaining('%3A'), findsNothing);
    expect(find.textContaining('content://'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip &&
            widget.message ==
                'primary:Download/Season 1/[NC-Raws] Show - 01 [1080p].mkv',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'auto-next Cancel stops countdown once and letting it finish opens one next episode',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final completed = StreamController<bool>.broadcast();
      addTearDown(completed.close);
      final backend = _AutoNextBackend(completed.stream);
      final repo = player_fakes.Repository()
        ..records[1] = (Anime()
          ..id = 1
          ..title = 'Next Test'
          ..episodePaths = ['/ep1.mkv', '/ep2.mkv']);
      final notifier = PlayerNotifier(
        repo,
        prefs,
        engine: backend,
        discordService: player_fakes.Presence(),
      );
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          animeId: 1,
          videoPath: '/ep1.mkv',
          playlist: ['/ep1.mkv', '/ep2.mkv'],
          isLoading: false,
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());

      // First completion: cancel prevents auto-next.
      completed.add(true);
      await tester.pump();
      expect(notifier.state.isVideoCompleted, isTrue);
      notifier.cancelAutoPlay();
      await tester.pump(const Duration(seconds: 6));
      expect(backend.opened, isEmpty);

      // Second completion: countdown finishes and triggers loadVideo('/ep2.mkv').
      completed.add(true);
      await tester.pump();
      expect(notifier.state.isVideoCompleted, isTrue);
      await tester.pump(const Duration(seconds: 5));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(notifier.state.videoPath, '/ep2.mkv');
      expect(notifier.state.errorCode, 'missing');
      notifier.dispose();
    },
  );

  testWidgets('opening the speed menu keeps controls visible past auto-hide', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final prefs = await SharedPreferences.getInstance();
    final notifier = PlayerNotifier(
      player_fakes.Repository(),
      prefs,
      engine: player_fakes.Backend(),
      discordService: player_fakes.Presence(),
    );
    addTearDown(() {
      if (notifier.mounted) notifier.dispose();
    });
    notifier.state = notifier.state.copyWith(
      playback: notifier.state.playback.copyWith(
        videoPath: '/episode.mkv',
        isLoading: false,
        isPlaying: true,
        position: const Duration(seconds: 10),
        duration: const Duration(seconds: 100),
      ),
    );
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

    await tester.tap(find.byTooltip('Speed'));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<double>), findsWidgets);
    expect(notifier.state.isUiVisible, isTrue);
    await tester.pump(const Duration(seconds: 5));
    expect(notifier.state.isUiVisible, isTrue);

    await tester.tapAt(const Offset(4, 600));
    await tester.pumpAndSettle();
    expect(notifier.state.isUiVisible, isTrue);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 1));
    expect(notifier.state.isUiVisible, isFalse);
  });
}

class _AutoNextBackend extends player_fakes.Backend {
  _AutoNextBackend(this._completed);
  final Stream<bool> _completed;

  @override
  Stream<bool> get completedStream => _completed;
}
