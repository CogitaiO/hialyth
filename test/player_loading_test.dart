import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/discord_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/providers/player/playback_engine.dart';
import 'package:nekaido_pre/providers/player/external_media_discovery.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';

class Repository extends Fake implements AnimeRepository {
  final records = <int, Anime>{};
  Completer<Anime?>? firstRead;
  @override
  Future<Anime?> getAnimeById(int id) => id == 1 && firstRead != null
      ? firstRead!.future
      : Future.value(records[id]);
  @override
  Future<void> savePlaybackPosition(int id, String path, int seconds) async {}
  @override
  Future<void> markEpisodeAsWatched(int id, String path) async {}
}

class Backend extends Fake implements PlaybackBackend {
  final opened = <String>[];
  final transport = <String>[];
  final properties = <String, String>{};
  bool disposed = false;
  bool failDuration = false;
  bool failOpen = false;
  Duration openDelay = Duration.zero;
  final volumes = <double>[];
  String? subtitles;
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration> get durationStream => const Stream.empty();
  @override
  Future<Duration> get currentDuration async => Duration.zero;
  @override
  Stream<bool> get playingStream => const Stream.empty();
  @override
  Stream<double> get volumeStream => const Stream.empty();
  @override
  Stream<Tracks> get tracksStream => const Stream.empty();
  @override
  Stream<Track> get trackStream => const Stream.empty();
  @override
  Stream<bool> get completedStream => const Stream.empty();
  @override
  Stream<PlayerLog> get logStream => const Stream.empty();
  @override
  void initialize({
    required double volume,
    required String audioLanguages,
    required String subtitleLanguages,
  }) {
    subtitles = subtitleLanguages;
  }

  @override
  void setProperty(String key, String value) {
    properties[key] = value;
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
  Future<void> play() async => transport.add('play');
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
  test(
    'opens local video, uses shared language defaults and respects disabled RPC',
    () async {
      await notifier.loadVideo(1, one);
      expect(backend.opened, [one]);
      expect(backend.transport, ['play']);
      expect(notifier.state.isPlaying, isTrue);
      expect(notifier.state.isLoading, isFalse);
      expect(presence.updates, 0);
      expect(backend.subtitles, 'eng,en,rus,ru');
      notifier.applyPreferences(
        audioLanguage: 'eng',
        subtitleLanguage: 'rus',
        discordEnabled: true,
      );
      expect(backend.properties['slang'], 'rus');
      expect(presence.updates, 1);
      notifier.applyPreferences(
        audioLanguage: 'eng',
        subtitleLanguage: 'eng',
        discordEnabled: false,
      );
      expect(presence.disposals, 1);
    },
  );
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
    await notifier.loadVideo(1, '${dir.path}/missing.mkv');
    expect(notifier.state.errorCode, 'missing');
    expect(notifier.state.isLoading, isFalse);
    await notifier.loadVideo(1, one);
    expect(notifier.state.errorCode, isNull);
    expect(backend.opened, [one]);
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
      final prefs = await SharedPreferences.getInstance();
      var scans = 0;
      var cancelled = false;
      final discovery = ExternalMediaDiscovery(
        cacheDuration: Duration.zero,
        timeout: const Duration(milliseconds: 20),
        listDirectory: (_) {
          scans++;
          if (scans == 1) {
            return Stream.value(File('${dir.path}/subs/episode.srt'));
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
      expect(backend.properties['sub-file-paths'], '${dir.path}/subs');
      await notifier.loadVideo(2, two);
      expect(cancelled, isTrue);
      expect(backend.properties['sub-file-paths'], isEmpty);
      expect(backend.opened, [one, two]);
      expect(notifier.state.isPlaying, isTrue);
      expect(notifier.state.errorCode, isNull);
    },
  );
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

  test(
    '500ms delayed open: Back cancels without seek/play, and latest episode wins',
    () async {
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
    },
  );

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
}
