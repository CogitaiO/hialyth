import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/aniskip_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as fakes;

class _SkipService extends Fake implements AniSkipService {
  final calls = <(int, int)>[];
  List<SkipInterval> intervals = const [];
  Completer<void>? gate;

  @override
  Future<SkipLookup> getSkipTimes(int malId, int episodeNumber) async {
    calls.add((malId, episodeNumber));
    if (gate != null) await gate!.future;
    return SkipLookup(intervals);
  }
}

class _SkipRepository extends fakes.Repository {
  final cached = <String, List<SkipIntervalDb>>{};

  @override
  Future<bool> cacheSkipData(
    int id,
    EpisodeSkipData data, {
    required int expectedMalId,
    bool Function()? isCurrent,
  }) async {
    if (records[id]?.shikimoriId != expectedMalId) return false;
    cached[data.episodePath ?? ''] = data.intervals;
    return true;
  }
}

void main() {
  test(
    'skip lookup only runs for a single confirmed regular episode',
    () async {
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('hialyth-skip-names-');
      addTearDown(() => dir.delete(recursive: true));
      final paths = [
        for (final name in [
          'Mob Psycho 100',
          'Orbit - 01-02',
          'Orbit SP03',
          'Orbit S01E04 S02E04',
          'Orbit Ep 05 Ep 06',
          'Mob Psycho 100 - 07',
        ])
          (await File('${dir.path}/$name.mkv').create()).path,
      ];
      final repo = _SkipRepository()
        ..records[1] = (Anime()
          ..id = 1
          ..title = 'Orbit'
          ..shikimoriId = 42
          ..episodePaths = paths);
      final service = _SkipService();
      final notifier = PlayerNotifier(
        repo,
        prefs,
        engine: fakes.Backend(),
        discordService: fakes.Presence(),
        aniSkipService: service,
      );
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });
      for (final path in paths) {
        await notifier.loadVideo(1, path);
        expect(notifier.state.isPlaying, isTrue);
      }
      expect(service.calls, [(42, 7)]);
      expect(repo.cached, isEmpty);
    },
  );

  test(
    'skip metadata uses the injected service and repository cache',
    () async {
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp(
        'hialyth-session-skip-',
      );
      addTearDown(() => dir.delete(recursive: true));
      final path = (await File('${dir.path}/Show - 01.mkv').create()).path;
      final repo = _SkipRepository()
        ..records[1] = (Anime()
          ..id = 1
          ..title = 'Show'
          ..shikimoriId = 42
          ..episodePaths = [path]);
      final skipService = _SkipService()
        ..intervals = [SkipInterval(type: 'op', startTime: 10, endTime: 90)];
      final notifier = PlayerNotifier(
        repo,
        prefs,
        engine: fakes.Backend(),
        discordService: fakes.Presence(),
        aniSkipService: skipService,
      );
      addTearDown(() {
        if (notifier.mounted) notifier.dispose();
      });

      await notifier.loadVideo(1, path);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(skipService.calls, [(42, 1)]);
      expect(notifier.state.skipIntervals, hasLength(1));
      expect(notifier.state.skipIntervals.single.type, 'op');
      expect(repo.cached[path], hasLength(1));

      final delayedPath = (await File(
        '${dir.path}/Show - 02.mkv',
      ).create()).path;
      repo.records[1]!.episodePaths = [path, delayedPath];
      skipService.gate = Completer<void>();
      await notifier.loadVideo(1, delayedPath);
      expect(notifier.state.isPlaying, isTrue);
      expect(skipService.calls.last, (42, 2));
      notifier.cancelPendingLoad();
      skipService.gate!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(repo.cached.containsKey(delayedPath), isFalse);
    },
  );
}
