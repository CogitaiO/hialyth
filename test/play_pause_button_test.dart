import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/theme/app_motion.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/theme/player_tokens.dart';
import 'package:nekaido_pre/widgets/play_pause_button.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('packages/iconsax_flutter/FlutterIconsax')..addFont(
          rootBundle.load('packages/iconsax_flutter/fonts/FlutterIconsax.ttf'),
        ))
        .load();
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'))).load();
  });

  Finder surface(Finder button) =>
      find.descendant(of: button, matching: find.byType(DecoratedBox)).first;
  BoxDecoration decoration(WidgetTester tester, Finder button) =>
      tester.widget<DecoratedBox>(surface(button)).decoration as BoxDecoration;
  double scale(WidgetTester tester, Finder button) => tester
      .widget<Transform>(
        find.descendant(of: button, matching: find.byType(Transform)).first,
      )
      .transform
      .entry(0, 0);

  testWidgets(
    'touch highlights before playback changes; release and cancellation reset',
    (tester) async {
      var taps = 0;
      const key = ValueKey('play');
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(accent: Colors.green),
          home: Scaffold(
            body: Center(
              child: PlayPauseButton(
                key: key,
                playing: false,
                tooltip: 'Play/pause',
                onPressed: () => taps++,
              ),
            ),
          ),
        ),
      );
      final button = find.byKey(key);
      final idle = decoration(tester, button);
      final size = tester.getSize(button);
      expect(size, const Size(80, 80));
      expect(tester.getSize(surface(button)), const Size(72, 72));
      expect(idle.color, PlayerTokens.ivory);
      expect(idle.border, isNull);
      expect(idle.boxShadow, isNull);

      final gesture = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump(AppMotion.pressIn);
      expect(taps, 0);
      final pressed = decoration(tester, button);
      expect(pressed.color, isNot(idle.color));
      expect(
        pressed.color!.toARGB32(),
        Color.lerp(PlayerTokens.ivory, Colors.green, .28)!.toARGB32(),
      );
      expect(pressed.border, isNull);
      expect(pressed.boxShadow, isNull);
      expect(scale(tester, button), closeTo(.95, .001));
      expect(tester.getSize(button), size);

      await gesture.up();
      expect(taps, 1);
      await tester.pumpAndSettle(const Duration(milliseconds: 120));
      expect(scale(tester, button), 1);
      expect(decoration(tester, button).color, idle.color);

      final cancelled = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump(AppMotion.pressIn);
      expect(scale(tester, button), closeTo(.95, .001));
      await cancelled.cancel();
      await tester.pumpAndSettle(const Duration(milliseconds: 120));
      expect(taps, 1);
      expect(scale(tester, button), 1);
      expect(decoration(tester, button).color, idle.color);
    },
  );

  testWidgets(
    'quick taps retain visible feedback and keyboard focus shows the ring',
    (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(accent: Colors.green),
          home: Scaffold(
            body: Center(
              child: PlayPauseButton(
                playing: false,
                tooltip: 'Play/pause',
                onPressed: () => taps++,
              ),
            ),
          ),
        ),
      );
      final button = find.byType(PlayPauseButton);
      await tester.tap(button);
      expect(taps, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(scale(tester, button), lessThan(.99));
      await tester.pumpAndSettle(const Duration(milliseconds: 120));
      expect(scale(tester, button), 1);

      final focusRing = find.byKey(const ValueKey('play-pause-focus-ring'));
      expect(focusRing, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(focusRing, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle(const Duration(milliseconds: 120));
      expect(taps, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reduced motion keeps the surface response but disables scale and fade',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Center(
                child: PlayPauseButton(
                  playing: false,
                  tooltip: 'Play/pause',
                  onPressed: () {},
                ),
              ),
            ),
          ),
        ),
      );
      final button = find.byType(PlayPauseButton);
      final idle = decoration(tester, button);
      expect(idle.color, PlayerTokens.ivory);
      final gesture = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      expect(scale(tester, button), 1);
      expect(decoration(tester, button).color, isNot(idle.color));
      await gesture.up();
      await tester.pump();
      expect(decoration(tester, button).color, idle.color);
    },
  );

  testWidgets('transport surface at rest, held, and releasing', (tester) async {
    final previousShadows = debugDisableShadows;
    debugDisableShadows = false;
    try {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(640, 240);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: RepaintBoundary(
                  key: const ValueKey('feedback'),
                  child: ColoredBox(
                    color: context.appTheme.pageSurface,
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 24,
                        children: [
                          for (var i = 0; i < 3; i++)
                            PlayPauseButton(
                              key: ValueKey(i),
                              playing: false,
                              tooltip: 'Play/pause',
                              onPressed: () {},
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final held = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey(1))),
      );
      await tester.pump();
      await tester.pump(AppMotion.pressIn);
      await tester.tap(find.byKey(const ValueKey(2)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 100));
      await expectLater(
        find.byKey(const ValueKey('feedback')),
        matchesGoldenFile('goldens/transport_feedback.png'),
      );
      await held.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 120));
    } finally {
      debugDisableShadows = previousShadows;
    }
  });
}
