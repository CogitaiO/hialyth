import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/core/diagnostics/event_projection.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/discord_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/providers/player/playback_backend.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/playback_video.dart';
import 'package:nekaido_pre/providers/player/external_media_discovery.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';

class Repository extends Fake implements AnimeRepository {
  final records = <int, Anime>{};
  final savedPositions = <(int, String, int)>[];
  final watchedEpisodes = <(int, String)>[];
  Completer<Anime?>? firstRead;
  Completer<void>? saveGate;
  Object? saveError;
  @override
  Future<Anime?> getAnimeById(int id) => id == 1 && firstRead != null
      ? firstRead!.future
      : Future.value(records[id]);
  @override
  Future<void> savePlaybackPosition(int id, String path, int seconds) async {
    if (saveGate != null) await saveGate!.future;
    if (saveError case final error?) throw error;
    savedPositions.add((id, path, seconds));
    final anime = records[id];
    if (anime != null) {
      anime.playbackPositions = [
        ...anime.playbackPositions.where((e) => e.path != path),
        PlaybackEntry()
          ..path = path
          ..position = seconds,
      ];
    }
  }

  @override
  Future<void> markEpisodeAsWatched(int id, String path) async {
    watchedEpisodes.add((id, path));
  }
}

class FakeVideoOutput implements PlaybackVideoOutput {
  FakeVideoOutput({this.config});

  final PlaybackVideoConfig? config;
  bool disposed = false;

  @override
  Widget buildView({Key? key}) => const ColoredBox(
    key: ValueKey('fake-video-output'),
    color: Color(0xFF000000),
  );

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class Backend extends Fake implements PlaybackBackend {
  final opened = <String>[];
  final transport = <String>[];
  final volumes = <double>[];
  final selectedAudio = <PlaybackAudioTrack>[];
  final selectedSubtitles = <PlaybackSubtitleTrack>[];
  final videoOutputs = <FakeVideoOutput>[];
  final autoPlayingController = StreamController<bool>.broadcast(sync: true);
  bool disposed = false;
  bool failDuration = false;
  bool failOpen = false;
  Duration openDelay = Duration.zero;
  String? subtitles;
  String? audioLanguage;
  String? subtitleLanguage;
  final attachments = <List<PlaybackExternalTrack>>[];
  Future<void>? attachmentGate;
  final attachmentStarted = Completer<void>();
  int released = 0;
  String? externalFontsDirectory;
  bool? subtitlesPositionVisible;
  int resetTrackSelections = 0;

  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Future<Duration> get currentDuration async => Duration.zero;
  @override
  Stream<bool> get playingStream => autoPlayingController.stream;
  @override
  Stream<double> get volumeStream => const Stream.empty();
  @override
  Stream<PlaybackTracks> get tracksStream => const Stream.empty();
  @override
  Stream<PlaybackTrackSelection> get trackStream => const Stream.empty();
  @override
  Stream<bool> get completedStream => const Stream.empty();
  @override
  Stream<PlaybackLogEvent> get logStream => const Stream.empty();
  @override
  Stream<List<String>> get subtitleStream => const Stream.empty();
  @override
  List<String> get currentSubtitleLines => const [];

  @override
  void initialize({
    required double volume,
    required String audioLanguages,
    required String subtitleLanguages,
  }) {
    subtitles = subtitleLanguages;
  }

  @override
  void configureLanguages({
    required String audioLanguage,
    required String subtitleLanguage,
  }) {
    this.audioLanguage = audioLanguage;
    this.subtitleLanguage = subtitleLanguage;
  }

  @override
  void resetTrackSelection() {
    resetTrackSelections++;
  }

  @override
  void configureExternalMedia({String? fontsDirectory}) {
    externalFontsDirectory = fontsDirectory;
  }

  @override
  Future<void> attachExternalTracks(
    List<PlaybackExternalTrack> tracks, {
    required Future<void> cancelled,
  }) async {
    attachments.add(tracks);
    if (!attachmentStarted.isCompleted) attachmentStarted.complete();
    unawaited(cancelled.then<void>((_) => released++));
    await attachmentGate;
  }

  @override
  void setSubtitlesPosition({required bool controlsVisible}) {
    subtitlesPositionVisible = controlsVisible;
  }

  @override
  PlaybackVideoOutput createVideoOutput(PlaybackVideoConfig config) {
    final output = FakeVideoOutput(config: config);
    videoOutputs.add(output);
    return output;
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> open(String path) async {
    opened.add(path);
    if (openDelay > Duration.zero) {
      await Future<void>.delayed(openDelay);
    }
    if (failOpen) throw StateError('Could not open video');
  }

  @override
  Future<void> seek(Duration value) async =>
      transport.add('seek ${value.inSeconds}');
  @override
  Future<void> play() async {
    transport.add('play');
    autoPlayingController.add(true);
  }

  @override
  Future<void> playOrPause() async {}
  @override
  Future<void> setAudioTrack(PlaybackAudioTrack track) async =>
      selectedAudio.add(track);
  @override
  Future<void> setSubtitleTrack(PlaybackSubtitleTrack track) async =>
      selectedSubtitles.add(track);
  @override
  Future<void> setRate(double rate) async {}
  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);
  @override
  Future<Duration?> waitForDuration({Future<void>? cancelled}) async {
    if (failDuration) throw TimeoutException('No duration');
    return const Duration(seconds: 45);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    if (!autoPlayingController.isClosed) await autoPlayingController.close();
  }
}

class _TrackStreamingBackend extends Backend {
  final _tracks = StreamController<PlaybackTracks>.broadcast(sync: true);
  final _track = StreamController<PlaybackTrackSelection>.broadcast(sync: true);
  PlaybackTracks nextTracks = const PlaybackTracks();
  PlaybackTrackSelection nextSelection = const PlaybackTrackSelection();

  @override
  Stream<PlaybackTracks> get tracksStream => _tracks.stream;

  @override
  Stream<PlaybackTrackSelection> get trackStream => _track.stream;

  @override
  Future<void> attachExternalTracks(
    List<PlaybackExternalTrack> tracks, {
    required Future<void> cancelled,
  }) async {
    await super.attachExternalTracks(tracks, cancelled: cancelled);
    _track.add(nextSelection);
    _tracks.add(nextTracks);
  }

  @override
  Future<void> dispose() async {
    await _tracks.close();
    await _track.close();
    await super.dispose();
  }
}

class _UnsupportedBackend extends Backend {
  @override
  void configureLanguages({
    required String audioLanguage,
    required String subtitleLanguage,
  }) {
    throw PlaybackException.unsupported('configureLanguages');
  }

  @override
  void resetTrackSelection() {
    throw PlaybackException.unsupported('resetTrackSelection');
  }

  @override
  void configureExternalMedia({String? fontsDirectory}) {
    throw PlaybackException.unsupported('configureExternalMedia');
  }

  @override
  void setSubtitlesPosition({required bool controlsVisible}) {
    throw PlaybackException.unsupported('setSubtitlesPosition');
  }

  @override
  PlaybackVideoOutput createVideoOutput(PlaybackVideoConfig config) {
    throw PlaybackException.unsupported('createVideoOutput');
  }
}

class Presence extends Fake implements DiscordService {
  int updates = 0;
  int disposals = 0;
  @override
  void updatePresence({
    required String title,
    required String episode,
    int? currentPositionSeconds,
    int? durationSeconds,
    bool isPlaying = true,
  }) {
    updates++;
  }

  @override
  void dispose() {
    disposals++;
  }
}

void main() {
  late Directory dir;
  late Repository repo;
  late Backend backend;
  late Presence presence;
  late PlayerNotifier notifier;
  late String one, two;
  setUp(() async {
    SharedPreferences.setMockInitialValues({'pref_discord': false});
    final prefs = await SharedPreferences.getInstance();
    dir = await Directory.systemTemp.createTemp('hialyth-player-');
    one = (await File('${dir.path}/one.mkv').create()).path;
    two = (await File('${dir.path}/two.mkv').create()).path;
    repo = Repository();
    backend = Backend();
    presence = Presence();
    repo.records[1] = Anime()
      ..id = 1
      ..title = 'One'
      ..episodePaths = [one];
    repo.records[2] = Anime()
      ..id = 2
      ..title = 'Two'
      ..episodePaths = [two];
    notifier = PlayerNotifier(
      repo,
      prefs,
      engine: backend,
      discordService: presence,
    );
  });
  tearDown(() async {
    if (notifier.mounted) notifier.dispose();
    await Future<void>.delayed(Duration.zero);
    await dir.delete(recursive: true);
  });
  test('opens local video, uses shared language defaults and respects disabled RPC', () async {
    await notifier.loadVideo(1, one);
    expect(backend.opened, [one]);
    expect(backend.transport, ['play']);
    expect(backend.resetTrackSelections, 1);
    expect(notifier.state.isPlaying, isTrue);
    expect(notifier.state.isLoading, isFalse);
    expect(presence.updates, 0);
    expect(backend.subtitles, 'eng,en,rus,ru');
    notifier.applyPreferences(
      audioLanguage: 'eng',
      subtitleLanguage: 'rus',
      discordEnabled: true,
    );
    expect(backend.audioLanguage, 'eng');
    expect(backend.subtitleLanguage, 'rus');
    expect(presence.updates, 1);
    notifier.applyPreferences(
      audioLanguage: 'eng',
      subtitleLanguage: 'eng',
      discordEnabled: false,
    );
    expect(presence.disposals, 1);
  });
  test(
    'newest request wins while an older repository request is pending',
    () async {
      repo.firstRead = Completer();
      final first = notifier.loadVideo(1, one);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final second = notifier.loadVideo(2, two);
      repo.firstRead!.complete(repo.records[1]);
      await Future.wait([first, second]);
      expect(backend.opened, [two]);
      expect(notifier.state.videoPath, two);
    },
  );
  test('closing during load prevents state updates and native opens', () async {
    repo.firstRead = Completer();
    final operation = notifier.loadVideo(1, one);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    notifier.dispose();
    repo.firstRead!.complete(repo.records[1]);
    await operation;
    await Future<void>.delayed(Duration.zero);
    expect(backend.opened, isEmpty);
    expect(backend.disposed, isTrue);
  });
  test('missing file becomes a recoverable error', () async {
    addTearDown(AppLog.resetForTests);
    await notifier.loadVideo(1, '${dir.path}/missing.mkv');
    await AppLog.flush();
    final failure = AppLog.recent.lastWhere(
      (r) => r.event == 'player.video.load.failed',
    );
    expect(failure.data?['stage'], 'probe');
    expect(notifier.state.errorCode, 'missing');
    expect(notifier.state.isLoading, isFalse);
    await notifier.loadVideo(1, one);
    expect(notifier.state.errorCode, isNull);
    expect(backend.opened, [one]);
  });
  test(
    'a previous position failure identifies the episode and preserves retry',
    () async {
      addTearDown(AppLog.resetForTests);
      repo.records[1]!.playbackPositions = [
        PlaybackEntry()
          ..path = one
          ..position = 20,
      ];
      await notifier.loadVideo(1, one);
      repo.saveError = PathAccessException(one, const OSError('denied', 13));
      await notifier.loadVideo(2, two);
      for (var i = 0; i < 10; i++) {
        if (AppLog.recent.any(
          (record) => record.event == 'player.progress.save.failed',
        )) {
          break;
        }
        await Future<void>.delayed(Duration.zero);
      }
      expect(notifier.state.videoPath, two);
      expect(notifier.state.errorCode, isNull);
      expect(notifier.state.isPlaying, isTrue);
      expect(backend.opened, [one, two]);
      expect(notifier.state.progressSaveFailed, isTrue);
      final failure = AppLog.recent.lastWhere(
        (record) => record.event == 'player.progress.save.failed',
      );
      expect(failure.data?['animeId'], 1);
      expect(failure.data?['operation'], 'persistProgress');
      expect(failure.data?['stage'], 'position');
      expect(failure.data?['reason'], 'accessDenied');
      expect(failure.message, isNot(contains(dir.path)));
      expect(failure.data.toString(), isNot(contains(dir.path)));
      expect(
        EventProjection().project([failure.toJson()]).single.toString(),
        isNot(contains(dir.path)),
      );
      expect(failure.data.toString(), isNot(contains('content://')));

      repo.saveError = null;
      await notifier.retryPendingProgress();
      expect(repo.savedPositions, contains((1, one, 20)));
      expect(notifier.state.progressSaveFailed, isFalse);
    },
  );
  test('failed probe retries link and log recovery', () async {
    await AppLog.resetForTests();
    addTearDown(AppLog.resetForTests);
    await initLogger(fileLogging: false);
    final path = '${dir.path}/recover.mkv';
    await notifier.loadVideo(1, path);
    expect(notifier.state.errorCode, 'missing');
    File(path).createSync();
    await notifier.loadVideo(1, path);
    expect(notifier.state.errorCode, isNull);
    await AppLog.flush();
    final events = AppLog.recent
        .where(
          (r) =>
              r.event == 'storage.probe.failed' ||
              r.event == 'storage.probe.recovered',
        )
        .map((r) => r.toJson())
        .toList();
    expect(events, hasLength(2));
    final projected = EventProjection().project(events);
    final firstData = projected.first['data'] as Map;
    final retryData = projected.last['data'] as Map;
    expect(firstData['stage'], 'probe');
    expect(retryData['parentOperationId'], firstData['operationId']);
  });
  test('failed open does not seek or play and supports retry', () async {
    repo.records[1]!.playbackPositions = [
      PlaybackEntry()
        ..path = one
        ..position = 17,
    ];
    backend.failOpen = true;
    await notifier.loadVideo(1, one);
    expect(notifier.state.errorCode, 'load');
    expect(notifier.state.isLoading, isFalse);
    expect(backend.transport, isEmpty);

    backend.failOpen = false;
    await notifier.loadVideo(1, one);
    expect(backend.opened, [one, one]);
    expect(notifier.state.errorCode, isNull);
    expect(backend.transport, ['seek 17', 'play']);
  });
  test('duration failure releases loading and supports retry', () async {
    repo.records[1]!.playbackPositions = [
      PlaybackEntry()
        ..path = one
        ..position = 30,
    ];
    backend.failDuration = true;
    await notifier.loadVideo(1, one);
    expect(notifier.state.errorCode, 'load');
    expect(notifier.state.isLoading, isFalse);
    expect(backend.transport, isEmpty);
    backend.failDuration = false;
    await notifier.loadVideo(1, one);
    expect(notifier.state.isPlaying, isTrue);
    expect(notifier.state.errorCode, isNull);
  });
  test(
    'external media timeout does not prevent playback or reuse old paths',
    () async {
      notifier.dispose();
      backend = Backend();
      presence = Presence();
      final prefs = await SharedPreferences.getInstance();
      var scans = 0;
      var cancelled = false;
      final discovery = ExternalMediaDiscovery(
        cacheDuration: Duration.zero,
        timeout: const Duration(milliseconds: 20),
        listDirectory: (_) {
          scans++;
          if (scans == 1) {
            return Stream.fromIterable([
              File(one),
              File('${dir.path}/subs/one.srt'),
            ]);
          }
          return StreamController<FileSystemEntity>(
            onCancel: () => cancelled = true,
          ).stream;
        },
      );
      notifier = PlayerNotifier(
        repo,
        prefs,
        engine: backend,
        discordService: presence,
        externalMedia: discovery,
      );
      await notifier.loadVideo(1, one);
      expect(
        backend.attachments.single.single.location,
        '${dir.path}/subs/one.srt',
      );
      await notifier.loadVideo(2, two);
      expect(cancelled, isTrue);
      expect(backend.attachments, hasLength(1));
      expect(backend.released, 1);
      expect(backend.opened, [one, two]);
      expect(notifier.state.isPlaying, isTrue);
      expect(notifier.state.errorCode, isNull);
    },
  );
  test(
    'only matched tracks attach, retaining studio, language and coverage',
    () async {
      for (final folder in [
        'RUS Subs/Studio A',
        'RUS Subs/Studio A/Надписи',
        'RUS Subs/Studio B',
        'ENG Subs/Studio B',
        'RUS Sound/Studio A',
        'RUS Sound/Studio B',
        'RUS Sound/Studio C',
      ]) {
        final ext = folder.contains('Sound') ? 'mka' : 'ass';
        await File('${dir.path}/$folder/one.$ext').create(recursive: true);
      }
      await File('${dir.path}/two.srt').create();
      await File('${dir.path}/one.unrecognized.ass').create();
      await notifier.loadVideo(1, one);
      final attached = backend.attachments.single;
      expect(attached, hasLength(7));
      expect(
        attached.where((track) => track.audio).map((track) => track.title),
        unorderedEquals(['Studio A', 'Studio B', 'Studio C']),
      );
      expect(
        attached.singleWhere((track) => track.language == 'en').title,
        'Studio B',
      );
      expect(
        attached.singleWhere((track) => track.title.contains('Signs')).language,
        'ru',
      );
      await notifier.loadVideo(2, two);
      expect(backend.released, 1);
      expect(backend.attachments.last.single.location, '${dir.path}/two.srt');
      notifier.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(backend.released, 2);
    },
  );

  test(
    'a cancelled optional attachment never starts the previous episode',
    () async {
      await File('${dir.path}/one.ass').create();
      final gate = Completer<void>();
      backend.attachmentGate = gate.future;
      final first = notifier.loadVideo(1, one);
      await backend.attachmentStarted.future;
      final second = notifier.loadVideo(2, two);
      await Future.wait([first, second]);
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(backend.released, 1);
      expect(backend.transport, ['play']);
      expect(notifier.state.videoPath, two);
    },
  );

  test('an optional attachment failure leaves the video playable', () async {
    await File('${dir.path}/one.ass').create();
    final gate = Completer<void>();
    backend.attachmentGate = gate.future;
    final load = notifier.loadVideo(1, one);
    await backend.attachmentStarted.future;
    gate.completeError(StateError('unreadable'));
    await load;
    expect(backend.transport, ['play']);
    expect(notifier.state.errorCode, isNull);
  });

  test('external tracks matching language preferences are selected when no per-title choice is saved', () async {
    notifier.dispose();
    SharedPreferences.setMockInitialValues({
      'pref_discord': false,
      'pref_alang': 'rus,ru',
      'pref_slang': 'eng,en,rus,ru',
    });
    final prefs = await SharedPreferences.getInstance();
    final tracksBackend = _TrackStreamingBackend();
    await File('${dir.path}/one.ru.mka').create();
    await File('${dir.path}/one.en.ass').create();
    final controller = PlayerNotifier(
      repo,
      prefs,
      engine: tracksBackend,
      discordService: presence,
    );
    addTearDown(() {
      if (controller.mounted) controller.dispose();
    });

    tracksBackend.nextTracks = const PlaybackTracks(
      audio: [
        PlaybackAudioTrack.auto(),
        PlaybackAudioTrack('1', 'Original', 'jpn'),
        PlaybackAudioTrack(
          '2',
          'Studio A',
          'ru',
          source: PlaybackTrackSource.attached,
        ),
      ],
      subtitle: [
        PlaybackSubtitleTrack.auto(),
        PlaybackSubtitleTrack.no(),
        PlaybackSubtitleTrack(
          '2',
          'Studio B',
          'en',
          source: PlaybackTrackSource.attached,
        ),
      ],
    );
    tracksBackend.nextSelection = const PlaybackTrackSelection(
      audio: PlaybackAudioTrack('1', 'Original', 'jpn'),
      subtitle: PlaybackSubtitleTrack.no(),
    );
    await controller.loadVideo(1, one);
    await Future<void>.delayed(Duration.zero);
    expect(tracksBackend.selectedAudio.single.id, '2');
    expect(tracksBackend.selectedSubtitles.single.id, '2');
    // Must not persist automatic language selection as an explicit per-anime override.
    expect(prefs.getString('anime_track_pref_1_audio'), isNull);
    expect(prefs.getString('anime_track_pref_1_subtitle'), isNull);
  });

  test('default language selection keeps higher-priority embedded audio over lower-priority external audio', () async {
    notifier.dispose();
    SharedPreferences.setMockInitialValues({
      'pref_discord': false,
      'pref_alang': 'jpn,jp,eng,en,rus,ru',
      'pref_slang': 'eng,en,rus,ru',
    });
    final prefs = await SharedPreferences.getInstance();
    final tracksBackend = _TrackStreamingBackend();
    await File('${dir.path}/one.ru.mka').create();
    await File('${dir.path}/one.en.ass').create();
    final controller = PlayerNotifier(
      repo,
      prefs,
      engine: tracksBackend,
      discordService: presence,
    );
    addTearDown(() {
      if (controller.mounted) controller.dispose();
    });

    tracksBackend.nextTracks = const PlaybackTracks(
      audio: [
        PlaybackAudioTrack.auto(),
        PlaybackAudioTrack('1', 'Original', 'jpn'),
        PlaybackAudioTrack(
          '2',
          'Studio A',
          'ru',
          source: PlaybackTrackSource.attached,
        ),
      ],
      subtitle: [
        PlaybackSubtitleTrack.auto(),
        PlaybackSubtitleTrack.no(),
        PlaybackSubtitleTrack(
          '2',
          'Studio B',
          'en',
          source: PlaybackTrackSource.attached,
        ),
      ],
    );
    tracksBackend.nextSelection = const PlaybackTrackSelection(
      audio: PlaybackAudioTrack('1', 'Original', 'jpn'),
      subtitle: PlaybackSubtitleTrack.no(),
    );
    await controller.loadVideo(1, one);
    await Future<void>.delayed(Duration.zero);
    expect(tracksBackend.selectedAudio, isEmpty);
    expect(tracksBackend.selectedSubtitles.single.id, '2');
  });

  test('unsupported optional backend operations are ignored safely', () async {
    final prefs = await SharedPreferences.getInstance();
    final unsupported = _UnsupportedBackend();
    addTearDown(AppLog.resetForTests);
    final controller = PlayerNotifier(
      repo,
      prefs,
      engine: unsupported,
      discordService: Presence(),
    );
    addTearDown(() {
      if (controller.mounted) controller.dispose();
    });

    await controller.loadVideo(1, one);
    expect(controller.state.errorCode, isNull);
    expect(controller.state.videoPath, one);
    expect(
      () => controller.applyPreferences(
        audioLanguage: 'eng',
        subtitleLanguage: 'rus',
        discordEnabled: false,
      ),
      returnsNormally,
    );
    expect(() => controller.toggleUi(), returnsNormally);
    expect(
      controller.createVideoOutput(
        const PlaybackVideoConfig(
          hardwareDecoderProfile: 'auto-safe',
          hardwareAccelerationEnabled: true,
        ),
      ),
      isA<UnsupportedPlaybackVideoOutput>(),
    );
    await AppLog.flush();
    final events = EventProjection().project(
      AppLog.recent.map((r) => r.toJson()),
    );
    final reset = events.singleWhere(
      (e) =>
          e['event'] == 'player.operation.unsupported' &&
          (e['data'] as Map)['operation'] == 'resetTrackSelection',
    );
    expect(reset['errorType'], 'PlaybackException');
    expect((reset['data'] as Map)['reason'], 'unsupported');
  });

  test('toggleUi forwards named subtitle-position operation', () async {
    await notifier.loadVideo(1, one);
    notifier.toggleUi();
    expect(backend.subtitlesPositionVisible, isFalse);
    notifier.toggleUi();
    expect(backend.subtitlesPositionVisible, isTrue);
  });

  test(
    'coalesces volume changes and flushes the last value on dispose',
    () async {
      final prefs = await SharedPreferences.getInstance();
      notifier.setVolume(10);
      notifier.setVolume(20);
      notifier.setVolume(30);
      expect(backend.volumes, [10, 20, 30]);
      expect(prefs.getDouble('player_volume'), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(prefs.getDouble('player_volume'), 30);
      notifier.setVolume(40);
      notifier.dispose();
      expect(prefs.getDouble('player_volume'), 40);
    },
  );

  test('500ms delayed open: Back cancels without seek/play, and latest episode wins', () async {
    backend.openDelay = const Duration(milliseconds: 500);
    repo.records[1]!.playbackPositions = [
      PlaybackEntry()
        ..path = one
        ..position = 15,
    ];
    repo.records[2]!.playbackPositions = [
      PlaybackEntry()
        ..path = two
        ..position = 25,
    ];

    // Case 1: Back cancels an in-flight 500ms open.
    final cancelledLoad = notifier.loadVideo(1, one);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    notifier.cancelPendingLoad();
    await cancelledLoad;
    expect(backend.opened, [one]);
    expect(backend.transport, isEmpty);
    expect(notifier.state.isPlaying, isFalse);

    // Case 2: Rapid switch during 500ms open — latest request wins.
    final first = notifier.loadVideo(1, one);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final second = notifier.loadVideo(2, two);
    await Future.wait([first, second]);
    expect(backend.opened, [one, one, two]);
    expect(backend.transport, ['seek 25', 'play']);
    expect(notifier.state.videoPath, two);
    expect(notifier.state.isPlaying, isTrue);
  });

  test(
    'autoDispose provider cleanup disposes the migrated notifier exactly once',
    () async {
      final container = ProviderContainer(
        overrides: [playerProvider.overrideWith(() => notifier)],
      );
      final sub = container.listen(playerProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(notifier.mounted, isTrue);
      expect(backend.disposed, isFalse);

      sub.close();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(notifier.mounted, isFalse);
      expect(presence.disposals, 1);
      expect(backend.disposed, isTrue);

      // A late manual disposal after provider cleanup is a no-op.
      notifier.dispose();
      expect(presence.disposals, 1);
      container.dispose();
    },
  );

  test('switching from a playing episode to a failing episode surfaces error and supports retry', () async {
    await notifier.loadVideo(1, one);
    expect(notifier.state.isPlaying, isTrue);
    expect(notifier.state.errorCode, isNull);

    backend.failOpen = true;
    await notifier.loadVideo(2, two);
    expect(notifier.state.videoPath, two);
    expect(notifier.state.isLoading, isFalse);
    expect(notifier.state.isPlaying, isFalse);
    expect(notifier.state.errorCode, 'load');

    backend.failOpen = false;
    await notifier.loadVideo(2, two);
    expect(notifier.state.videoPath, two);
    expect(notifier.state.isPlaying, isTrue);
    expect(notifier.state.errorCode, isNull);
  });

  group('A1 pending reproducers (AUD-003)', () {
    late String three;
    late _StreamBackend streamBackend;
    late PlayerNotifier streamNotifier;

    setUp(() async {
      three = (await File('${dir.path}/z_three.mkv').create()).path;
      repo.records[1]!.episodePaths = [one, two, three];
      streamBackend = _StreamBackend();
      final prefs = await SharedPreferences.getInstance();
      streamNotifier = PlayerNotifier(
        repo,
        prefs,
        engine: streamBackend,
        discordService: presence,
      );
    });

    tearDown(() async {
      if (streamNotifier.mounted) streamNotifier.dispose();
      await streamBackend.close();
      await Future<void>.delayed(Duration.zero);
    });

    test('late completed event from previous episode does not trigger next episode', () async {
      await streamNotifier.loadVideo(1, one);
      await streamNotifier.loadVideo(1, two);
      expect(streamNotifier.state.videoPath, two);
      expect(streamNotifier.state.isLoading, isFalse);

      // Simulate a delayed completion signal from episode A arriving after B
      // has finished loading.
      streamBackend.completedController.add(true);
      await pumpEventQueue();

      expect(streamNotifier.state.isVideoCompleted, isFalse);
      expect(streamBackend.opened, [one, two]);
    });

    test('late playing(false) event from previous episode does not pause or save current episode', () async {
      await streamNotifier.loadVideo(1, one);
      await streamNotifier.loadVideo(1, two);
      repo.savedPositions.clear();
      // B is awaiting its own confirmation, not confirmed by a stale stop.
      expect(streamNotifier.state.isPlaying, isFalse);
      expect(streamNotifier.state.isPlaybackConfirmed, isFalse);

      // Delayed pause/stop notification emitted when A was replaced by B.
      streamBackend.playingController.add(false);
      await pumpEventQueue();

      expect(streamNotifier.state.isPlaying, isFalse);
      expect(repo.savedPositions.where((e) => e.$2 == two), isEmpty);

      streamBackend.playingController.add(true);
      await pumpEventQueue();
      expect(streamNotifier.state.isPlaying, isTrue);
      expect(streamNotifier.state.errorCode, isNull);
    });

    test('late position event from previous episode does not overwrite or mark current episode watched', () async {
      await streamNotifier.loadVideo(1, one);
      await streamNotifier.loadVideo(1, two);
      streamBackend.durationController.add(const Duration(seconds: 100));
      await pumpEventQueue();
      repo.savedPositions.clear();
      repo.watchedEpisodes.clear();

      // Delayed end-of-episode position from A arrives while watching B.
      streamBackend.positionController.add(const Duration(seconds: 95));
      await pumpEventQueue();

      expect(streamNotifier.state.position, Duration.zero);
      expect(repo.watchedEpisodes, isEmpty);
      expect(repo.savedPositions.where((e) => e.$2 == two), isEmpty);
    });

    test('rapid close and immediate reopen preserves finalized position and serializes engine disposal', () async {
      repo.records[1]!.playbackPositions = [
        PlaybackEntry()
          ..path = one
          ..position = 17,
      ];
      final prefs = await SharedPreferences.getInstance();
      final firstBackend = _StreamBackend();
      addTearDown(firstBackend.close);
      final firstNotifier = PlayerNotifier(
        repo,
        prefs,
        engine: firstBackend,
        discordService: presence,
      );
      final firstContainer = ProviderContainer(
        overrides: [playerProvider.overrideWith(() => firstNotifier)],
      );
      addTearDown(firstContainer.dispose);
      final sub1 = firstContainer.listen(playerProvider, (_, _) {});
      await firstNotifier.loadVideo(1, one);
      firstBackend.playingController.add(true);
      await pumpEventQueue();
      firstBackend.durationController.add(const Duration(seconds: 100));
      // Advance 8s past the 17s checkpoint (< 15s threshold so only finalize saves 25s).
      firstBackend.positionController.add(const Duration(seconds: 25));
      await pumpEventQueue();
      expect(firstNotifier.state.position, const Duration(seconds: 25));
      expect(repo.savedPositions, isEmpty);

      // Block finalize DB write in flight while closing Session 1.
      final saveGate = repo.saveGate = Completer<void>();
      sub1.close();
      await pumpEventQueue();

      // Immediately open Session 2 before Session 1's unawaited finalize finishes.
      final secondBackend = _StreamBackend();
      addTearDown(secondBackend.close);
      final secondNotifier = PlayerNotifier(
        repo,
        prefs,
        engine: secondBackend,
        discordService: presence,
      );
      final secondContainer = ProviderContainer(
        overrides: [playerProvider.overrideWith(() => secondNotifier)],
      );
      addTearDown(secondContainer.dispose);
      final sub2 = secondContainer.listen(playerProvider, (_, _) {});
      addTearDown(sub2.close);

      final reopenFuture = secondNotifier.loadVideo(1, one);
      await pumpEventQueue();
      saveGate.complete();
      await reopenFuture;

      expect(secondBackend.transport, contains('seek 25'));
    });

    test(
      'confirmed session accepts current episode events after switching',
      () async {
        await streamNotifier.loadVideo(1, one);
        await streamNotifier.loadVideo(1, two);
        streamBackend.durationController.add(const Duration(seconds: 100));
        streamBackend.playingController.add(true);
        await pumpEventQueue();
        expect(streamNotifier.state.isPlaying, isTrue);

        streamBackend.positionController.add(const Duration(seconds: 95));
        await pumpEventQueue();
        expect(streamNotifier.state.position, const Duration(seconds: 95));

        streamBackend.completedController.add(true);
        await pumpEventQueue();
        expect(streamNotifier.state.isVideoCompleted, isTrue);
        streamNotifier.cancelAutoPlay();
      },
    );

    test('reopening playerProvider after autoDispose creates a fresh playback backend', () async {
      SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
      final prefs = await SharedPreferences.getInstance();
      final created = <_StreamBackend>[];
      final container = ProviderContainer(
        overrides: [
          animeRepoProvider.overrideWithValue(repo),
          sharedPrefsProvider.overrideWithValue(prefs),
          discordServiceProvider.overrideWithValue(presence),
          playbackBackendFactoryProvider.overrideWithValue(() {
            final backend = _StreamBackend();
            addTearDown(backend.close);
            created.add(backend);
            return backend;
          }),
        ],
      );
      addTearDown(container.dispose);

      final sub1 = container.listen(playerProvider, (_, _) {});
      await container.read(playerProvider.notifier).loadVideo(1, one);
      expect(created, hasLength(1));
      expect(created[0].disposed, isFalse);

      sub1.close();
      await pumpEventQueue();
      expect(created[0].disposed, isTrue);

      final sub2 = container.listen(playerProvider, (_, _) {});
      addTearDown(sub2.close);
      await container.read(playerProvider.notifier).loadVideo(1, two);
      expect(created, hasLength(2));
      expect(created[1].disposed, isFalse);
      expect(created[1].opened, [two]);
    });
  });
}

class _StreamBackend extends Backend {
  final positionController = StreamController<Duration>.broadcast();
  final durationController = StreamController<Duration>.broadcast();
  final playingController = StreamController<bool>.broadcast();
  final completedController = StreamController<bool>.broadcast();
  final tracksController = StreamController<PlaybackTracks>.broadcast();

  @override
  Stream<Duration> get positionStream => positionController.stream;
  @override
  Stream<Duration> get durationStream => durationController.stream;
  @override
  Stream<bool> get playingStream => playingController.stream;
  @override
  Stream<bool> get completedStream => completedController.stream;
  @override
  Stream<PlaybackTracks> get tracksStream => tracksController.stream;

  @override
  Future<Duration> get currentDuration async => const Duration(seconds: 100);

  @override
  Future<Duration?> waitForDuration({Future<void>? cancelled}) async {
    if (failDuration) throw TimeoutException('No duration');
    return const Duration(seconds: 100);
  }

  Future<void> close() async {
    await Future.wait([
      positionController.close(),
      durationController.close(),
      playingController.close(),
      completedController.close(),
      tracksController.close(),
    ]);
  }
}
