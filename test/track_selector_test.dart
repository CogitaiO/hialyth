import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/widgets/track_selector_dialog.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

class _TrackBackend extends player_fakes.Backend {
  final selectedAudio = <AudioTrack>[];
  final selectedSubtitles = <SubtitleTrack>[];

  @override
  Future<void> setAudioTrack(AudioTrack track) async =>
      selectedAudio.add(track);

  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async =>
      selectedSubtitles.add(track);
}

PlayerNotifier _seedNotifier(
  _TrackBackend backend,
  SharedPreferences prefs, {
  List<AudioTrack> audio = const [],
  List<SubtitleTrack> subtitle = const [],
  AudioTrack? currentAudio,
  SubtitleTrack? currentSubtitle,
  Map<String, List<String>> externalSubsMap = const {},
}) {
  final notifier = PlayerNotifier(
    player_fakes.Repository(),
    prefs,
    engine: backend,
    discordService: player_fakes.Presence(),
  );
  notifier.state = notifier.state.copyWith(
    playback: notifier.state.playback.copyWith(
      animeId: 1,
      videoPath: '/ep1.mkv',
      isLoading: false,
    ),
    tracks: notifier.state.tracks.copyWith(
      audioTracks: audio,
      subtitleTracks: subtitle,
      currentAudio: currentAudio,
      currentSubtitle: currentSubtitle,
      externalSubsMap: externalSubsMap,
    ),
  );
  return notifier;
}

Future<void> _openSelector(
  WidgetTester tester,
  PlayerNotifier notifier,
  SharedPreferences prefs, {
  required int initialIndex,
  required Size size,
  double textScale = 1.3,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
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
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) =>
                      TrackSelectorDialog(initialIndex: initialIndex),
                ),
                child: const Text('Open tracks'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open tracks'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'pref_discord': false});
  });

  for (final config in const [
    (Size(800, 360), 1.3, true),
    (Size(320, 640), 1.3, false),
  ]) {
    testWidgets(
      'selected subtitle opens in view with language, release and non-color marker at ${config.$1.width.toInt()}x${config.$1.height.toInt()}',
      (tester) async {
        final prefs = await SharedPreferences.getInstance();
        final backend = _TrackBackend();
        final tracks = [
          for (var i = 0; i < 10; i++)
            SubtitleTrack('sub-$i', 'Show $i.ass', i.isEven ? 'rus' : 'eng'),
        ];
        final selected = tracks[8];
        final notifier = _seedNotifier(
          backend,
          prefs,
          subtitle: tracks,
          currentSubtitle: selected,
          externalSubsMap: const {
            'Show 8.ass': ['Crunchyroll'],
          },
        );
        addTearDown(() {
          if (notifier.mounted) notifier.dispose();
        });
        final semantics = tester.ensureSemantics();
        try {
          await _openSelector(
            tester,
            notifier,
            prefs,
            initialIndex: 1,
            size: config.$1,
            textScale: config.$2,
          );
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('track-list-subtitle')),
            findsOneWidget,
          );
          expect(find.text('Crunchyroll'), findsOneWidget);
          expect(find.text('Russian · Show 8.ass'), findsOneWidget);
          final selectedOption = find.byKey(
            const ValueKey('track-option-subtitle-8'),
          );
          expect(selectedOption, findsOneWidget);
          expect(
            find.byKey(const ValueKey('track-selected-8')),
            findsOneWidget,
          );
          final rowRect = tester.getRect(selectedOption);
          final dialogRect = tester.getRect(find.byType(Dialog));
          expect(rowRect.height, greaterThanOrEqualTo(48));
          expect(rowRect.top, greaterThanOrEqualTo(dialogRect.top));
          expect(rowRect.bottom, lessThanOrEqualTo(dialogRect.bottom));
          expect(
            tester.getSemantics(selectedOption),
            isSemantics(
              label: 'Crunchyroll, Russian · Show 8.ass',
              isButton: true,
              isSelected: true,
              hasTapAction: true,
            ),
          );
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  testWidgets('audio selected track is visible on open with language label', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final backend = _TrackBackend();
    final audio = [
      for (var i = 0; i < 12; i++)
        AudioTrack(
          'aud-$i',
          i == 9 ? 'Crunchyroll Dub' : null,
          i.isEven ? 'eng' : 'jpn',
        ),
    ];
    final selected = audio[9];
    final notifier = _seedNotifier(
      backend,
      prefs,
      audio: audio,
      currentAudio: selected,
    );
    addTearDown(() {
      if (notifier.mounted) notifier.dispose();
    });
    await _openSelector(
      tester,
      notifier,
      prefs,
      initialIndex: 0,
      size: const Size(320, 640),
      textScale: 1.3,
    );

    expect(find.text('Crunchyroll Dub'), findsOneWidget);
    final selectedOption = find.byKey(const ValueKey('track-option-audio-9'));
    expect(selectedOption, findsOneWidget);
    expect(
      find.descendant(of: selectedOption, matching: find.text('Japanese')),
      findsOneWidget,
    );
    final rowRect = tester.getRect(selectedOption);
    final dialogRect = tester.getRect(find.byType(Dialog));
    expect(rowRect.top, greaterThanOrEqualTo(dialogRect.top));
    expect(rowRect.bottom, lessThanOrEqualTo(dialogRect.bottom));
    expect(find.byKey(const ValueKey('track-selected-9')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tracks without metadata fall back to localized labels', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final backend = _TrackBackend();
    final notifier = _seedNotifier(
      backend,
      prefs,
      audio: const [
        AudioTrack('auto', null, null),
        AudioTrack('no', null, null),
        AudioTrack('1', null, null),
      ],
    );
    addTearDown(() {
      if (notifier.mounted) notifier.dispose();
    });
    await _openSelector(
      tester,
      notifier,
      prefs,
      initialIndex: 0,
      size: const Size(390, 800),
      textScale: 1.0,
    );

    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Track 3'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('track-tab-subtitle')));
    await tester.pumpAndSettle();
    expect(find.text('No tracks available'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'tapping a track selects it, closes the dialog and saves the choice',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final backend = _TrackBackend();
      const english = SubtitleTrack('1', 'English', 'eng');
      const studio = SubtitleTrack('2', '02.ass', 'rus');
      final notifier = _seedNotifier(
        backend,
        prefs,
        subtitle: const [english, studio],
        currentSubtitle: english,
        externalSubsMap: const {
          '02.ass': ['Crunchyroll'],
        },
      );
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      await _openSelector(
        tester,
        notifier,
        prefs,
        initialIndex: 1,
        size: const Size(390, 800),
        textScale: 1.0,
      );

      await tester.tap(find.text('Crunchyroll'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      expect(backend.selectedSubtitles.map((track) => track.id), ['2']);
      expect(find.byType(TrackSelectorDialog), findsNothing);
      final saved = prefs.getString('anime_1_subtitle');
      expect(saved, contains('"id":"2"'));
      expect(saved, contains('"language":"rus"'));
      expect(tester.takeException(), isNull);
    },
  );
}
