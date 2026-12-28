import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/player_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/playback_engine.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as fakes;

const _one = 'content://audit/one.mp4';
const _two = 'content://audit/two.mp4';
const _three = 'content://audit/z_three.mp4';
const _duration = Duration(seconds: 45);
const _resume = Duration(seconds: 17);
const _late = Duration(milliseconds: 300);

class _PlayerEvents extends PlatformPlayer {
  _PlayerEvents() : super(configuration: const PlayerConfiguration());

  void publishDuration(Duration duration) {
    state = state.copyWith(duration: duration);
    durationController.add(duration);
  }

  void publishPosition(Duration position) {
    state = state.copyWith(position: position);
    positionController.add(position);
  }

  void publishPlaying(bool playing) {
    state = state.copyWith(playing: playing);
    playingController.add(playing);
  }

  void publishCompleted(bool completed) {
    state = state.copyWith(completed: completed);
    completedController.add(completed);
  }

  void publishTracks(Tracks tracks) {
    state = state.copyWith(tracks: tracks);
    tracksController.add(tracks);
  }

  void publishTrack(Track track) {
    state = state.copyWith(track: track);
    trackController.add(track);
  }

  void publishLog(PlayerLog event) => logController.add(event);

  void publishSubtitle(List<String> lines) {
    state = state.copyWith(subtitle: lines);
    subtitleController.add(lines);
  }
}

class _NativePlayback extends Fake implements NativePlayer {
  final _events = _PlayerEvents();
  final commands = <String>[];
  Duration _fileDuration = Duration.zero;
  Completer<void>? seekGate;
  bool failProperties = false;

  // Widget tests mount the real player without creating a native texture.
  @override
  final handle = Completer<int>().future;
  @override
  bool isVideoControllerAttached = false;

  @override
  PlayerConfiguration get configuration => _events.configuration;
  @override
  PlayerState get state => _events.state;
  @override
  PlayerStream get stream => _events.stream;

  // A queued MediaKit notification can carry the old value even though the
  // duration read from the now-active mpv file is still unknown.
  void publishDuration(Duration duration, {bool obsolete = false}) {
    if (!obsolete) _fileDuration = duration;
    _events.publishDuration(duration);
  }

  void publishPosition(Duration position) => _events.publishPosition(position);
  void publishPlaying(bool playing) => _events.publishPlaying(playing);
  void publishCompleted(bool completed) => _events.publishCompleted(completed);
  void publishTracks(Tracks tracks) => _events.publishTracks(tracks);
  void publishTrack(Track track) => _events.publishTrack(track);
  void publishLog(PlayerLog event) => _events.publishLog(event);
  void publishSubtitle(List<String> lines) => _events.publishSubtitle(lines);

  @override
  Future<String> getProperty(
    String property, {
    bool waitForInitialization = true,
  }) async {
    if (property != 'duration') throw UnimplementedError(property);
    return _fileDuration == Duration.zero
        ? ''
        : '${_fileDuration.inMicroseconds / Duration.microsecondsPerSecond}';
  }

  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) async {
    if (failProperties) {
      throw PlatformException(code: 'unavailable');
    }
  }

  @override
  Future<void> setVolume(double volume, {bool synchronized = true}) async {}

  @override
  Future<void> open(
    Playable playable, {
    bool play = true,
    bool synchronized = true,
  }) async {
    if (play) throw StateError('The adapter must open paused');
    commands.add('open ${(playable as Media).uri}');
    publishDuration(Duration.zero);
  }

  @override
  Future<void> pause({bool synchronized = true}) async {}

  @override
  Future<void> seek(Duration duration, {bool synchronized = true}) async {
    commands.add('seek ${duration.inSeconds}');
    await seekGate?.future;
  }

  @override
  Future<void> play({bool synchronized = true}) async {
    commands.add('play');
    publishPlaying(true);
  }

  @override
  Future<void> dispose({bool synchronized = true}) => _events.dispose();
}

class _PlaybackFixture {
  final native = _NativePlayback();
  late final engine = PlaybackEngine(
    player: Player(platformPlayer: native),
    videoOutputFactory: (_) => fakes.FakeVideoOutput(),
  );
  final repository = fakes.Repository()
    ..records[1] = (Anime()
      ..id = 1
      ..title = 'Orbit'
      ..episodePaths = [_one, _two]
      ..playbackPositions = [
        PlaybackEntry()
          ..path = _one
          ..position = _resume.inSeconds,
        PlaybackEntry()
          ..path = _two
          ..position = 21,
      ]);

  Future<PlayerNotifier> createNotifier() async {
    _mockChannel('hialyth/android_documents', true);
    SharedPreferences.setMockInitialValues({'pref_discord': false});
    return PlayerNotifier(
      repository,
      await SharedPreferences.getInstance(),
      engine: engine,
      discordService: fakes.Presence(),
    );
  }
}

void _mockChannel(String name, Object result) {
  final channel = MethodChannel(name);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (_) async => result);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

void main() {
  testWidgets('the current file duration may precede the wait', (tester) async {
    final fixture = _PlaybackFixture();
    addTearDown(fixture.engine.dispose);
    await fixture.engine.open(_one);
    fixture.native.publishDuration(_duration);
    await tester.pump(); // The non-replaying stream has already emitted.

    Duration? received;
    final wait = fixture.engine.waitForDuration().then((d) => received = d);
    await tester.pump(); // No elapsed test time and no additional event.
    expect(received, _duration);
    await wait;
    // Let the non-replaying initial track notification finish.
    await tester.pump();
  });

  testWidgets(
    'PlaybackEngine maps engine tracks, selections, logs and subtitles to Hialyth types',
    (tester) async {
      final fixture = _PlaybackFixture();
      final engine = fixture.engine;
      addTearDown(engine.dispose);
      PlaybackTracks? tracks;
      PlaybackTrackSelection? selection;
      PlaybackLogEvent? log;
      List<String>? subtitles;
      final subscriptions = <StreamSubscription<dynamic>>[
        engine.tracksStream.listen((value) => tracks = value),
        engine.trackStream.listen((value) => selection = value),
        engine.logStream.listen((value) => log = value),
        engine.subtitleStream.listen((value) => subtitles = value),
      ];
      addTearDown(() async {
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
      });

      fixture.native.publishTracks(
        const Tracks(
          audio: [AudioTrack('2', 'Dub', 'rus', uri: true)],
          subtitle: [SubtitleTrack('s1', 'Episode.ass', 'eng')],
        ),
      );
      fixture.native.publishTrack(
        const Track(
          audio: AudioTrack('2', 'Dub', 'rus', uri: true),
          subtitle: SubtitleTrack('s1', 'Episode.ass', 'eng'),
        ),
      );
      fixture.native.publishLog(
        const PlayerLog(prefix: 'mpv', level: 'warn', text: 'slow frame'),
      );
      fixture.native.publishSubtitle(const ['Hello', 'World']);
      await tester.pump();

      expect(
        tracks,
        const PlaybackTracks(
          audio: [
            PlaybackAudioTrack(
              '2',
              'Dub',
              'rus',
              source: PlaybackTrackSource.uri,
            ),
          ],
          subtitle: [PlaybackSubtitleTrack('s1', 'Episode.ass', 'eng')],
        ),
      );
      expect(
        selection,
        const PlaybackTrackSelection(
          audio: PlaybackAudioTrack(
            '2',
            'Dub',
            'rus',
            source: PlaybackTrackSource.uri,
          ),
          subtitle: PlaybackSubtitleTrack('s1', 'Episode.ass', 'eng'),
        ),
      );
      expect(log?.prefix, 'mpv');
      expect(log?.level, PlaybackLogLevel.warning);
      expect(log?.text, 'slow frame');
      expect(subtitles, ['Hello', 'World']);
      expect(engine.currentSubtitleLines, ['Hello', 'World']);
    },
  );

  testWidgets('asynchronous property rejection is handled locally', (
    tester,
  ) async {
    final fixture = _PlaybackFixture();
    final engine = fixture.engine;
    addTearDown(engine.dispose);
    fixture.native.failProperties = true;

    engine.configureLanguages(audioLanguage: 'eng', subtitleLanguage: 'rus');
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    final failures = AppLog.recent
        .where(
          (record) =>
              record.event == 'player.operation.failed' &&
              record.data?['operation'] == 'configureLanguages',
        )
        .toList();
    expect(failures, isNotEmpty);
    expect(failures.first.data?['stage'], 'property');
    expect(failures.first.data?['reason'], 'unavailable');
  });

  testWidgets('an unknown duration arrives after 300 ms, then Seek and Play', (
    tester,
  ) async {
    final fixture = _PlaybackFixture();
    final notifier = await fixture.createNotifier();
    final seekGate = fixture.native.seekGate = Completer<void>();
    final load = notifier.loadVideo(1, _one);
    await tester.pump();
    final timer = Timer(_late, () {
      fixture.native.publishDuration(_duration);
    });
    const lastMillisecond = Duration(milliseconds: 1);
    await tester.pump(_late - lastMillisecond);
    expect(fixture.native.commands, ['open $_one']);
    expect(notifier.state.duration, Duration.zero);
    expect(notifier.state.isLoading, isTrue);

    await tester.pump(lastMillisecond);
    expect(timer.isActive, isFalse);
    expect(fixture.native.commands, ['open $_one', 'seek 17']);
    expect(notifier.state.isLoading, isTrue);

    seekGate.complete();
    await tester.pump();
    await load;
    expect(fixture.native.commands, ['open $_one', 'seek 17', 'play']);
    expect(notifier.state.isPlaying, isTrue);
    expect(notifier.state.position, _resume);
    expect(notifier.state.duration, _duration);
    notifier.dispose();
    await tester.pump();
  });

  testWidgets('a newer load cancels the wait and ignores old duration events', (
    tester,
  ) async {
    final fixture = _PlaybackFixture();
    final notifier = await fixture.createNotifier();
    final older = notifier.loadVideo(1, _one);
    await tester.pump();
    expect(fixture.native.commands, ['open $_one']);

    final newer = notifier.loadVideo(1, _two);
    fixture.native.publishDuration(_duration);
    await tester.pump();
    expect(fixture.native.commands, ['open $_one', 'open $_two']);
    await older;
    expect(notifier.state.videoPath, _two);
    expect(notifier.state.duration, Duration.zero);
    expect(notifier.state.isLoading, isTrue);

    fixture.native.publishDuration(_duration, obsolete: true);
    await tester.pump();
    expect(fixture.native.commands, ['open $_one', 'open $_two']);
    expect(notifier.state.duration, Duration.zero);
    expect(notifier.state.isLoading, isTrue);

    const currentDuration = Duration(seconds: 60);
    fixture.native.publishDuration(currentDuration);
    await tester.pump();
    await newer;
    expect(fixture.native.commands, [
      'open $_one',
      'open $_two',
      'seek 21',
      'play',
    ]);
    expect(notifier.state.videoPath, _two);
    expect(notifier.state.duration, currentDuration);
    expect(notifier.state.errorCode, isNull);
    notifier.dispose();
    await tester.pump();
  });

  testWidgets(
    'a real duration timeout stays recoverable and Retry seeks once',
    (tester) async {
      final fixture = _PlaybackFixture();
      final notifier = await fixture.createNotifier();
      final load = notifier.loadVideo(1, _one);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 4999));
      expect(notifier.state.isLoading, isTrue);
      expect(fixture.native.commands, ['open $_one']);
      await tester.pump(const Duration(milliseconds: 1));
      await load;
      expect(notifier.state.isLoading, isFalse);
      expect(notifier.state.errorCode, 'load');
      expect(fixture.native.commands, ['open $_one']);

      final retry = notifier.loadVideo(1, _one);
      await tester.pump();
      fixture.native.publishDuration(_duration);
      await tester.pump();
      await retry;
      expect(fixture.native.commands, [
        'open $_one',
        'open $_one',
        'seek 17',
        'play',
      ]);
      expect(notifier.state.errorCode, isNull);
      expect(notifier.state.isPlaying, isTrue);
      notifier.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'a file without a saved position still waits for a real duration',
    (tester) async {
      final fixture = _PlaybackFixture();
      fixture.repository.records[1]!.playbackPositions = [];
      final notifier = await fixture.createNotifier();
      final load = notifier.loadVideo(1, _one);
      await tester.pump();
      expect(fixture.native.commands, ['open $_one']);
      await tester.pump(const Duration(milliseconds: 4999));
      expect(notifier.state.isLoading, isTrue);
      await tester.pump(const Duration(milliseconds: 1));
      await load;
      expect(notifier.state.isLoading, isFalse);
      expect(notifier.state.errorCode, 'load');
      expect(fixture.native.commands, ['open $_one']);

      final retry = notifier.loadVideo(1, _one);
      await tester.pump();
      fixture.native.publishDuration(_duration);
      await tester.pump();
      await retry;
      expect(fixture.native.commands, ['open $_one', 'open $_one', 'play']);
      expect(notifier.state.errorCode, isNull);
      expect(notifier.state.isPlaying, isTrue);
      notifier.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'Back cancels a resume wait while the player route still exists',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      _mockChannel('window_manager', false);

      final fixture = _PlaybackFixture();
      final notifier = await fixture.createNotifier();
      final route = MaterialPageRoute<void>(
        builder: (_) => const PlayerScreen(animeId: 1, videoPath: _one),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(
              await SharedPreferences.getInstance(),
            ),
            animeDetailsProvider(1).overrideWith(
              (ref) => Stream.value(fixture.repository.records[1]),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(route),
                  child: const Text('Open episode'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open episode'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(fixture.native.commands, ['open $_one']);
      expect(notifier.state.isLoading, isTrue);

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      expect(route.animation!.status, AnimationStatus.reverse);
      fixture.native.publishDuration(_duration);
      await tester.pump(const Duration(milliseconds: 16));
      expect(notifier.mounted, isTrue);
      expect(fixture.native.commands, ['open $_one']);
      expect(notifier.state.duration, Duration.zero);

      await tester.pumpAndSettle();
      expect(find.byType(PlayerScreen), findsNothing);
      expect(find.text('Open episode'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'PlaybackEngine ignores delayed completed event from previous episode after B opens',
    (tester) async {
      final fixture = _PlaybackFixture();
      fixture.repository.records[1]!.episodePaths = [_one, _two, _three];
      final notifier = await fixture.createNotifier();

      final first = notifier.loadVideo(1, _one);
      await tester.pump();
      fixture.native.publishDuration(_duration);
      await tester.pump();
      await first;

      final second = notifier.loadVideo(1, _two);
      await tester.pump();
      fixture.native.publishDuration(const Duration(seconds: 60));
      await tester.pump();
      await second;
      expect(notifier.state.videoPath, _two);
      expect(notifier.state.isLoading, isFalse);

      // Simulate delayed completion emitted by the prior file arriving after B opened.
      fixture.native.publishCompleted(true);
      await tester.pump();

      expect(notifier.state.isVideoCompleted, isFalse);
      notifier.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'PlaybackEngine accepts a delayed completion only near the end of the current episode',
    (tester) async {
      final fixture = _PlaybackFixture();
      fixture.repository.records[1]!.episodePaths = [_one, _two, _three];
      final notifier = await fixture.createNotifier();
      final load = notifier.loadVideo(1, _one);
      await tester.pump();
      fixture.native.publishDuration(_duration);
      await tester.pump();
      await load;

      fixture.native.publishPosition(const Duration(seconds: 44));
      await tester.pump();
      fixture.native.publishCompleted(true);
      await tester.pump();

      expect(notifier.state.isVideoCompleted, isTrue);
      notifier.cancelAutoPlay();
      notifier.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'PlayerScreen flushes unsaved playback position when app moves to background',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      _mockChannel('window_manager', false);

      final fixture = _PlaybackFixture();
      final notifier = await fixture.createNotifier();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playerProvider.overrideWith(() => notifier),
            sharedPrefsProvider.overrideWithValue(
              await SharedPreferences.getInstance(),
            ),
            animeDetailsProvider(1).overrideWith(
              (ref) => Stream.value(fixture.repository.records[1]),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const PlayerScreen(animeId: 1, videoPath: _one),
          ),
        ),
      );
      await tester.pump();
      fixture.native.publishDuration(const Duration(seconds: 120));
      await tester.pump();
      expect(notifier.state.isLoading, isFalse);

      // Advance 10s past the 17s resume mark (< 15s periodic save interval).
      fixture.native.publishPosition(const Duration(seconds: 27));
      await tester.pump();
      expect(fixture.repository.savedPositions, isEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      expect(fixture.repository.savedPositions, contains((1, _one, 27)));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
