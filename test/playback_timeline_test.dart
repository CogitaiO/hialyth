import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/presentation/player/widgets/playback_timeline.dart';
import 'package:nekaido_pre/presentation/player/widgets/skip_interval_track_shape.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/player_tokens.dart';

void main() {
  testWidgets('mobile timeline uses accent, cue tokens and seeks on release', (
    tester,
  ) async {
    Duration? sought;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(accent: Colors.green),
        home: Scaffold(
          body: Builder(
            builder: (context) => PlaybackTimeline(
              position: const Duration(seconds: 2),
              duration: const Duration(seconds: 10),
              playing: false,
              mobileStyle: true,
              onSeek: (value) => sought = value,
            ),
          ),
        ),
      ),
    );
    final finder = find.byType(Slider);
    final element = tester.element(finder);
    final theme = SliderTheme.of(element);
    final accent = Theme.of(element).colorScheme.primary;
    expect(theme.trackHeight, PlayerTokens.mobileTrackHeight);
    expect(theme.activeTrackColor, accent);
    expect(theme.inactiveTrackColor, PlayerTokens.mobileTrackInactive);
    expect(theme.thumbColor, PlayerTokens.ivory);
    expect(
      (theme.thumbShape! as RoundSliderThumbShape).enabledThumbRadius,
      PlayerTokens.mobileThumbRadius,
    );
    expect(theme.overlayShape, isA<RoundSliderOverlayShape>());
    expect(theme.padding, EdgeInsets.zero);
    expect(tester.getSize(finder).height, 48);
    final slider = tester.widget<Slider>(finder);
    slider.onChangeStart!(7000);
    slider.onChanged!(7000);
    await tester.pump();
    final draggingTheme = SliderTheme.of(tester.element(finder));
    expect(
      (draggingTheme.thumbShape! as RoundSliderThumbShape).enabledThumbRadius,
      PlayerTokens.mobileThumbDraggingRadius,
    );
    expect(sought, isNull);
    slider.onChangeEnd!(7000);
    await tester.pump();
    final releasedTheme = SliderTheme.of(tester.element(finder));
    expect(
      (releasedTheme.thumbShape! as RoundSliderThumbShape).enabledThumbRadius,
      PlayerTokens.mobileThumbRadius,
    );
    expect(sought, const Duration(seconds: 7));
    expect(tester.widget<Slider>(finder).value, 7000);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('desktop timeline is 32px and reveals its ivory thumb on focus', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(accent: Colors.green),
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: PlaybackTimeline(
              position: const Duration(seconds: 2),
              duration: const Duration(seconds: 10),
              playing: false,
              onSeek: (_) {},
            ),
          ),
        ),
      ),
    );
    final finder = find.byType(Slider);
    final element = tester.element(finder);
    expect(tester.getSize(finder).height, 32);
    var theme = SliderTheme.of(element);
    final accent = Theme.of(element).colorScheme.primary;
    expect(theme.activeTrackColor, accent);
    expect(theme.inactiveTrackColor, PlayerTokens.trackInactive);
    expect(theme.thumbColor, PlayerTokens.ivory);
    expect(theme.trackHeight, 2);
    expect((theme.thumbShape! as RoundSliderThumbShape).enabledThumbRadius, 0);
    expect(theme.thumbShape, isA<RoundSliderThumbShape>());

    final slider = tester.widget<Slider>(finder);
    slider.focusNode!.requestFocus();
    await tester.pump();
    theme = SliderTheme.of(element);
    expect((theme.thumbShape! as RoundSliderThumbShape).enabledThumbRadius, 6);
    expect(theme.trackHeight, 4);
  });

  testWidgets('skip intervals use a separate cue rail token', (tester) async {
    final interval = SkipIntervalDb()
      ..startTime = 2
      ..endTime = 4;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(accent: Colors.amber),
        home: Scaffold(
          body: PlaybackTimeline(
            position: const Duration(seconds: 1),
            duration: const Duration(seconds: 10),
            playing: false,
            mobileStyle: true,
            intervals: [interval],
            onSeek: (_) {},
          ),
        ),
      ),
    );
    final theme = SliderTheme.of(tester.element(find.byType(Slider)));
    final shape = theme.trackShape! as SkipIntervalTrackShape;
    expect(shape.skipColor, PlayerTokens.cue);
    expect(shape.skipColor, isNot(theme.activeTrackColor));
    expect(shape.intervals, [interval]);
    expect(shape.durationInSeconds, 10);
  });

  testWidgets(
    'small millisecond samples interpolate; seeking and pausing snap',
    (tester) async {
      Widget view(int ms, {bool playing = true, bool reduced = false}) =>
          MaterialApp(
            theme: AppTheme.dark(),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                body: PlaybackTimeline(
                  position: Duration(milliseconds: ms),
                  duration: const Duration(seconds: 10),
                  playing: playing,
                  onSeek: (_) {},
                ),
              ),
            ),
          );
      double value() => tester.widget<Slider>(find.byType(Slider)).value;
      await tester.pumpWidget(view(0));
      await tester.pumpWidget(view(250));
      await tester.pump(const Duration(milliseconds: 100));
      expect(value(), greaterThan(0));
      expect(value(), lessThan(250));
      await tester.pump(const Duration(milliseconds: 100));
      expect(value(), 250);
      await tester.pumpWidget(view(8000));
      expect(value(), 8000);
      await tester.pumpWidget(view(1000));
      expect(value(), 1000);
      await tester.pumpWidget(view(1250, playing: false));
      expect(value(), 1250);
      await tester.pumpWidget(view(1500, reduced: true));
      expect(value(), 1500);
    },
  );

  testWidgets(
    'seek keeps the requested position until the backend acknowledges it',
    (tester) async {
      Duration? sought;
      Widget view(int ms) => MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: PlaybackTimeline(
            position: Duration(milliseconds: ms),
            duration: const Duration(seconds: 10),
            playing: true,
            onSeek: (position) => sought = position,
          ),
        ),
      );
      await tester.pumpWidget(view(1000));
      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChangeStart!(2345.5);
      slider.onChanged!(2345.5);
      slider.onChangeEnd!(2345.5);
      await tester.pump();
      expect(sought, const Duration(milliseconds: 2346));
      expect(tester.widget<Slider>(find.byType(Slider)).value, 2345.5);
      await tester.pumpWidget(view(1100));
      expect(tester.widget<Slider>(find.byType(Slider)).value, 2345.5);
      await tester.pumpWidget(view(2346));
      expect(tester.widget<Slider>(find.byType(Slider)).value, 2346);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('disables seeking when duration is unknown', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: PlaybackTimeline(
            position: Duration.zero,
            duration: Duration.zero,
            playing: false,
            mobileStyle: true,
            onSeek: (_) {},
          ),
        ),
      ),
    );
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.onChangeStart, isNull);
    expect(slider.onChanged, isNull);
    expect(slider.onChangeEnd, isNull);
  });

  testWidgets(
    'drag previews scrub time without premature seek and restores position on cancel',
    (tester) async {
      final seeks = <Duration>[];
      final previews = <Duration?>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: PlaybackTimeline(
                  position: const Duration(seconds: 20),
                  duration: const Duration(seconds: 100),
                  playing: false,
                  mobileStyle: true,
                  onScrubChanged: previews.add,
                  onSeek: seeks.add,
                ),
              ),
            ),
          ),
        ),
      );
      final sliderFinder = find.byType(Slider);
      final rect = tester.getRect(sliderFinder);
      final gesture = await tester.startGesture(
        rect.centerLeft + const Offset(60, 0),
      );
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(previews.whereType<Duration>(), isNotEmpty);
      expect(seeks, isEmpty);

      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(seeks, isEmpty);
      expect(previews.last, isNull);
      expect(tester.widget<Slider>(sliderFinder).value, 20000);

      // Normal release seeks once.
      await tester.drag(sliderFinder, const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(seeks, hasLength(1));
      expect(previews.last, isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
