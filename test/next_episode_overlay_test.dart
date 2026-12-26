import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/widgets/next_episode_overlay.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/player_tokens.dart';

Future<void> _mount(
  WidgetTester tester, {
  required Size size,
  required double textScale,
  required VoidCallback onCancel,
  required VoidCallback onWatchNow,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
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
        body: PlayerNextEpisodeOverlay(
          onCancel: onCancel,
          onWatchNow: onWatchNow,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (size, scale) in [
    (const Size(320, 640), 2.0),
    (const Size(800, 360), 1.3),
  ]) {
    testWidgets(
      'Next Episode overlay uses player tokens and fits at ${size.width.toInt()}x${size.height.toInt()} x$scale',
      (tester) async {
        var cancelled = 0;
        var watched = 0;
        await _mount(
          tester,
          size: size,
          textScale: scale,
          onCancel: () => cancelled++,
          onWatchNow: () => watched++,
        );

        final overlay = find.byKey(const ValueKey('NextEpisodeScreen'));
        expect(overlay, findsOneWidget);
        expect(tester.widget<ColoredBox>(overlay).color, PlayerTokens.panel);
        expect(find.text('Next episode starts in...'), findsOneWidget);

        final ring = tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );
        expect(ring.color, PlayerTokens.ivory);
        expect(ring.backgroundColor, PlayerTokens.trackInactive);
        expect(ring.strokeWidth, PlayerTokens.nextEpisodeRingStroke);
        expect(find.text('5'), findsOneWidget);

        final cancel = find.widgetWithText(OutlinedButton, 'Cancel');
        final watch = find.widgetWithText(FilledButton, 'Watch now');
        expect(cancel, findsOneWidget);
        expect(watch, findsOneWidget);
        expect(
          tester.getSize(cancel).height,
          greaterThanOrEqualTo(PlayerTokens.nextEpisodeButtonMinSize.height),
        );
        expect(
          tester.getSize(watch).height,
          greaterThanOrEqualTo(PlayerTokens.nextEpisodeButtonMinSize.height),
        );
        expect(
          tester
              .widget<Text>(
                find.descendant(of: cancel, matching: find.text('Cancel')),
              )
              .style
              ?.color,
          PlayerTokens.ivory,
        );
        expect(
          tester
              .widget<Text>(
                find.descendant(of: watch, matching: find.text('Watch now')),
              )
              .style
              ?.color,
          PlayerTokens.ink,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(cancel);
        await tester.ensureVisible(watch);
        await tester.pump();
        await tester.tap(watch);
        expect(cancelled, 1);
        expect(watched, 1);

        await tester.pump(const Duration(seconds: 1));
        expect(find.text('4'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
