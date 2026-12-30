import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/widgets/track_selector_dialog.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/expected_track_check.dart';
import 'package:nekaido_pre/providers/player/missing_track_check.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/providers/player/player_state.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as player_fakes;

class _TrackBackend extends player_fakes.Backend {}

class _CheckNotifier extends PlayerNotifier {
  _CheckNotifier(SharedPreferences prefs, _TrackBackend backend)
    : super(
        player_fakes.Repository(),
        prefs,
        engine: backend,
        discordService: player_fakes.Presence(),
      );

  final checks = <PlayerTrackKind>[];
  final result = Completer<MissingTrackCheck>();
  final names = <String>[];
  @override
  Future<ExpectedTrackCheck> checkExpectedFile(
    PlayerTrackKind kind,
    String basename,
  ) async {
    names.add(basename);
    return const ExpectedTrackCheck(status: ExpectedTrackStatus.notFound);
  }

  @override
  Future<MissingTrackCheck> checkMissingTracks(PlayerTrackKind kind) {
    checks.add(kind);
    return result.future;
  }
}

PlayerNotifier _seedNotifier(
  _TrackBackend backend,
  SharedPreferences prefs, {
  List<PlaybackAudioTrack> audio = const [],
  List<PlaybackSubtitleTrack> subtitle = const [],
  PlaybackAudioTrack? currentAudio,
  PlaybackSubtitleTrack? currentSubtitle,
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

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'pref_discord': false});
  });

  group('voluntary feedback', () {
    const share = MethodChannel('hialyth/parser_feedback');
    final sent = <String>[];
    final copied = <String>[];
    var fail = false;
    setUp(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      sent.clear();
      copied.clear();
      fail = false;
      messenger.setMockMethodCallHandler(share, (call) async {
        expect(call.method, 'share');
        if (fail) throw PlatformException(code: 'unavailable');
        sent.add(call.arguments as String);
        return null;
      });
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add(call.arguments['text'] as String);
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(share, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
    });

    Future<(_TrackBackend, PlayerNotifier)> open(WidgetTester tester) async {
      final prefs = await SharedPreferences.getInstance();
      final backend = _TrackBackend();
      const current = PlaybackAudioTrack('secret-a', 'Original', 'ja');
      const target = PlaybackAudioTrack('secret-b', 'Secret Studio Dub', 'ru');
      final notifier = _seedNotifier(
        backend,
        prefs,
        audio: [current, target],
        currentAudio: current,
      );
      addTearDown(notifier.dispose);
      await _openSelector(
        tester,
        notifier,
        prefs,
        initialIndex: 0,
        size: const Size(320, 640),
        textScale: 1.6,
      );
      await _tap(tester, find.byKey(const ValueKey('track-details-audio-1')));
      await _tap(tester, find.text('Report a parsing error'));
      return (backend, notifier);
    }

    String preview(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const ValueKey('feedback-json'))).data!;

    testWidgets(
      'copy and Android share use the exact edited preview only after a tap',
      (tester) async {
        final (backend, _) = await open(tester);
        expect(find.text('Copy JSON'), findsNothing);
        await tester.enterText(
          find.byKey(const ValueKey('feedback-language')),
          'English',
        );
        await _tap(tester, find.text('Preview JSON'));
        final first = preview(tester);
        expect(first.toLowerCase(), isNot(contains('secret')));
        expect(jsonDecode(first)['expected'], 'en');
        expect(copied, isEmpty);
        expect(sent, isEmpty);
        await _tap(tester, find.text('Edit'));
        await _tap(tester, find.byKey(const ValueKey('include-title')));
        final title = find.byKey(const ValueKey('raw-title'));
        await tester.enterText(title, 'file:///private/01.mka');
        await _tap(tester, find.text('Preview JSON'));
        expect(find.text('Copy JSON'), findsNothing);
        await tester.enterText(title, 'Example Dub');
        await _tap(tester, find.text('Preview JSON'));
        final edited = preview(tester);
        expect(edited, isNot(first));
        expect(jsonDecode(edited)['input']['raw'], {'title': 'Example Dub'});
        expect(edited.toLowerCase(), isNot(contains('secret')));
        expect(copied, isEmpty);
        expect(sent, isEmpty);
        await _tap(tester, find.text('Copy JSON'));
        expect(copied, [edited]);
        expect(sent, isEmpty);
        fail = true;
        await _tap(tester, find.text('Share JSON'));
        expect(sent, isEmpty);
        expect(find.textContaining('Couldn’t open sharing'), findsOneWidget);
        fail = false;
        await _tap(tester, find.text('Share JSON'));
        expect(sent, [edited]);
        expect(copied, [edited]);
        expect(backend.selectedAudio, isEmpty);
        expect(
          (await SharedPreferences.getInstance()).containsKey('anime_1_audio'),
          isFalse,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'selection report is separate from changing tracks and drops on episode switch',
      (tester) async {
        final (backend, notifier) = await open(tester);
        await _tap(tester, find.text('Track selection'));
        await _tap(tester, find.text('Preview JSON'));
        final data = jsonDecode(preview(tester));
        expect(data['actual']['engineChoice'], 'A');
        expect(data['expected'], 'B');
        notifier.state = notifier.state.copyWith(
          playback: notifier.state.playback.copyWith(sessionId: 2),
        );
        await tester.pumpAndSettle();
        expect(find.text('Copy JSON'), findsNothing);
        expect(sent, isEmpty);
        expect(copied, isEmpty);
        expect(backend.selectedAudio, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a loading episode discards an unfinished correction', (
      tester,
    ) async {
      final (_, notifier) = await open(tester);
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Type'));
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Original'));
      await _tap(tester, find.text('Preview JSON'));
      expect(jsonDecode(preview(tester))['expected'], 'original');
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(isLoading: true),
      );
      await tester.pumpAndSettle();
      expect(find.text('Copy JSON'), findsNothing);
      expect(sent, isEmpty);
      expect(copied, isEmpty);
    });

    testWidgets(
      'missing file requires a fresh local check after editing; cancel exports nothing',
      (tester) async {
        final prefs = await SharedPreferences.getInstance();
        final backend = _TrackBackend();
        final notifier = _CheckNotifier(prefs, backend);
        addTearDown(notifier.dispose);
        notifier.result.complete(
          const MissingTrackCheck(status: MissingTrackStatus.noFiles),
        );
        await _openSelector(
          tester,
          notifier,
          prefs,
          initialIndex: 1,
          size: const Size(800, 360),
        );
        await _tap(
          tester,
          find.byKey(const ValueKey('track-missing-subtitle')),
        );
        await _tap(tester, find.text('Check a specific file'));
        final file = find.byKey(const ValueKey('feedback-file'));
        await tester.enterText(file, 'Secret 01.ass');
        expect(notifier.names, isEmpty);
        await _tap(tester, find.text('Check in this episode’s folder'));
        expect(find.text('Preview JSON'), findsOneWidget);
        await tester.enterText(file, 'Secret 02.ass');
        await tester.pumpAndSettle();
        expect(find.text('Preview JSON'), findsNothing);
        await _tap(tester, find.text('Check in this episode’s folder'));
        expect(notifier.names, ['Secret 01.ass', 'Secret 02.ass']);
        await _tap(tester, find.text('Preview JSON'));
        expect(preview(tester), isNot(contains('Secret')));
        expect(jsonDecode(preview(tester))['stage'], 'discovery');
        await _tap(tester, find.byTooltip('Close'));
        expect(copied, isEmpty);
        expect(sent, isEmpty);
        expect(backend.selectedSubtitles, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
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
            PlaybackSubtitleTrack(
              'sub-$i',
              'Show $i.ass',
              i.isEven ? 'rus' : 'eng',
              source: PlaybackTrackSource.attached,
            ),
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
          final selectedOption = find.byKey(
            const ValueKey('track-option-subtitle-8'),
          );
          expect(selectedOption, findsOneWidget);
          expect(
            find.descendant(
              of: selectedOption,
              matching: find.text('Russian · ASS · External'),
            ),
            findsOneWidget,
          );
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
              label: 'Crunchyroll, Russian · ASS · External',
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
        PlaybackAudioTrack(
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

    expect(find.text('Crunchyroll · Uncertain · Dub'), findsOneWidget);
    final selectedOption = find.byKey(const ValueKey('track-option-audio-9'));
    expect(selectedOption, findsOneWidget);
    expect(
      find.descendant(
        of: selectedOption,
        matching: find.text('Japanese · Embedded'),
      ),
      findsOneWidget,
    );
    final rowRect = tester.getRect(selectedOption);
    final dialogRect = tester.getRect(find.byType(Dialog));
    expect(rowRect.top, greaterThanOrEqualTo(dialogRect.top));
    expect(rowRect.bottom, lessThanOrEqualTo(dialogRect.bottom));
    expect(find.byKey(const ValueKey('track-selected-9')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'folder labels, original names and manual selection stay separate',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final backend = _TrackBackend();
      PlaybackSubtitleTrack sub(String id, String studio, String role) =>
          PlaybackSubtitleTrack(
            id,
            '$studio (engine)',
            'ru',
            source: PlaybackTrackSource.attached,
            label: TrackLabelParser.parse(
              TrackLabelInput(
                kind: TrackKind.subtitle,
                externalBasename: 'Orbit 01.ass',
                folderSegments: ['RUS Subs', studio, role],
              ),
            ),
          );
      final tracks = [
        sub('5', 'Studio A', 'Надписи'),
        sub('6', 'Studio B', 'Полные'),
      ];
      final notifier = _seedNotifier(
        backend,
        prefs,
        subtitle: tracks,
        currentSubtitle: tracks.first,
        externalSubsMap: const {
          'Orbit 01.ass': ['Wrong'],
        },
      );
      addTearDown(notifier.dispose);
      await _openSelector(
        tester,
        notifier,
        prefs,
        initialIndex: 1,
        size: const Size(800, 360),
        textScale: 1.5,
      );
      expect(find.text('Studio A · Signs & songs'), findsOneWidget);
      expect(find.text('Studio B · Full subtitles'), findsOneWidget);
      expect(find.text('Russian · ASS · External'), findsNWidgets(2));
      expect(find.text('Wrong'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('track-details-subtitle-0')));
      await tester.pumpAndSettle();
      expect(find.text('Track details'), findsOneWidget);
      expect(find.text('Studio A (engine)'), findsOneWidget);
      expect(find.text('Orbit 01.ass'), findsOneWidget);
      final wrong = find.byKey(const ValueKey('track-wrong-result'));
      await tester.ensureVisible(wrong);
      await tester.pumpAndSettle();
      await tester.tap(wrong);
      await tester.pumpAndSettle();
      expect(find.text('Orbit 01.ass'), findsNWidgets(2));
      expect(find.textContaining('Studio B (engine)'), findsOneWidget);
      expect(backend.selectedSubtitles, isEmpty);
      expect(prefs.containsKey('anime_1_subtitle'), isFalse);
      await tester.tap(find.byKey(const ValueKey('track-option-subtitle-1')));
      await tester.pumpAndSettle();
      expect(backend.selectedSubtitles, [tracks.last]);
      expect(prefs.getString('anime_1_subtitle'), contains('"id":"6"'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('missing track check works on an empty tab only after a tap', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final backend = _TrackBackend();
    final notifier = _CheckNotifier(prefs, backend);
    addTearDown(notifier.dispose);
    await _openSelector(
      tester,
      notifier,
      prefs,
      initialIndex: 1,
      size: const Size(320, 640),
      textScale: 2,
    );
    expect(notifier.checks, isEmpty);
    await tester.tap(find.byKey(const ValueKey('track-missing-subtitle')));
    await tester.pumpAndSettle();
    expect(notifier.checks, [PlayerTrackKind.subtitle]);
    expect(find.text('Checking local files…'), findsOneWidget);
    notifier.result.complete(
      const MissingTrackCheck(
        status: MissingTrackStatus.notAttached,
        files: 5,
        matched: 2,
        attached: 0,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Some matching files'), findsOneWidget);
    expect(
      find.text('Files found: 5 · Matched: 2 · Attached: 0'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('No tracks available'), findsOneWidget);
    expect(backend.selectedSubtitles, isEmpty);
    expect(prefs.containsKey('anime_1_subtitle'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a dismissed check cannot reopen or select a track', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final backend = _TrackBackend();
    final notifier = _CheckNotifier(prefs, backend);
    addTearDown(notifier.dispose);
    await _openSelector(
      tester,
      notifier,
      prefs,
      initialIndex: 0,
      size: const Size(800, 360),
    );
    await tester.tap(find.byKey(const ValueKey('track-missing-audio')));
    await tester.pumpAndSettle();
    expect(notifier.checks, [PlayerTrackKind.audio]);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    notifier.result.complete(const MissingTrackCheck.unavailable());
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(backend.selectedAudio, isEmpty);
    expect(prefs.containsKey('anime_1_audio'), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('details close when another episode reuses the same track ID', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final backend = _TrackBackend();
    const old = PlaybackAudioTrack('1', 'Studio A Dub', 'ru');
    final notifier = _seedNotifier(backend, prefs, audio: [old]);
    addTearDown(notifier.dispose);
    await _openSelector(
      tester,
      notifier,
      prefs,
      initialIndex: 0,
      size: const Size(1024, 700),
    );
    await tester.tap(find.byKey(const ValueKey('track-details-audio-0')));
    await tester.pumpAndSettle();
    expect(find.text('Studio A Dub'), findsOneWidget);
    notifier.state = notifier.state.copyWith(
      playback: notifier.state.playback.copyWith(sessionId: 2),
      tracks: const PlayerTracksState(
        audioTracks: [PlaybackAudioTrack('1', 'Original', 'jpn')],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Track details'), findsNothing);
    expect(find.text('Studio A Dub'), findsNothing);
    expect(find.text('Original'), findsOneWidget);
    expect(backend.selectedAudio, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long labels and comparison fit a short screen at double scale', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final backend = _TrackBackend();
    final longTitle = 'Studio A ${'Long title ' * 14}Dub';
    final audio = [
      for (var i = 0; i < 10; i++) PlaybackAudioTrack('$i', longTitle, 'rus'),
    ];
    final notifier = _seedNotifier(
      backend,
      prefs,
      audio: audio,
      currentAudio: audio.last,
    );
    addTearDown(notifier.dispose);
    await _openSelector(
      tester,
      notifier,
      prefs,
      initialIndex: 0,
      size: const Size(480, 270),
      textScale: 2,
    );
    final info = find.byKey(const ValueKey('track-details-audio-9'));
    expect(info.hitTestable(), findsOneWidget);
    await tester.tap(info);
    await tester.pumpAndSettle();
    expect(find.text(longTitle), findsOneWidget);
    final wrong = find.byKey(const ValueKey('track-wrong-result'));
    await tester.ensureVisible(wrong);
    await tester.pumpAndSettle();
    await tester.tap(wrong);
    await tester.pumpAndSettle();
    expect(find.text(longTitle), findsWidgets);
    await tester.tap(find.text('Show parsed labels'));
    await tester.pumpAndSettle();
    expect(find.text('Show parsed labels'), findsNothing);
    expect(backend.selectedAudio, isEmpty);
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
        PlaybackAudioTrack('auto', null, null),
        PlaybackAudioTrack('no', null, null),
        PlaybackAudioTrack('1', null, null),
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
    expect(find.byKey(const ValueKey('track-details-audio-0')), findsNothing);
    expect(find.byKey(const ValueKey('track-details-audio-1')), findsNothing);
    expect(find.byKey(const ValueKey('track-details-audio-2')), findsOneWidget);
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
      const english = PlaybackSubtitleTrack('1', 'English', 'eng');
      const studio = PlaybackSubtitleTrack('2', '02.ass', 'rus');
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
