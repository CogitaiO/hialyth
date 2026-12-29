import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';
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
  final properties = <String, String>{};
  final rawCommands = <List<String>>[];
  final List<
    ({
      String type,
      String id,
      String? title,
      String? lang,
      String? externalFilename,
    })
  >
  _trackEntries = [];
  int _nextAudioId = 1;
  int _nextSubId = 1;
  Duration _fileDuration = Duration.zero;
  Completer<void>? seekGate;
  Completer<void>? commandGate;
  bool failProperties = false;
  bool failOpen = false;
  bool failStop = false;
  bool failRemove = false;
  String? unconfirmedLocation;
  String? failingLocation;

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

  void _publishTrackEntries() {
    _events.publishTracks(
      Tracks(
        audio: [
          AudioTrack.auto(),
          AudioTrack.no(),
          for (final entry in _trackEntries.where((e) => e.type == 'audio'))
            AudioTrack(entry.id, entry.title, entry.lang),
        ],
        subtitle: [
          SubtitleTrack.auto(),
          SubtitleTrack.no(),
          for (final entry in _trackEntries.where((e) => e.type == 'sub'))
            SubtitleTrack(entry.id, entry.title, entry.lang),
        ],
      ),
    );
  }

  @override
  Future<String> getProperty(
    String property, {
    bool waitForInitialization = true,
  }) async {
    if (property == 'duration') {
      return _fileDuration == Duration.zero
          ? ''
          : '${_fileDuration.inMicroseconds / Duration.microsecondsPerSecond}';
    }
    if (property == 'track-list/count') return '${_trackEntries.length}';
    final match = RegExp(r'^track-list/(\d+)/(type|id|external-filename)$')
        .firstMatch(property);
    if (match != null) {
      final index = int.parse(match[1]!);
      if (index < 0 || index >= _trackEntries.length) return '';
      final entry = _trackEntries[index];
      return switch (match[2]!) {
        'type' => entry.type,
        'id' => entry.id,
        'external-filename' => entry.externalFilename ?? '',
        _ => '',
      };
    }
    throw UnimplementedError(property);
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
    properties[property] = value;
  }

  @override
  Future<void> command(
    List<String> args, {
    bool waitForInitialization = true,
  }) async {
    rawCommands.add(List.of(args));
    if (commandGate != null) {
      final gate = commandGate!;
      commandGate = null;
      await gate.future;
    }
    final op = args.first;
    if (op == 'audio-add' || op == 'sub-add') {
      final location = args[1];
      if (location == failingLocation) {
        throw PlatformException(code: 'unreadable');
      }
      if (location == unconfirmedLocation) return;
      final isAudio = op == 'audio-add';
      final id = '${isAudio ? ++_nextAudioId : ++_nextSubId}';
      _trackEntries.add((
        type: isAudio ? 'audio' : 'sub',
        id: id,
        title: args.length > 3 ? args[3] : null,
        lang: args.length > 4 ? args[4] : null,
        externalFilename: location,
      ));
      _publishTrackEntries();
      return;
    }
    if (op == 'audio-remove' || op == 'sub-remove') {
      if (failRemove) throw StateError('remove failed');
      final type = op == 'audio-remove' ? 'audio' : 'sub';
      _trackEntries.removeWhere((e) => e.type == type && e.id == args[1]);
      _publishTrackEntries();
      return;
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
    if (failOpen) throw StateError('open failed');
    _trackEntries.clear();
    _nextAudioId = 1;
    _nextSubId = 1;
    publishDuration(Duration.zero);
  }

  @override
  Future<void> stop({
    bool open = false,
    bool notify = true,
    bool synchronized = true,
  }) async {
    commands.add('stop');
    if (failStop) throw StateError('stop failed');
    _trackEntries.clear();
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
          audio: [
            AudioTrack(
              '2',
              'Dub',
              'rus',
              uri: true,
              isDefault: true,
              codec: 'aac',
            ),
          ],
          subtitle: [SubtitleTrack('s1', 'Episode.ass', 'eng', codec: 'ass')],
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
      expect(tracks?.audio.single.isDefault, isTrue);
      expect(tracks?.audio.single.codec, 'aac');
      expect(tracks?.subtitle.single.isDefault, isFalse);
      expect(tracks?.subtitle.single.codec, 'ass');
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

  testWidgets(
    'PlaybackEngine disables auto-discovery, confirms added tracks and cleans up SAF descriptors',
    (tester) async {
      final native = _NativePlayback();
      var nextId = 10;
      final openCalls = <String>[];
      final closedIds = <int>[];
      final engine = PlaybackEngine(
        player: Player(platformPlayer: native),
        videoOutputFactory: (_) => fakes.FakeVideoOutput(),
        isAndroid: true,
        openDocument: (uri, {cancellation}) async {
          openCalls.add(uri);
          final id = ++nextId;
          return (id: id, fd: 100 + id);
        },
        closeDocument: (id) async => closedIds.add(id),
      );
      addTearDown(engine.dispose);
      PlaybackTracks? latestTracks;
      final sub = engine.tracksStream.listen((t) => latestTracks = t);
      addTearDown(sub.cancel);

      engine.configureExternalMedia(fontsDirectory: '/fonts');
      await engine.open(_one);
      expect(native.properties['sub-auto'], 'no');
      expect(native.properties['audio-file-auto'], 'no');
      expect(native.properties['sub-fonts-dir'], '/fonts');
      expect(native.commands, ['open fd://111']);
      expect(openCalls, [_one]);
      expect(closedIds, isEmpty);

      native.failingLocation = 'fd://112';
      native.unconfirmedLocation = 'fd://113';
      final signs = TrackLabelParser.parse(
        TrackLabelInput(
          kind: TrackKind.subtitle,
          folderSegments: ['RUS Subs', 'Studio A', 'Надписи'],
          externalBasename: 'ok.ass',
        ),
      );
      await engine.attachExternalTracks([
        const PlaybackExternalTrack(
          location: 'content://audit/bad.ass',
          audio: false,
          title: 'Bad',
        ),
        const PlaybackExternalTrack(
          location: 'content://audit/empty.ass',
          audio: false,
          title: 'Empty',
        ),
        PlaybackExternalTrack(
          location: 'content://audit/ok.ass',
          audio: false,
          title: 'Studio A',
          language: 'ru',
          label: signs,
        ),
        const PlaybackExternalTrack(
          location: 'content://audit/dub.mka',
          audio: true,
          title: 'Studio B',
          language: 'ru',
        ),
      ], cancelled: Completer<void>().future);
      await tester.pump();

      // Failed and unconfirmed leases close immediately; valid ones stay open.
      expect(closedIds, [12, 13]);
      expect(latestTracks?.subtitle.last.label, same(signs));
      expect(latestTracks?.audio.last.label, isNull);
      expect(
        latestTracks?.subtitle
            .where((t) => t.source == PlaybackTrackSource.attached)
            .single
            .title,
        'Studio A',
      );
      expect(
        latestTracks?.audio
            .where((t) => t.source == PlaybackTrackSource.attached)
            .single
            .title,
        'Studio B',
      );

      // Episode switch closes prior video and track leases.
      await engine.open(_two);
      expect(closedIds, containsAll([11, 12, 13, 14, 15]));
      expect(native.commands.last, 'open fd://116');

      // A failed open still stops and cleans up prior and failed descriptors.
      native.failOpen = true;
      await expectLater(engine.open(_three), throwsA(isA<PlaybackException>()));
      expect(closedIds, containsAll([16, 17]));
    },
  );

  const delayedTracks = [
    PlaybackExternalTrack(
      location: 'content://audit/late.ass',
      audio: false,
      title: 'Studio A',
      language: 'ru',
    ),
  ];

  PlaybackEngine documentEngine(_NativePlayback native, List<int> closedIds) {
    var nextId = 0;
    final engine = PlaybackEngine(
      player: Player(platformPlayer: native),
      videoOutputFactory: (_) => fakes.FakeVideoOutput(),
      isAndroid: true,
      openDocument: (uri, {cancellation}) async {
        final id = ++nextId;
        return (id: id, fd: 200 + id);
      },
      closeDocument: (id) async => closedIds.add(id),
    );
    addTearDown(engine.dispose);
    return engine;
  }

  test('cancelling an in-flight attachment awaits command completion, rolls back track and closes descriptor', () async {
    final native = _NativePlayback();
    final closedIds = <int>[];
    final engine = documentEngine(native, closedIds);
    await engine.open(_one);
    final gate = Completer<void>();
    native.commandGate = gate;
    final cancel = Completer<void>();
    final attach = engine.attachExternalTracks(
      delayedTracks,
      cancelled: cancel.future,
    );
    await Future<void>.delayed(Duration.zero);
    expect(native.rawCommands.single[0], 'sub-add');

    // Cancel while sub-add is still in flight.
    cancel.complete();
    await Future<void>.delayed(Duration.zero);
    // Descriptor must NOT be closed while sub-add is still running.
    expect(closedIds, isEmpty);
    expect(native.commands, isNot(contains('stop')));

    gate.complete();
    await attach;
    await Future<void>.delayed(Duration.zero);
    expect(native.rawCommands.any((c) => c[0] == 'sub-remove'), isTrue);
    expect(native.commands, contains('stop'));
    expect(closedIds, containsAll([1, 2]));
  });

  test('a delayed old add settles before a new episode opens', () async {
    final native = _NativePlayback();
    final closedIds = <int>[];
    final engine = documentEngine(native, closedIds);

    await engine.open(_one);
    final gate = Completer<void>();
    native.commandGate = gate;
    final attach = engine.attachExternalTracks(
      delayedTracks,
      cancelled: Completer<void>().future,
    );
    await Future<void>.delayed(Duration.zero);
    expect(native.rawCommands.single[0], 'sub-add');
    expect(closedIds, isEmpty);

    var opened = false;
    final opening = engine.open(_two).then((_) => opened = true);
    await Future<void>.delayed(Duration.zero);
    expect(opened, isFalse);
    expect(native.commands, ['open fd://201']);
    expect(closedIds, isEmpty);

    gate.complete();
    await Future<void>.delayed(Duration.zero);
    await opening;
    await attach;
    expect(native.rawCommands.any((c) => c[0] == 'sub-remove'), isTrue);
    expect(closedIds, containsAll([1, 2]));
    expect(closedIds, isNot(contains(3)));
    expect(native.commands, ['open fd://201', 'open fd://203']);
    expect(native._trackEntries, isEmpty);
  });

  testWidgets(
    'attachment deadline releases the caller and suppresses a late track',
    (tester) async {
      final native = _NativePlayback();
      final closedIds = <int>[];
      final engine = documentEngine(native, closedIds);
      PlaybackTracks? latestTracks;
      final subscription = engine.tracksStream.listen((t) => latestTracks = t);
      addTearDown(subscription.cancel);

      await engine.open(_one);
      await tester.pump();
      final gate = Completer<void>();
      native.commandGate = gate;
      var timedOut = false;
      final attach = expectLater(
        engine.attachExternalTracks(
          delayedTracks,
          cancelled: Completer<void>().future,
        ),
        throwsA(isA<TimeoutException>()),
      ).then((_) => timedOut = true);
      await tester.pump();
      expect(native.rawCommands.single[0], 'sub-add');
      expect(closedIds, isEmpty);

      await tester.pump(const Duration(milliseconds: 3999));
      expect(timedOut, isFalse);
      await tester.pump(const Duration(milliseconds: 1));
      expect(timedOut, isTrue);
      expect(closedIds, isEmpty);

      await engine.play();
      expect(native.commands, contains('play'));

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(native.rawCommands.any((c) => c[0] == 'sub-remove'), isTrue);
      expect(closedIds, contains(2));
      expect(
        latestTracks?.subtitle.where((t) => t.title == 'Studio A'),
        isEmpty,
      );
      await attach;
    },
  );

  test(
    'failed stop retains borrowed descriptors until the next open',
    () async {
      final native = _NativePlayback()..failStop = true;
      final closedIds = <int>[];
      final engine = documentEngine(native, closedIds);

      await engine.open(_one);
      final gate = Completer<void>();
      native.commandGate = gate;
      final cancel = Completer<void>();
      final attach = engine.attachExternalTracks(
        delayedTracks,
        cancelled: cancel.future,
      );
      await Future<void>.delayed(Duration.zero);
      expect(native.rawCommands.single[0], 'sub-add');

      cancel.complete();
      await Future<void>.delayed(Duration.zero);
      expect(closedIds, isEmpty);
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await attach;
      await Future<void>.delayed(Duration.zero);
      expect(native.commands, contains('stop'));
      expect(closedIds, [2]);

      await engine.open(_two);
      expect(closedIds, containsAll([1, 2]));
      expect(closedIds, isNot(contains(3)));
    },
  );

  test(
    'failed rollback and stop keep both leases until a successful open',
    () async {
      final native = _NativePlayback()
        ..failRemove = true
        ..failStop = true;
      final closed = <int>[];
      final engine = documentEngine(native, closed);
      await engine.open(_one);
      final cancel = Completer<void>();
      final gate = native.commandGate = Completer<void>();
      final attach = engine.attachExternalTracks(
        delayedTracks,
        cancelled: cancel.future,
      );
      await pumpEventQueue();
      cancel.complete();
      await attach;
      gate.complete();
      await pumpEventQueue();
      expect(native.commands.last, 'stop');
      expect(closed, isEmpty);
      final tracks = engine.tracksStream.first;
      final selection = engine.trackStream.first;
      native.publishTracks(
        const Tracks(
          subtitle: [
            SubtitleTrack('1', 'Embedded', 'en'),
            SubtitleTrack('2', 'Studio A', 'ru'),
          ],
        ),
      );
      native.publishTrack(
        const Track(subtitle: SubtitleTrack('2', 'Studio A', 'ru')),
      );
      expect((await tracks).subtitle.single.id, '1');
      expect((await selection).subtitle.isAuto, isTrue);
      native.failOpen = true;
      await expectLater(engine.open(_two), throwsA(isA<PlaybackException>()));
      expect(closed, isEmpty);
      native.failOpen = false;
      await engine.open(_three);
      expect(closed, unorderedEquals([1, 2, 3]));
    },
  );
}
