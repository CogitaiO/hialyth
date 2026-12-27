import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/playback_progress_store.dart';
import 'package:nekaido_pre/data/services/playback_progress_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/player/player_screen.dart';
import 'package:nekaido_pre/presentation/player/widgets/player_status_overlay.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/player/desktop_window_controller.dart';
import 'package:nekaido_pre/providers/player/playback_progress_tracker.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/playback_video.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';

import 'player_loading_test.dart' as fakes;

class _FlakyStore implements PlaybackProgressStore {
  int failSaveRemaining = 0;
  int failWatchRemaining = 0;
  Completer<void>? saveGate;
  bool alwaysFailWatch = false;
  final saved = <(int, String, int)>[];
  final watched = <(int, String)>[];
  int saveAttempts = 0;
  int watchAttempts = 0;

  @override
  Future<void> savePlaybackPosition(int id, String path, int seconds) async {
    saveAttempts++;
    final gate = saveGate;
    if (gate != null) await gate.future;
    if (failSaveRemaining > 0) {
      failSaveRemaining--;
      throw const WriteRejected();
    }
    saved.add((id, path, seconds));
  }

  @override
  Future<void> markEpisodeAsWatched(int id, String episodePath) async {
    watchAttempts++;
    if (alwaysFailWatch || failWatchRemaining > 0) {
      if (!alwaysFailWatch) failWatchRemaining--;
      throw StateError('disk busy');
    }
    watched.add((id, episodePath));
  }
}

class _ControlledBackend extends fakes.Backend {
  bool autoConfirm = true;
  final playingController = StreamController<bool>.broadcast(sync: true);
  final positionController = StreamController<Duration>.broadcast(sync: true);
  final durationController = StreamController<Duration>.broadcast(sync: true);
  final tracksController = StreamController<PlaybackTracks>.broadcast(
    sync: true,
  );
  final trackController = StreamController<PlaybackTrackSelection>.broadcast(
    sync: true,
  );
  final completedController = StreamController<bool>.broadcast(sync: true);
  final logController = StreamController<PlaybackLogEvent>.broadcast(
    sync: true,
  );
  Completer<void>? openGate;
  Completer<void>? seekGate;
  Completer<void>? seekStarted;
  Object? openError;
  bool failSeek = false;
  bool failPlayOrPause = false;
  bool failRate = false;
  bool failVolume = false;
  bool throwDispose = false;

  @override
  Stream<bool> get playingStream => playingController.stream;
  @override
  Stream<Duration> get positionStream => positionController.stream;
  @override
  Stream<Duration> get durationStream => durationController.stream;
  @override
  Stream<PlaybackTracks> get tracksStream => tracksController.stream;
  @override
  Stream<PlaybackTrackSelection> get trackStream => trackController.stream;
  @override
  Stream<bool> get completedStream => completedController.stream;
  @override
  Stream<PlaybackLogEvent> get logStream => logController.stream;
  @override
  Future<Duration> get currentDuration async => const Duration(seconds: 100);

  @override
  Future<Duration?> waitForDuration({Future<void>? cancelled}) async {
    if (failDuration) throw TimeoutException('No duration');
    return const Duration(seconds: 100);
  }

  @override
  Future<void> open(String path) async {
    opened.add(path);
    final gate = openGate;
    openGate = null;
    if (gate != null) await gate.future;
    if (openError != null) throw openError!;
  }

  @override
  Future<void> play() async {
    transport.add('play');
    if (autoConfirm) playingController.add(true);
  }

  @override
  Future<void> playOrPause() async {
    if (failPlayOrPause) throw StateError('play failed');
  }

  @override
  Future<void> seek(Duration value) async {
    final started = seekStarted;
    if (started != null && !started.isCompleted) started.complete();
    final gate = seekGate;
    if (gate != null) await gate.future;
    if (failSeek) throw StateError('seek failed');
    transport.add('seek ${value.inSeconds}');
  }

  @override
  Future<void> setRate(double rate) async {
    if (failRate) throw StateError('rate failed');
    transport.add('rate $rate');
  }

  @override
  Future<void> setVolume(double volume) async {
    if (failVolume) throw StateError('volume failed');
    volumes.add(volume);
  }

  @override
  PlaybackVideoOutput createVideoOutput(PlaybackVideoConfig config) {
    if (failCreateOutput) throw StateError('output failed');
    return super.createVideoOutput(config);
  }

  bool failCreateOutput = false;

  @override
  Future<void> dispose() async {
    for (final controller in [
      playingController,
      positionController,
      durationController,
      tracksController,
      trackController,
      completedController,
      logController,
    ]) {
      if (!controller.isClosed) await controller.close();
    }
    await super.dispose();
    if (throwDispose) throw StateError('dispose failed');
  }
}

class _FakeDesktopWindow implements DesktopWindowController {
  _FakeDesktopWindow({this.throwOnEnter = false});

  bool throwOnEnter;
  bool isPiP = false;

  @override
  bool get isDesktop => true;

  @override
  Future<void> enterPiP({required void Function() onPiPChanged}) async {
    onPiPChanged();
    if (throwOnEnter) throw StateError('pip failed');
    isPiP = true;
  }

  @override
  Future<void> exitPiP() async {
    isPiP = false;
  }

  @override
  Future<bool> exitFullScreenIfActive() async => false;

  @override
  Future<void> restoreAfterPiP() async {}

  @override
  Future<void> toggleFullscreen() async {}
}

void main() {
  late Directory dir;
  late String one;
  late String two;
  late fakes.Repository repo;
  late _ControlledBackend backend;
  late SharedPreferences prefs;
  late PlayerNotifier notifier;

  setUp(() async {
    await AppLog.resetForTests();
    SharedPreferences.setMockInitialValues({'pref_discord': false});
    prefs = await SharedPreferences.getInstance();
    dir = await Directory.systemTemp.createTemp('hialyth-playback-recovery-');
    one = (await File('${dir.path}/one.mkv').create()).path;
    two = (await File('${dir.path}/two.mkv').create()).path;
    repo = fakes.Repository();
    repo.records[1] = Anime()
      ..id = 1
      ..title = 'One'
      ..episodePaths = [one, two];
    repo.records[2] = Anime()
      ..id = 2
      ..title = 'Two'
      ..episodePaths = [two];
    backend = _ControlledBackend();
    notifier = PlayerNotifier(
      repo,
      prefs,
      engine: backend,
      discordService: fakes.Presence(),
    );
  });

  tearDown(() async {
    if (notifier.mounted) notifier.dispose();
    await Future<void>.delayed(Duration.zero);
    if (dir.existsSync()) await dir.delete(recursive: true);
  });

  group('Playback progress tracker recovery', () {
    test(
      'retries a failed watched mark and logs only after persistence',
      () async {
        final store = _FlakyStore()..failWatchRemaining = 1;
        final tracker = PlaybackProgressTracker(PlaybackProgressService(store))
          ..restore(null, '/anime/1.mkv');

        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 90),
          duration: const Duration(seconds: 100),
        );
        expect(store.watched, isEmpty);
        await AppLog.flush();
        expect(
          AppLog.recent.where((r) => r.event == 'playback.episode.watched'),
          isEmpty,
        );

        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 91),
          duration: const Duration(seconds: 100),
        );
        expect(store.watched, [(1, '/anime/1.mkv')]);
        await AppLog.flush();
        expect(
          AppLog.recent.where((r) => r.event == 'playback.episode.watched'),
          hasLength(1),
        );

        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 95),
          duration: const Duration(seconds: 100),
        );
        expect(store.watchAttempts, 2);
        await AppLog.flush();
        expect(
          AppLog.recent.where((r) => r.event == 'playback.episode.watched'),
          hasLength(1),
        );
        final failure = AppLog.recent.firstWhere(
          (record) => record.event == 'player.progress.save.failed',
        );
        expect(failure.data?['operation'], 'persistProgress');
        expect(failure.data?['stage'], 'watched');
        expect(failure.data?['reason'], 'unknown');
      },
    );

    test(
      'does not advance the position throttle after a failed write',
      () async {
        final store = _FlakyStore()..failSaveRemaining = 1;
        final tracker = PlaybackProgressTracker(PlaybackProgressService(store))
          ..restore(null, '/anime/1.mkv');

        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 20),
          duration: const Duration(seconds: 100),
        );
        expect(store.saved, isEmpty);
        expect(store.saveAttempts, 1);
        await AppLog.flush();
        expect(
          AppLog.recent.where((r) => r.event == 'player.progress.save.failed'),
          hasLength(1),
        );

        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 21),
          duration: const Duration(seconds: 100),
        );
        expect(store.saved, [(1, '/anime/1.mkv', 21)]);
        await AppLog.flush();
        expect(
          AppLog.recent.where(
            (r) => r.event == 'player.progress.save.recovered',
          ),
          hasLength(1),
        );

        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 30),
          duration: const Duration(seconds: 100),
        );
        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 36),
          duration: const Duration(seconds: 100),
        );
        expect(store.saved, [(1, '/anime/1.mkv', 21), (1, '/anime/1.mkv', 36)]);
      },
    );

    test('coalesces newer positions while one write is in flight', () async {
      final store = _FlakyStore();
      final gate = store.saveGate = Completer<void>();
      final tracker = PlaybackProgressTracker(PlaybackProgressService(store))
        ..restore(null, '/anime/1.mkv');

      final first = tracker.onPosition(
        animeId: 1,
        videoPath: '/anime/1.mkv',
        position: const Duration(seconds: 20),
        duration: const Duration(seconds: 100),
      );
      await Future<void>.delayed(Duration.zero);
      final second = tracker.onPosition(
        animeId: 1,
        videoPath: '/anime/1.mkv',
        position: const Duration(seconds: 40),
        duration: const Duration(seconds: 100),
      );
      final third = tracker.onPosition(
        animeId: 1,
        videoPath: '/anime/1.mkv',
        position: const Duration(seconds: 41),
        duration: const Duration(seconds: 100),
      );
      gate.complete();
      await Future.wait([first, second, third]);

      expect(store.saved.last, (1, '/anime/1.mkv', 40));
      expect(store.saved, hasLength(2));
    });

    test(
      'near-end finalization retries watched before resetting position',
      () async {
        final store = _FlakyStore()..failWatchRemaining = 1;
        final tracker = PlaybackProgressTracker(PlaybackProgressService(store))
          ..restore(null, '/anime/1.mkv');
        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 90),
          duration: const Duration(seconds: 100),
        );
        expect(store.watched, isEmpty);

        await tracker.finalize(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 98),
          duration: const Duration(seconds: 100),
        );
        expect(store.watched, [(1, '/anime/1.mkv')]);
        expect(store.saved.last, (1, '/anime/1.mkv', 0));
        await AppLog.flush();
        expect(
          AppLog.recent.where((r) => r.event == 'playback.episode.watched'),
          hasLength(1),
        );
      },
    );

    test(
      'near-end finalization preserves last position if watched fails',
      () async {
        final store = _FlakyStore()..alwaysFailWatch = true;
        final tracker = PlaybackProgressTracker(PlaybackProgressService(store))
          ..restore(null, '/anime/1.mkv');
        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 90),
          duration: const Duration(seconds: 100),
        );
        await tracker.finalize(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 98),
          duration: const Duration(seconds: 100),
        );
        expect(store.watched, isEmpty);
        expect(store.saved.last, (1, '/anime/1.mkv', 98));
        expect(store.saved.any((entry) => entry.$3 == 0), isFalse);
        expect(store.watchAttempts, lessThanOrEqualTo(3));
      },
    );

    test(
      'reopening an already watched episode does not mark it again',
      () async {
        final store = _FlakyStore();
        final anime = Anime()
          ..id = 1
          ..watchedEpisodes = ['/anime/1.mkv'];
        final tracker = PlaybackProgressTracker(PlaybackProgressService(store));
        expect(tracker.restore(anime, '/anime/1.mkv'), 0);
        await tracker.onPosition(
          animeId: 1,
          videoPath: '/anime/1.mkv',
          position: const Duration(seconds: 95),
          duration: const Duration(seconds: 100),
        );
        expect(store.watched, isEmpty);
      },
    );
  });

  group('Player playback recovery', () {
    test(
      'blocking previous progress does not block opening the next file',
      () async {
        repo.records[1]!.playbackPositions = [
          PlaybackEntry()
            ..path = one
            ..position = 20,
        ];
        await notifier.loadVideo(1, one);
        final gate = repo.saveGate = Completer<void>();
        await notifier.loadVideo(2, two);
        expect(backend.opened, [one, two]);
        expect(notifier.state.videoPath, two);
        expect(notifier.state.errorCode, isNull);
        expect(notifier.state.isPlaying, isTrue);
        gate.complete();
        for (var i = 0; i < 20; i++) {
          if (repo.savedPositions.contains((1, one, 20))) break;
          await Future<void>.delayed(Duration.zero);
        }
        expect(repo.savedPositions, contains((1, one, 20)));
      },
    );

    test(
      'no confirmation fails after a bounded wait and can be retried',
      () async {
        backend.autoConfirm = false;
        final controller = PlayerNotifier(
          repo,
          prefs,
          engine: backend,
          discordService: fakes.Presence(),
          confirmationTimeout: const Duration(milliseconds: 40),
        );
        addTearDown(() {
          if (controller.mounted) controller.dispose();
        });
        await controller.loadVideo(1, one);
        expect(controller.state.isLoading, isFalse);
        expect(controller.state.isPlaying, isFalse);
        expect(controller.state.isPlaybackConfirmed, isFalse);
        expect(controller.state.errorCode, isNull);

        await Future<void>.delayed(const Duration(milliseconds: 70));
        expect(controller.state.errorCode, 'timeout');
        expect(controller.state.isLoading, isFalse);
        expect(controller.state.isPlaying, isFalse);
        await AppLog.flush();
        final failure = AppLog.recent.firstWhere(
          (record) => record.event == 'player.playback.failed',
        );
        expect(failure.data?['operation'], 'playback');
        expect(failure.data?['stage'], 'confirmation');
        expect(failure.data?['reason'], 'timeout');

        backend.autoConfirm = true;
        await controller.loadVideo(1, one);
        expect(controller.state.errorCode, isNull);
        expect(controller.state.isPlaying, isTrue);
      },
    );

    test(
      'delayed confirmation is accepted and gates position progress',
      () async {
        backend.autoConfirm = false;
        final controller = PlayerNotifier(
          repo,
          prefs,
          engine: backend,
          discordService: fakes.Presence(),
          confirmationTimeout: const Duration(milliseconds: 200),
        );
        addTearDown(() {
          if (controller.mounted) controller.dispose();
        });
        await controller.loadVideo(1, one);
        backend.positionController.add(const Duration(seconds: 30));
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.position, Duration.zero);
        expect(repo.savedPositions, isEmpty);

        backend.playingController.add(true);
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.isPlaying, isTrue);
        expect(controller.state.isPlaybackConfirmed, isTrue);
        backend.positionController.add(const Duration(seconds: 31));
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.position, const Duration(seconds: 31));
        await Future<void>.delayed(const Duration(milliseconds: 230));
        expect(controller.state.errorCode, isNull);
      },
    );

    test('temporary buffering does not become a terminal failure', () async {
      final controller = PlayerNotifier(
        repo,
        prefs,
        engine: backend,
        discordService: fakes.Presence(),
        confirmationTimeout: const Duration(milliseconds: 60),
      );
      addTearDown(() {
        if (controller.mounted) controller.dispose();
      });
      await controller.loadVideo(1, one);
      expect(controller.state.isPlaying, isTrue);
      backend.playingController.add(false);
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.isPlaying, isFalse);
      expect(controller.state.errorCode, isNull);
      backend.playingController.add(true);
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.isPlaying, isTrue);
      expect(controller.state.isPlaybackConfirmed, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.state.errorCode, isNull);
    });

    test(
      'fatal backend log fails playback while warnings remain usable',
      () async {
        await notifier.loadVideo(1, one);
        backend.logController.add(
          const PlaybackLogEvent(
            prefix: 'mpv',
            level: PlaybackLogLevel.warning,
            text: 'temporary warning',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(notifier.state.errorCode, isNull);

        backend.logController.add(
          const PlaybackLogEvent(
            prefix: 'mpv',
            level: PlaybackLogLevel.fatal,
            text: 'decoder failed',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(notifier.state.errorCode, 'playback');
        expect(notifier.state.isLoading, isFalse);
        expect(notifier.state.isPlaying, isFalse);
        await AppLog.flush();
        final failure = AppLog.recent.firstWhere(
          (record) => record.event == 'player.playback.failed',
        );
        expect(failure.data?['stage'], 'backend');
        expect(failure.data?['reason'], 'decode');

        await notifier.loadVideo(1, one);
        expect(notifier.state.errorCode, isNull);
        expect(notifier.state.isPlaying, isTrue);
      },
    );

    test(
      'throwing engine commands degrade locally and roll back state',
      () async {
        await notifier.loadVideo(1, one);
        backend.failSeek = true;
        await notifier.seek(const Duration(seconds: 30));
        expect(notifier.state.position, Duration.zero);
        expect(notifier.state.errorCode, isNull);
        await AppLog.flush();
        expect(
          AppLog.recent.any(
            (record) =>
                record.event == 'player.command.failed' &&
                record.data?['operation'] == 'seek',
          ),
          isTrue,
        );
        backend.failSeek = false;
        await notifier.seek(const Duration(seconds: 30));
        expect(notifier.state.position, const Duration(seconds: 30));

        backend.failPlayOrPause = true;
        await notifier.togglePlay();
        expect(notifier.state.isPlaying, isTrue);
        await AppLog.flush();
        expect(
          AppLog.recent.any(
            (record) =>
                record.event == 'player.command.failed' &&
                record.data?['operation'] == 'playOrPause',
          ),
          isTrue,
        );
        backend.failPlayOrPause = false;

        backend.failRate = true;
        await notifier.setPlaybackSpeed(2.0);
        expect(notifier.state.playbackSpeed, 1.0);
        await AppLog.flush();
        expect(
          AppLog.recent.any((record) => record.event == 'player.speed.changed'),
          isFalse,
        );
        backend.failRate = false;
        await notifier.setPlaybackSpeed(1.5);
        expect(notifier.state.playbackSpeed, 1.5);

        backend.failVolume = true;
        await notifier.setVolume(70);
        expect(notifier.state.volume, 100);
        backend.failVolume = false;
        await notifier.setVolume(70);
        expect(notifier.state.volume, 70);
        expect(backend.volumes, [70]);
      },
    );

    test('stream errors are handled at the owning boundary', () async {
      await notifier.loadVideo(1, one);
      backend.positionController.addError(StateError('stream failed'));
      await Future<void>.delayed(Duration.zero);
      await AppLog.flush();
      expect(
        AppLog.recent.any(
          (record) =>
              record.event == 'player.stream.failed' &&
              record.data?['stage'] == 'position',
        ),
        isTrue,
      );
      expect(notifier.state.errorCode, isNull);
    });

    test('picture-in-picture failure rolls back optimistic state', () async {
      final desktop = _FakeDesktopWindow(throwOnEnter: true);
      final controller = PlayerNotifier(
        repo,
        prefs,
        engine: backend,
        discordService: fakes.Presence(),
        desktopWindow: desktop,
      );
      addTearDown(() {
        if (controller.mounted) controller.dispose();
      });
      await controller.togglePiP();
      expect(controller.state.isPiP, isFalse);
      await AppLog.flush();
      expect(
        AppLog.recent.any(
          (record) => record.event == 'player.pip.toggle.failed',
        ),
        isTrue,
      );
    });

    test('engine dispose failure is contained during teardown', () async {
      await notifier.loadVideo(1, one);
      backend.throwDispose = true;
      notifier.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await AppLog.flush();
      expect(
        AppLog.recent.any(
          (record) => record.event == 'player.engine.dispose.failed',
        ),
        isTrue,
      );
    });

    test('switch and Back finalize the same near-end state', () async {
      repo.records[1]!.playbackPositions = [
        PlaybackEntry()
          ..path = one
          ..position = 98,
      ];
      await notifier.loadVideo(1, one);
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          position: const Duration(seconds: 98),
          duration: const Duration(seconds: 100),
        ),
      );
      await notifier.loadVideo(1, two);
      for (var i = 0; i < 50; i++) {
        if (repo.watchedEpisodes.contains((1, one)) &&
            repo.savedPositions.any((entry) => entry.$2 == one)) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(repo.watchedEpisodes, contains((1, one)));
      expect(repo.savedPositions, contains((1, one, 0)));

      final backRepo = fakes.Repository()
        ..records[1] = (Anime()
          ..id = 1
          ..title = 'One'
          ..episodePaths = [one, two]);
      final backBackend = _ControlledBackend();
      final backNotifier = PlayerNotifier(
        backRepo,
        prefs,
        engine: backBackend,
        discordService: fakes.Presence(),
      );
      await backNotifier.loadVideo(1, one);
      backNotifier.state = backNotifier.state.copyWith(
        playback: backNotifier.state.playback.copyWith(
          position: const Duration(seconds: 98),
          duration: const Duration(seconds: 100),
        ),
      );
      backNotifier.dispose();
      for (var i = 0; i < 50; i++) {
        if (backRepo.watchedEpisodes.contains((1, one)) &&
            backRepo.savedPositions.any((entry) => entry.$2 == one)) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      expect(backRepo.watchedEpisodes, contains((1, one)));
      expect(backRepo.savedPositions, contains((1, one, 0)));
      expect(backRepo.savedPositions.any((entry) => entry.$3 == 98), isFalse);
    });

    testWidgets('manual seek cancels a pending next-episode countdown', (
      tester,
    ) async {
      await tester.runAsync(() => notifier.loadVideo(1, one));
      await tester.pump();
      expect(backend.opened, [one]);
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          position: const Duration(seconds: 98),
          duration: const Duration(seconds: 100),
        ),
      );
      backend.completedController.add(true);
      await tester.pump();
      expect(notifier.state.isVideoCompleted, isTrue);
      await tester.runAsync(() => notifier.seek(const Duration(seconds: 40)));
      await tester.pump();
      expect(notifier.state.isVideoCompleted, isFalse);
      await tester.pump(const Duration(seconds: 6));
      expect(backend.opened, [one]);
    });

    test(
      'late events from a previous media session are ignored on switch',
      () async {
        await notifier.loadVideo(1, one);
        expect(backend.opened, [one]);
        final gate = Completer<void>();
        backend.openGate = gate;
        final second = notifier.loadVideo(1, two);
        for (var i = 0; i < 50; i++) {
          if (backend.opened.contains(two)) break;
          await Future<void>.delayed(Duration.zero);
        }
        expect(backend.opened, [one, two]);
        expect(notifier.state.videoPath, two);

        backend.playingController.add(true);
        backend.durationController.add(const Duration(seconds: 99));
        backend.tracksController.add(
          const PlaybackTracks(
            audio: [PlaybackAudioTrack('9', 'Old', 'eng')],
            subtitle: [PlaybackSubtitleTrack('8', 'Old', 'eng')],
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(notifier.state.isPlaying, isFalse);
        expect(notifier.state.isPlaybackConfirmed, isFalse);
        expect(notifier.state.duration, Duration.zero);
        expect(notifier.state.audioTracks, isEmpty);

        gate.complete();
        await second;
        expect(notifier.state.isPlaying, isTrue);
        expect(notifier.state.audioTracks, isEmpty);
        expect(notifier.state.errorCode, isNull);
      },
    );

    test(
      'replaces a backend after a timed-out open when a factory is available',
      () async {
        final firstBackend = _ControlledBackend();
        final secondBackend = _ControlledBackend();
        final created = [firstBackend, secondBackend];
        final controller = PlayerNotifier(
          repo,
          prefs,
          engineFactory: () => created.removeAt(0),
          discordService: fakes.Presence(),
          openTimeout: const Duration(milliseconds: 30),
        );
        addTearDown(() {
          if (controller.mounted) controller.dispose();
        });
        final gate = Completer<void>();
        firstBackend.openGate = gate;
        await controller.loadVideo(1, one);
        expect(controller.state.errorCode, 'load');
        expect(created, [secondBackend]);

        await controller.loadVideo(2, two);
        expect(firstBackend.disposed, isTrue);
        expect(secondBackend.opened, [two]);
        expect(controller.state.videoPath, two);
        expect(controller.state.isPlaying, isTrue);
        expect(controller.state.errorCode, isNull);

        gate.complete();
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.videoPath, two);
        expect(controller.state.animeId, 2);
      },
    );

    test('a failed replacement stays retryable and does not install a disposed backend', () async {
      final firstBackend = _ControlledBackend();
      final secondBackend = _ControlledBackend();
      var factoryCalls = 0;
      final controller = PlayerNotifier(
        repo,
        prefs,
        engineFactory: () {
          factoryCalls++;
          if (factoryCalls == 1) return firstBackend;
          if (factoryCalls == 2) throw StateError('factory failed');
          return secondBackend;
        },
        discordService: fakes.Presence(),
        openTimeout: const Duration(milliseconds: 30),
      );
      addTearDown(() {
        if (controller.mounted) controller.dispose();
      });
      final firstGate = Completer<void>();
      firstBackend.openGate = firstGate;
      await controller.loadVideo(1, one);
      expect(controller.state.errorCode, 'load');

      await controller.loadVideo(2, two);
      expect(controller.state.errorCode, 'load');
      expect(controller.state.isLoading, isFalse);
      expect(secondBackend.opened, isEmpty);
      expect(factoryCalls, 2);

      await controller.loadVideo(2, two);
      expect(controller.state.errorCode, isNull);
      expect(controller.state.videoPath, two);
      expect(controller.state.isPlaying, isTrue);
      expect(secondBackend.opened, [two]);
      expect(factoryCalls, 3);
      firstGate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.videoPath, two);
      expect(controller.state.errorCode, isNull);
    });

    test('a late seek failure after switching does not roll back the new episode position', () async {
      await notifier.loadVideo(1, one);
      notifier.state = notifier.state.copyWith(
        playback: notifier.state.playback.copyWith(
          position: const Duration(seconds: 15),
        ),
      );
      backend
        ..failSeek = true
        ..seekGate = Completer<void>()
        ..seekStarted = Completer<void>();
      final gate = backend.seekGate!;
      final started = backend.seekStarted!;
      final pendingSeek = notifier.seek(const Duration(seconds: 30));
      await started.future;
      backend
        ..seekGate = null
        ..seekStarted = null;
      await notifier.loadVideo(2, two);
      expect(notifier.state.videoPath, two);
      expect(notifier.state.position, Duration.zero);

      gate.complete();
      await pendingSeek;
      expect(notifier.state.videoPath, two);
      expect(notifier.state.position, Duration.zero);
      await AppLog.flush();
      final failure = AppLog.recent.lastWhere(
        (record) =>
            record.event == 'player.command.failed' &&
            record.data?['operation'] == 'seek',
      );
      expect(failure.data?['animeId'], 1);
    });

    test(
      'an unsolicited playing event before a load does not confirm playback',
      () async {
        backend.playingController.add(true);
        await Future<void>.delayed(Duration.zero);
        expect(notifier.state.isPlaying, isFalse);
        expect(notifier.state.isPlaybackConfirmed, isFalse);
      },
    );

    test(
      'stale events after a timed-out open do not overwrite the next media',
      () async {
        final controller = PlayerNotifier(
          repo,
          prefs,
          engine: backend,
          discordService: fakes.Presence(),
          openTimeout: const Duration(milliseconds: 30),
        );
        addTearDown(() {
          if (controller.mounted) controller.dispose();
        });
        final firstGate = Completer<void>();
        backend.openGate = firstGate;
        await controller.loadVideo(1, one);
        expect(controller.state.errorCode, 'load');
        expect(controller.state.isLoading, isFalse);

        final secondGate = Completer<void>();
        backend.openGate = secondGate;
        final second = controller.loadVideo(2, two);
        for (var i = 0; i < 50; i++) {
          if (backend.opened.contains(two)) break;
          await Future<void>.delayed(Duration.zero);
        }
        expect(controller.state.animeId, 2);
        expect(controller.state.videoPath, two);

        firstGate.complete();
        backend.playingController.add(true);
        backend.durationController.add(const Duration(seconds: 99));
        backend.tracksController.add(
          const PlaybackTracks(
            audio: [PlaybackAudioTrack('9', 'Old', 'eng')],
            subtitle: [PlaybackSubtitleTrack('8', 'Old', 'eng')],
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.isPlaying, isFalse);
        expect(controller.state.duration, Duration.zero);
        expect(controller.state.audioTracks, isEmpty);

        secondGate.complete();
        await second;
        expect(controller.state.animeId, 2);
        expect(controller.state.videoPath, two);
        expect(controller.state.duration, const Duration(seconds: 100));
        expect(controller.state.audioTracks, isEmpty);
        expect(controller.state.errorCode, isNull);
      },
    );
  });

  group('Playback screen recovery', () {
    testWidgets(
      'output creation failure is recoverable from the status overlay',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        const outputPath = 'content://audit/output.mp4';
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          const MethodChannel('hialyth/android_documents'),
          (call) async => true,
        );
        addTearDown(
          () => messenger.setMockMethodCallHandler(
            const MethodChannel('hialyth/android_documents'),
            null,
          ),
        );
        backend.failCreateOutput = true;
        final controller = PlayerNotifier(
          repo,
          prefs,
          engine: backend,
          discordService: fakes.Presence(),
        );
        addTearDown(() {
          if (controller.mounted) controller.dispose();
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              playerProvider.overrideWith(() => controller),
              sharedPrefsProvider.overrideWithValue(prefs),
            ],
            child: MaterialApp(
              theme: AppTheme.dark(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const PlayerScreen(animeId: 1, videoPath: outputPath),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        expect(find.byType(PlayerStatusOverlay), findsOneWidget);
        expect(find.text('Back'), findsOneWidget);
        expect(find.text('Try again'), findsOneWidget);
        expect(backend.opened, isEmpty);

        backend.failCreateOutput = false;
        await tester.tap(find.widgetWithText(FilledButton, 'Try again'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(backend.opened, [outputPath]);
        expect(find.byType(PlayerStatusOverlay), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}
