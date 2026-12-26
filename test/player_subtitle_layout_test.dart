import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:nekaido_pre/data/services/aniskip_service.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/widgets/mobile_player_overlay.dart';
import 'package:nekaido_pre/presentation/player/widgets/playback_timeline.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_chrome_metrics.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_dock.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_identity.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_overlay.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_progress_bar.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_subtitle_layer.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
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

class _Backend extends player_fakes.Backend {
  @override
  Player get player => _FakePlayer();
}

PlayerNotifier _readyNotifier(
  SharedPreferences prefs, {
  bool sidebarOpen = false,
  bool hasSkip = false,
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
      activeSkip: hasSkip
          ? SkipInterval(type: 'op', startTime: 10, endTime: 20)
          : null,
    ),
    ui: notifier.state.ui.copyWith(
      isUiVisible: true,
      isPiP: false,
      isSidebarOpen: sidebarOpen,
    ),
  );
  return notifier;
}

Future<void> _pumpHarness(
  WidgetTester tester, {
  required Size size,
  required double textScale,
  required bool mobile,
  required List<String> subtitles,
  bool sidebarOpen = false,
  bool hasSkip = true,
  EdgeInsets safeArea = EdgeInsets.zero,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({
    'pref_discord': false,
    'has_seen_vpn_warning': true,
  });
  final prefs = await SharedPreferences.getInstance();
  final notifier = _readyNotifier(
    prefs,
    sidebarOpen: sidebarOpen,
    hasSkip: hasSkip,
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
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            padding: safeArea,
            viewPadding: safeArea,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              PlayerSubtitleLayer(
                subtitleStream: const Stream<List<String>>.empty(),
                initialSubtitle: subtitles,
                sidebarOpen: sidebarOpen,
                hasSkip: hasSkip,
                mobileStyle: mobile,
              ),
              if (mobile)
                const MobilePlayerOverlay(
                  title: 'Test title',
                  episodeLabel: 'Episode 2',
                )
              else
                const PlayerOverlay(),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<String> _subtitleLines(int count) => [
  for (var i = 0; i < count; i++)
    i == 0
        ? 'Первая строка субтитров'
        : 'Subtitle line ${i + 1} with mixed Latin text',
];

void _expectNoOverlap(Rect first, Rect second, String reason) {
  expect(
    first.overlaps(second),
    isFalse,
    reason: '$reason: $first overlaps $second',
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

  group('PlayerSubtitleGeometry', () {
    test('reserves safe area, chrome and sidebar width', () {
      const viewport = Size(1280, 720);
      const safeArea = EdgeInsets.fromLTRB(24, 40, 16, 24);
      const top = 120.0;
      const bottom = 176.0;
      final full = PlayerSubtitleGeometry.resolve(
        viewport: viewport,
        safeArea: safeArea,
        sidebarOpen: false,
        sidebarWidth: 360,
        topChromeHeight: top,
        bottomChromeHeight: bottom,
        topGap: 0,
        bottomGap: 0,
        horizontalPadding: 16,
      );
      expect(full.visible, isTrue);
      expect(full.textRegion.top, 40 + top);
      expect(full.bottomInset, 24 + bottom);
      expect(full.textRegion.bottom, 720 - 24 - bottom);
      expect(full.textRegion.left, 24 + 16);
      expect(full.textRegion.width, 1280 - 24 - 16 - 32);
      expect(full.region.right, 1280 - 16);

      final sidebar = PlayerSubtitleGeometry.resolve(
        viewport: viewport,
        safeArea: safeArea,
        sidebarOpen: true,
        sidebarWidth: PlayerChromeMetrics.sidebarWidthFor(viewport.width),
        topChromeHeight: top,
        bottomChromeHeight: bottom,
        topGap: 0,
        bottomGap: 0,
        horizontalPadding: 16,
      );
      expect(sidebar.visible, isTrue);
      expect(sidebar.region.right, 1280 - 360);
      expect(sidebar.textRegion.right, 1280 - 360 - 16);
      expect(sidebar.textRegion.width, 1280 - 360 - 24 - 32);

      final fullWidthSidebar = PlayerSubtitleGeometry.resolve(
        viewport: const Size(320, 640),
        safeArea: EdgeInsets.zero,
        sidebarOpen: true,
        sidebarWidth: PlayerChromeMetrics.sidebarWidthFor(320),
        topChromeHeight: top,
        bottomChromeHeight: bottom,
      );
      expect(fullWidthSidebar.visible, isFalse);
      expect(fullWidthSidebar.textRegion.width, 0);
    });

    test('hides when vertical chrome consumes the viewport', () {
      final geometry = PlayerSubtitleGeometry.resolve(
        viewport: const Size(800, 360),
        safeArea: const EdgeInsets.only(top: 32, bottom: 24),
        sidebarOpen: false,
        sidebarWidth: 0,
        topChromeHeight: 200,
        bottomChromeHeight: 220,
      );
      expect(geometry.visible, isFalse);
    });
  });

  group('PlayerSubtitleLayer against player chrome', () {
    for (final textScale in [1.0, 1.3, 2.0]) {
      for (final lines in [1, 2, 3]) {
        testWidgets(
          'desktop 1280x720 keeps $lines subtitle lines clear at scale $textScale',
          (tester) async {
            await _pumpHarness(
              tester,
              size: const Size(1280, 720),
              textScale: textScale,
              mobile: false,
              subtitles: _subtitleLines(lines),
            );
            expect(tester.takeException(), isNull);
            final subtitle = find.byKey(const ValueKey('player-subtitles'));
            expect(subtitle, findsOneWidget);
            final subtitleRect = tester.getRect(subtitle);
            expect(subtitleRect.width, greaterThan(0));
            expect(subtitleRect.height, greaterThan(0));
            expect(subtitleRect.bottom, lessThanOrEqualTo(720));

            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byType(PlayerDock)),
              'desktop dock',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byType(PlaybackTimeline)),
              'desktop timeline',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byKey(const ValueKey('desktop-player-skip'))),
              'desktop skip',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byKey(const ValueKey('desktop-player-back'))),
              'desktop top action',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byType(PlayerIdentity)),
              'desktop identity',
            );
          },
        );
      }
    }

    for (final size in const [Size(390, 844), Size(800, 360), Size(844, 390)]) {
      for (final textScale in [1.0, 1.3, 2.0]) {
        testWidgets(
          'mobile ${size.width.toInt()}x${size.height.toInt()} keeps three subtitle lines clear at scale $textScale',
          (tester) async {
            await _pumpHarness(
              tester,
              size: size,
              textScale: textScale,
              mobile: true,
              subtitles: _subtitleLines(3),
              safeArea: const EdgeInsets.fromLTRB(0, 24, 0, 16),
            );
            expect(tester.takeException(), isNull);
            final subtitle = find.byKey(const ValueKey('player-subtitles'));
            expect(subtitle, findsOneWidget);
            final subtitleRect = tester.getRect(subtitle);
            expect(subtitleRect.width, greaterThan(0));
            expect(subtitleRect.height, greaterThan(0));
            expect(subtitleRect.bottom, lessThanOrEqualTo(size.height));

            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byType(PlayerTimeLabel)),
              'mobile time label',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byType(PlaybackTimeline)),
              'mobile timeline',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byKey(const ValueKey('mobile-player-skip'))),
              'mobile skip',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byKey(const ValueKey('mobile-player-back'))),
              'mobile back action',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(
                find.byKey(const ValueKey('mobile-player-subtitles')),
              ),
              'mobile subtitles action',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(
                find.byKey(const ValueKey('mobile-player-settings')),
              ),
              'mobile settings action',
            );
            _expectNoOverlap(
              subtitleRect,
              tester.getRect(find.byType(PlayerIdentity)),
              'mobile identity',
            );
          },
        );
      }
    }

    testWidgets('sidebar constrains subtitles to the left region', (
      tester,
    ) async {
      await _pumpHarness(
        tester,
        size: const Size(800, 360),
        textScale: 2.0,
        mobile: true,
        subtitles: _subtitleLines(2),
        sidebarOpen: true,
      );
      expect(tester.takeException(), isNull);
      final subtitle = find.byKey(const ValueKey('player-subtitles'));
      expect(subtitle, findsOneWidget);
      final rect = tester.getRect(subtitle);
      expect(rect.right, lessThanOrEqualTo(800 - 360));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(find.byKey(const ValueKey('mobile-player-play')), findsNothing);
      expect(find.byType(PlayerDock), findsNothing);
    });

    testWidgets('full-width sidebar hides subtitles and semantics', (
      tester,
    ) async {
      await _pumpHarness(
        tester,
        size: const Size(320, 640),
        textScale: 1.0,
        mobile: true,
        subtitles: const ['Hidden subtitle under full-width sidebar'],
        sidebarOpen: true,
      );
      expect(find.byKey(const ValueKey('player-subtitles')), findsNothing);
      expect(
        find.bySemanticsLabel('Hidden subtitle under full-width sidebar'),
        findsNothing,
      );
    });

    testWidgets('subtitle layer is non-interactive', (tester) async {
      var taps = 0;
      SharedPreferences.setMockInitialValues({
        'pref_discord': false,
        'has_seen_vpn_warning': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final notifier = _readyNotifier(prefs);
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps++,
                  ),
                  const PlayerSubtitleLayer(
                    subtitleStream: Stream<List<String>>.empty(),
                    initialSubtitle: ['Нажми меня'],
                    mobileStyle: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final subtitle = find.byKey(const ValueKey('player-subtitles'));
      expect(subtitle, findsOneWidget);
      await tester.tapAt(tester.getCenter(subtitle));
      expect(taps, 1);
    });

    testWidgets('invisible subtitle layer renders nothing', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                PlayerSubtitleLayer(
                  subtitleStream: Stream<List<String>>.empty(),
                  initialSubtitle: ['Hidden'],
                  visible: false,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('player-subtitles')), findsNothing);
    });

    testWidgets(
      'fading controls and skip row changes stay in sync with subtitles',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 720);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        SharedPreferences.setMockInitialValues({
          'pref_discord': false,
          'has_seen_vpn_warning': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final notifier = _readyNotifier(prefs);
        addTearDown(() {
          if (notifier.mounted) notifier.dispose();
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playerProvider.overrideWith(() => notifier),
              sharedPrefsProvider.overrideWithValue(prefs),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: const Scaffold(
                body: _ReactiveSubtitleHarness(
                  subtitles: [
                    'Первая строка субтитров',
                    'Second line with mixed text',
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final subtitle = find.byKey(const ValueKey('player-subtitles'));
        expect(subtitle, findsOneWidget);
        final initial = tester.getRect(subtitle);
        final dock = tester.getRect(find.byType(PlayerDock));
        _expectNoOverlap(initial, dock, 'initial dock');

        // Controls fade out and back in; the subtitle region stays stable.
        notifier.toggleUi();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.getRect(subtitle), initial);
        _expectNoOverlap(tester.getRect(subtitle), dock, 'mid fade dock');
        await tester.pumpAndSettle();
        expect(tester.getRect(subtitle), initial);
        notifier.toggleUi();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(tester.getRect(subtitle), initial);
        await tester.pumpAndSettle();
        _expectNoOverlap(tester.getRect(subtitle), dock, 'restored dock');

        // Active skip introduces a taller bottom block in the same frame.
        notifier.state = notifier.state.copyWith(
          playback: notifier.state.playback.copyWith(
            activeSkip: SkipInterval(type: 'op', startTime: 10, endTime: 20),
          ),
        );
        await tester.pump();
        final withSkip = tester.getRect(subtitle);
        final skip = tester.getRect(
          find.byKey(const ValueKey('desktop-player-skip')),
        );
        expect(withSkip.bottom, lessThan(initial.bottom));
        _expectNoOverlap(withSkip, skip, 'skip');
        _expectNoOverlap(
          withSkip,
          tester.getRect(find.byType(PlayerDock)),
          'dock with skip',
        );

        notifier.state = notifier.state.copyWith(
          playback: notifier.state.playback.copyWith(clearActiveSkip: true),
        );
        await tester.pump();
        final restored = tester.getRect(subtitle);
        expect(restored.bottom, closeTo(initial.bottom, .01));
        _expectNoOverlap(restored, dock, 'restored skipless dock');
        expect(find.byKey(const ValueKey('desktop-player-skip')), findsNothing);
      },
    );
  });
}

class _ReactiveSubtitleHarness extends ConsumerWidget {
  const _ReactiveSubtitleHarness({required this.subtitles});

  final List<String> subtitles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSkip = ref.watch(
      playerProvider.select((s) => s.activeSkip != null),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        PlayerSubtitleLayer(
          subtitleStream: const Stream<List<String>>.empty(),
          initialSubtitle: subtitles,
          hasSkip: hasSkip,
        ),
        const PlayerOverlay(),
      ],
    );
  }
}
