import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_chrome_metrics.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_controls.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_dock.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_identity.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_status_overlay.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/theme/player_tokens.dart';
import 'package:nekaido_pre/widgets/anime_artwork.dart';
import 'package:nekaido_pre/widgets/glass_surface.dart';
import 'package:nekaido_pre/widgets/play_pause_button.dart';

Widget _app(
  Widget child, {
  ThemeData? theme,
  TextScaler? textScaler,
  bool? disableAnimations,
}) => MaterialApp(
  theme: theme ?? AppTheme.dark(accent: Colors.green),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        textScaler: textScaler ?? media.textScaler,
        disableAnimations: disableAnimations ?? media.disableAnimations,
      ),
      child: child!,
    );
  },
  home: Scaffold(body: child),
);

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

  group('PlayerMediaInfo and PlayerIdentity', () {
    test('resolves title, episode overline and artwork separately', () {
      final info = PlayerMediaInfo.resolve(
        animeTitle: 'Orbit',
        fileName: 'orbit-02.mkv',
        episodeIndex: 2,
        artwork: 'https://example.test/orbit.jpg',
        localizeEpisodeNumber: (episode) => 'Episode $episode',
      );
      expect(info.title, 'Orbit');
      expect(info.episodeLabel, 'Episode 2');
      expect(info.artwork, 'https://example.test/orbit.jpg');

      final fallback = PlayerMediaInfo.resolve(
        animeTitle: null,
        fileName: 'file.mkv',
        episodeIndex: 0,
        localizeEpisodeNumber: (episode) => 'Episode $episode',
      );
      expect(fallback.title, 'file.mkv');
      expect(fallback.episodeLabel, isNull);
      expect(fallback.artwork, isNull);
    });

    testWidgets('desktop identity uses 40x60 poster and two-line title', (
      tester,
    ) async {
      const longTitle =
          'Очень длинное название сериала mixed with Latin text that must '
          'ellipsize without clipping the episode overline';
      final info = PlayerMediaInfo.resolve(
        animeTitle: longTitle,
        fileName: 'file.mkv',
        episodeIndex: 2,
        localizeEpisodeNumber: (episode) => 'Episode $episode',
      );
      await tester.pumpWidget(
        _app(
          SizedBox(width: 600, child: PlayerIdentity(info: info)),
          textScaler: const TextScaler.linear(2.0),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Episode 2'), findsOneWidget);
      expect(find.text(longTitle), findsOneWidget);
      expect(find.byType(AnimeArtwork), findsOneWidget);
      expect(
        tester.getSize(
          find.descendant(
            of: find.byType(PlayerIdentity),
            matching: find.byType(AnimeArtwork),
          ),
        ),
        const Size(40, 60),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('compact identity hides poster on demand and fits 320 width', (
      tester,
    ) async {
      const title =
          'Кириллица and Latin title that is much longer than compact';
      final info = PlayerMediaInfo.resolve(
        animeTitle: title,
        fileName: 'episode.mkv',
        episodeIndex: 12,
        localizeEpisodeNumber: (episode) => 'Episode $episode',
      );
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: 180,
            child: PlayerIdentity(
              info: info,
              compact: true,
              showArtwork: false,
            ),
          ),
          textScaler: const TextScaler.linear(1.0),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AnimeArtwork), findsNothing);
      expect(find.text('Episode 12'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        _app(
          const SizedBox(
            width: 300,
            child: PlayerIdentity(
              info: PlayerMediaInfo(
                title: 'Compact',
                episodeLabel: 'Episode 1',
              ),
              compact: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(
          find.descendant(
            of: find.byType(PlayerIdentity),
            matching: find.byType(AnimeArtwork),
          ),
        ),
        const Size(28, 42),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('Player controls', () {
    test('formats playback speed labels', () {
      expect(formatPlayerSpeed(.5), '0.5×');
      expect(formatPlayerSpeed(.75), '0.75×');
      expect(formatPlayerSpeed(1.0), '1×');
      expect(formatPlayerSpeed(1.25), '1.25×');
      expect(formatPlayerSpeed(1.5), '1.5×');
      expect(formatPlayerSpeed(2.0), '2×');
    });

    testWidgets('control button exposes 44/48 targets and state fills', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlayerControlButton(
                key: const ValueKey('desktop-control'),
                icon: const Icon(AppIcons.next),
                tooltip: 'Next',
                onPressed: () => taps++,
              ),
              PlayerControlButton(
                key: const ValueKey('touch-control'),
                icon: const Icon(AppIcons.subtitles),
                tooltip: 'Subtitles',
                size: PlayerTokens.controlTouchSize,
                selected: true,
                onPressed: () => taps++,
              ),
              PlayerControlButton(
                key: const ValueKey('disabled-control'),
                icon: const Icon(AppIcons.play),
                tooltip: 'Disabled',
                onPressed: null,
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('desktop-control'))),
        const Size(44, 44),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('touch-control'))),
        const Size(48, 48),
      );

      final selectedButton = tester.widget<IconButton>(
        find.descendant(
          of: find.byKey(const ValueKey('touch-control')),
          matching: find.byType(IconButton),
        ),
      );
      final accent = Theme.of(
        tester.element(find.byKey(const ValueKey('touch-control'))),
      ).colorScheme.primary;
      final style = selectedButton.style!;
      expect(
        style.backgroundColor!.resolve({WidgetState.selected}),
        accent.withValues(alpha: .16),
      );
      expect(style.foregroundColor!.resolve({WidgetState.selected}), accent);
      expect(
        style.backgroundColor!.resolve({WidgetState.hovered}),
        PlayerTokens.controlFill,
      );
      expect(
        style.backgroundColor!.resolve({WidgetState.pressed}),
        PlayerTokens.controlFillStrong,
      );
      expect(
        style.side!.resolve({WidgetState.focused})!.width,
        PlayerTokens.focusRingWidth,
      );
      expect(
        style.side!.resolve({WidgetState.selected})!.color,
        accent.withValues(alpha: .45),
      );

      final disabledButton = tester.widget<IconButton>(
        find.descendant(
          of: find.byKey(const ValueKey('disabled-control')),
          matching: find.byType(IconButton),
        ),
      );
      expect(disabledButton.onPressed, isNull);
      expect(
        disabledButton.style!.foregroundColor!.resolve({WidgetState.disabled}),
        PlayerTokens.disabledContent,
      );
      expect(
        disabledButton.style!.backgroundColor!.resolve({WidgetState.disabled}),
        Colors.transparent,
      );

      await tester.tap(find.byKey(const ValueKey('desktop-control')));
      await tester.tap(find.byKey(const ValueKey('disabled-control')));
      expect(taps, 1);
    });

    testWidgets('skip pill keeps 48px height, key and transparency', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          Center(
            child: PlayerSkipButton(
              key: const ValueKey('desktop-player-skip'),
              label: 'Skip opening',
              reduceTransparency: true,
              onPressed: () => taps++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final skip = find.byKey(const ValueKey('desktop-player-skip'));
      expect(tester.getSize(skip).height, 48);
      expect(
        tester
            .widget<GlassSurface>(
              find.descendant(of: skip, matching: find.byType(GlassSurface)),
            )
            .reduceTransparency,
        isTrue,
      );
      await tester.tap(skip);
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('skip pill label ellipsizes at scale 2.0', (tester) async {
      await tester.pumpWidget(
        _app(
          const SizedBox(
            width: 180,
            child: Align(
              alignment: Alignment.centerRight,
              child: PlayerSkipButton(
                label: 'Skip this very long opening sequence',
                reduceTransparency: false,
                onPressed: _noop,
              ),
            ),
          ),
          textScaler: const TextScaler.linear(2.0),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(PlayerSkipButton)).height, 48);
      expect(tester.getSize(find.byType(PlayerSkipButton)).width, 180);
      expect(tester.takeException(), isNull);
    });

    testWidgets('play button disc stays 4px inset with no border', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const Center(
            child: PlayPauseButton(
              playing: false,
              tooltip: 'Play/Pause',
              onPressed: _noop,
              size: PlayerTokens.primaryDesktopSize,
              iconSize: 24,
            ),
          ),
        ),
      );
      final button = find.byType(PlayPauseButton);
      expect(tester.getSize(button), const Size(48, 48));
      final disc = find.descendant(
        of: button,
        matching: find.byType(DecoratedBox),
      );
      expect(tester.getSize(disc.first), const Size(40, 40));
      final decoration =
          tester.widget<DecoratedBox>(disc.first).decoration as BoxDecoration;
      expect(decoration.color, PlayerTokens.ivory);
      expect(decoration.border, isNull);
    });
  });

  group('PlayerDock', () {
    for (final entry in const [
      (Size(1280, 200), 1120.0),
      (Size(840, 200), 808.0),
      (Size(1920, 1080), 1120.0),
    ]) {
      testWidgets('centers dock at ${entry.$1.width.toInt()} width', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = entry.$1;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          _app(
            Align(
              alignment: Alignment.bottomCenter,
              child: PlayerDock(
                reduceTransparency: false,
                child: const SizedBox(height: 84),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final rect = tester.getRect(find.byType(GlassSurface));
        expect(rect.width, entry.$2);
        expect(rect.center.dx, closeTo(entry.$1.width / 2, .01));
        expect(rect.bottom, entry.$1.height - 16);
        expect(find.byType(BackdropFilter), findsNothing);
      });
    }

    testWidgets('reduceTransparency switches to opaque fallback', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const PlayerDock(
            reduceTransparency: true,
            horizontalInset: 0,
            bottomInset: 0,
            child: SizedBox(height: 48),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final glass = tester.widget<GlassSurface>(find.byType(GlassSurface));
      expect(glass.reduceTransparency, isTrue);
      expect(glass.borderRadius, BorderRadius.circular(AppRadii.xl));
      expect(
        glass.padding,
        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      );
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(GlassSurface),
          matching: find.byType(DecoratedBox),
        ),
      );
      final decoration = box.decoration as BoxDecoration;
      expect(decoration.color, AppSurfaces.overlayFor(Brightness.dark));
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('chrome metrics agree with rendered dock footprint', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        _app(
          const PlayerDock(
            reduceTransparency: false,
            child: SizedBox(height: PlayerChromeMetrics.skipButtonHeight),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(PlayerChromeMetrics.desktopDockBottomInset, 16);
      expect(
        PlayerChromeMetrics.desktopBottomChromeHeight(hasSkip: true) -
            PlayerChromeMetrics.desktopBottomChromeHeight(hasSkip: false),
        PlayerChromeMetrics.desktopSkipGap +
            PlayerChromeMetrics.skipButtonHeight,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('PlayerStatusOverlay', () {
    testWidgets('loading shows a 48px back action and spinner', (tester) async {
      await tester.pumpWidget(
        _app(PlayerStatusOverlay(loading: true, onRetry: _noop, onBack: _noop)),
      );
      await tester.pump();
      final back = find.byKey(const ValueKey('player-status-back'));
      expect(back, findsOneWidget);
      expect(tester.getSize(back), const Size(48, 48));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets(
      'reduced motion replaces the loading spinner with a static icon',
      (tester) async {
        await tester.pumpWidget(
          _app(
            PlayerStatusOverlay(loading: true, onRetry: _noop, onBack: _noop),
            disableAnimations: true,
          ),
        );
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.byIcon(AppIcons.movie), findsOneWidget);
        expect(
          find.byKey(const ValueKey('player-status-back')),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Loading...'), findsOneWidget);
      },
    );

    testWidgets('error keeps 48px Back and Try again actions', (tester) async {
      var back = 0;
      var retry = 0;
      await tester.pumpWidget(
        _app(
          PlayerStatusOverlay(
            loading: false,
            errorCode: 'missing',
            onRetry: () => retry++,
            onBack: () => back++,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final backButton = find.widgetWithText(OutlinedButton, 'Back');
      final retryButton = find.widgetWithText(FilledButton, 'Try again');
      expect(tester.getSize(backButton).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(retryButton).height, greaterThanOrEqualTo(48));
      await tester.tap(backButton);
      await tester.tap(retryButton);
      expect(back, 1);
      expect(retry, 1);
    });
  });

  testWidgets('identity renders anime title and episode context separately', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 600,
          child: PlayerIdentity(
            info: PlayerMediaInfo.resolve(
              animeTitle: 'Очень длинное название сериала',
              fileName: 'episode-2.mkv',
              episodeIndex: 2,
              localizeEpisodeNumber: (episode) => 'Episode $episode',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Очень длинное название сериала'), findsOneWidget);
    expect(find.text('Episode 2'), findsOneWidget);
    expect(
      find.text('Очень длинное название сериала · Episode 2'),
      findsNothing,
    );
  });
}

void _noop() {}
