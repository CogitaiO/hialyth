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

  @override
  Future<List<SkipInterval>> getSkipTimes(int malId, int episodeNumber) async {
    calls.add((malId, episodeNumber));
    return intervals;
  }
}

class _SkipRepository extends fakes.Repository {
  final cached = <String, List<SkipIntervalDb>>{};

  @override
  Future<bool> cacheSkipData(
    int id,
    EpisodeSkipData data, {
    required int expectedMalId,
  }) async {
    if (records[id]?.shikimoriId != expectedMalId) return false;
    cached[data.episodePath ?? ''] = data.intervals;
    return true;
  }
}

void main() {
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
    },
  );
}
