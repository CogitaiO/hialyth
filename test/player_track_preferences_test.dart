import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/player_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'player_loading_test.dart' as fakes;

class _Backend extends fakes.Backend {
  final events = StreamController<PlaybackTracks>.broadcast(sync: true);
  final selections = StreamController<PlaybackTrackSelection>.broadcast(
    sync: true,
  );
  final audio = <PlaybackAudioTrack>[];
  final subtitlesSelected = <PlaybackSubtitleTrack>[];
  final _gates = <String, Completer<void>>{};
  final _failures = <String, Object>{};
  PlaybackTracks available = const PlaybackTracks();
  @override
  Stream<PlaybackTracks> get tracksStream => events.stream;
  @override
  Stream<PlaybackTrackSelection> get trackStream => selections.stream;

  void _release(String k, String id, [Object? error]) {
    if (error != null) _failures['$k:$id'] = error;
    _gates.remove('$k:$id')?.complete();
  }

  Future<void> _select<T>(String k, String id, T track, List<T> out) async {
    final gate = _gates['$k:$id'];
    if (gate != null) await gate.future;
    if (_failures.remove('$k:$id') case final failure?) throw failure;
    out.add(track);
  }

  void blockAudio(String id) => _gates['a:$id'] = Completer<void>();
  void blockSubtitle(String id) => _gates['s:$id'] = Completer<void>();
  void releaseAudio(String id, [Object? error]) => _release('a', id, error);
  void releaseSubtitle(String id, [Object? error]) => _release('s', id, error);
  @override
  Future<void> setAudioTrack(PlaybackAudioTrack track) =>
      _select('a', track.id, track, audio);
  @override
  Future<void> setSubtitleTrack(PlaybackSubtitleTrack track) =>
      _select('s', track.id, track, subtitlesSelected);
  @override
  Future<void> dispose() async {
    await events.close();
    await selections.close();
    await super.dispose();
  }
}

const _attached = PlaybackTrackSource.attached;
const _autoA = PlaybackAudioTrack.auto();
const _noA = PlaybackAudioTrack.no();
const _autoS = PlaybackSubtitleTrack.auto();
const _noS = PlaybackSubtitleTrack.no();
String? _savedId(SharedPreferences prefs, int id, String kind) {
  final raw = prefs.getString('anime_${id}_$kind');
  final decoded = raw == null ? null : jsonDecode(raw);
  return decoded is Map<String, dynamic> ? decoded['id'] as String? : null;
}

PlaybackTracks _tracks({
  List<PlaybackAudioTrack> a = const [],
  List<PlaybackSubtitleTrack> s = const [],
}) =>
    PlaybackTracks(audio: [_autoA, _noA, ...a], subtitle: [_autoS, _noS, ...s]);
PlaybackTracks _mix(PlaybackAudioTrack a, PlaybackSubtitleTrack s, bool f) =>
    PlaybackTracks(
      audio: [a, if (f) _noA else _autoA, if (f) _autoA else _noA],
      subtitle: [s, if (!f) _noS else _autoS, if (!f) _autoS else _noS],
    );
PlayerNotifier _player(fakes.Repository r, SharedPreferences p, _Backend e) =>
    PlayerNotifier(r, p, engine: e, discordService: fakes.Presence());
void main() {
  test(
    'manual choices restore on next episode and restart, not another anime',
    () async {
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      final prefs = await SharedPreferences.getInstance();
      final dir = await Directory.systemTemp.createTemp('hialyth-track-test-');
      addTearDown(() => dir.delete(recursive: true));
      final first = (await File('${dir.path}/01.mkv').create()).path;
      final next = (await File('${dir.path}/02.mkv').create()).path;
      final repo = fakes.Repository();
      repo.records[1] = Anime()
        ..id = 1
        ..title = 'First'
        ..episodePaths = [first, next];
      repo.records[2] = Anime()
        ..id = 2
        ..title = 'Second'
        ..episodePaths = [first];
      final backend = _Backend();
      const dub = PlaybackAudioTrack('2', 'Studio', 'rus');
      backend.available = PlaybackTracks(
        audio: [const PlaybackAudioTrack.auto(), dub],
        subtitle: [const PlaybackSubtitleTrack.no()],
      );
      var notifier = PlayerNotifier(
        repo,
        prefs,
        engine: backend,
        discordService: fakes.Presence(),
      );
      await notifier.loadVideo(1, first);
      backend.events.add(backend.available);
      await Future<void>.delayed(Duration.zero);
      notifier.setAudioTrack(dub);
      notifier.setSubtitleTrack(const PlaybackSubtitleTrack.no());
      await Future<void>.delayed(Duration.zero);
      backend.audio.clear();
      backend.subtitlesSelected.clear();
      const reorderedDub = PlaybackAudioTrack('7', 'Studio', 'rus');
      backend.available = PlaybackTracks(
        audio: [const PlaybackAudioTrack.auto(), reorderedDub],
        subtitle: [const PlaybackSubtitleTrack.no()],
      );
      await notifier.loadVideo(1, next);
      backend.events.add(backend.available);
      await Future<void>.delayed(Duration.zero);
      expect(backend.audio, [reorderedDub]);
      expect(backend.subtitlesSelected.single.id, 'no');
      backend.audio.clear();
      backend.subtitlesSelected.clear();
      await notifier.loadVideo(2, first);
      backend.events.add(backend.available);
      await Future<void>.delayed(Duration.zero);
      expect(backend.audio, isEmpty);
      expect(backend.subtitlesSelected, isEmpty);
      notifier.dispose();
      await Future<void>.delayed(Duration.zero);

      final restarted = _Backend();
      notifier = PlayerNotifier(
        repo,
        prefs,
        engine: restarted,
        discordService: fakes.Presence(),
      );
      await notifier.loadVideo(1, next);
      // Track lists can arrive after open, especially for external media.
      restarted.events.add(backend.available);
      await Future<void>.delayed(Duration.zero);
      expect(restarted.audio, [reorderedDub]);
      expect(restarted.subtitlesSelected.single.id, 'no');
      notifier.dispose();
      await Future<void>.delayed(Duration.zero);
    },
  );

  test('restores explicit auto audio choice across restart without bleeding across episodes', () async {
    SharedPreferences.setMockInitialValues({'pref_discord': false});
    final prefs = await SharedPreferences.getInstance();
    final dir = await Directory.systemTemp.createTemp('hialyth-track-auto-');
    addTearDown(() => dir.delete(recursive: true));
    final first = (await File('${dir.path}/01.mkv').create()).path;
    final repo = fakes.Repository()
      ..records[1] = (Anime()
        ..id = 1
        ..title = 'First'
        ..episodePaths = [first]);
    final backend = _Backend();
    const dub = PlaybackAudioTrack('2', 'Studio', 'rus');
    backend.available = PlaybackTracks(
      audio: [const PlaybackAudioTrack.auto(), dub],
    );

    var notifier = PlayerNotifier(
      repo,
      prefs,
      engine: backend,
      discordService: fakes.Presence(),
    );
    await notifier.loadVideo(1, first);
    notifier.setAudioTrack(const PlaybackAudioTrack.auto());
    await Future<void>.delayed(Duration.zero);
    notifier.dispose();
    await Future<void>.delayed(Duration.zero);

    final restarted = _Backend();
    restarted.available = PlaybackTracks(
      audio: [dub, const PlaybackAudioTrack.auto()],
    );
    notifier = PlayerNotifier(
      repo,
      prefs,
      engine: restarted,
      discordService: fakes.Presence(),
    );
    await notifier.loadVideo(1, first);
    restarted.events.add(restarted.available);
    await Future<void>.delayed(Duration.zero);
    expect(restarted.audio.single.id, 'auto');
    notifier.dispose();
    await Future<void>.delayed(Duration.zero);
  });

  group('track preference race regressions', () {
    late SharedPreferences prefs;
    late Directory dir;
    late String first, second;
    late fakes.Repository repo;
    late _Backend backend;
    late PlayerNotifier notifier;
    setUp(() async {
      SharedPreferences.setMockInitialValues({'pref_discord': false});
      prefs = await SharedPreferences.getInstance();
      dir = await Directory.systemTemp.createTemp('hialyth-track-reg-');
      first = (await File('${dir.path}/01.mkv').create()).path;
      second = (await File('${dir.path}/02.mkv').create()).path;
      repo = fakes.Repository()
        ..records[1] = (Anime()
          ..id = 1
          ..title = 'First'
          ..episodePaths = [first, second]);
      backend = _Backend();
      notifier = _player(repo, prefs, backend);
    });
    tearDown(() async {
      if (notifier.mounted) notifier.dispose();
      await pumpEventQueue();
      await dir.delete(recursive: true);
    });
    Future<void> load([String? path]) async {
      await notifier.loadVideo(1, path ?? first);
      expect(notifier.state.errorCode, isNull);
    }

    Future<void> emit(PlaybackTracks t) {
      backend.events.add(t);
      return pumpEventQueue();
    }

    Future<void> open({
      List<PlaybackAudioTrack> audio = const [],
      List<PlaybackSubtitleTrack> subtitle = const [],
    }) async {
      await load();
      await emit(_tracks(a: audio, s: subtitle));
    }

    void restart() {
      notifier.dispose();
      backend = _Backend();
      notifier = _player(repo, prefs, backend);
    }

    String? persisted(String kind) => _savedId(prefs, 1, kind);
    test(
      'out-of-order manual completions in one event keep the latest choice',
      () async {
        const first = PlaybackAudioTrack('1', 'Original', 'ja');
        const last = PlaybackAudioTrack('2', 'Dub', 'ru');
        await open(audio: [first, last]);
        backend.blockAudio(first.id);
        backend.blockAudio(last.id);
        notifier.setAudioTrack(first);
        notifier.setAudioTrack(last);
        backend.releaseAudio(last.id);
        backend.releaseAudio(first.id);
        await pumpEventQueue();
        expect(persisted('audio'), last.id);
        expect(backend.audio.last, last);
      },
    );
    for (final failFirst in [true, false]) {
      test(
        'earlier manual choice survives newer failure (failure first: $failFirst)',
        () async {
          const earlier = PlaybackAudioTrack('1', 'Original', 'ja');
          const broken = PlaybackAudioTrack('2', 'Dub', 'ru');
          await open(audio: [earlier, broken]);
          backend.blockAudio(earlier.id);
          backend.blockAudio(broken.id);
          notifier.setAudioTrack(earlier);
          notifier.setAudioTrack(broken);
          void fail() => backend.releaseAudio(broken.id, StateError('failed'));
          if (failFirst) {
            fail();
          } else {
            backend.releaseAudio(earlier.id);
          }
          await pumpEventQueue();
          expect(persisted('audio'), isNull);
          if (failFirst) {
            backend.releaseAudio(earlier.id);
          } else {
            fail();
          }
          await pumpEventQueue();
          expect(persisted('audio'), earlier.id);
          await emit(_tracks(a: [earlier, broken]));
          expect(backend.audio, [earlier]);
        },
      );
    }
    test('a settings change supersedes a pending automatic command', () async {
      const original = PlaybackAudioTrack('1', 'Original', 'ja');
      const dub = PlaybackAudioTrack('2', 'Dub', 'ru');
      await open(audio: [original, dub]);
      backend.selections.add(const PlaybackTrackSelection(audio: original));
      backend.blockAudio(dub.id);
      void prefer(String language) => notifier.applyPreferences(
        audioLanguage: language,
        subtitleLanguage: 'eng',
        discordEnabled: false,
      );
      prefer('rus');
      await pumpEventQueue();
      prefer('jpn');
      await pumpEventQueue();
      backend.releaseAudio(dub.id);
      await pumpEventQueue();
      expect(backend.audio, contains(dub));
      expect(backend.audio.last, original);
      expect(persisted('audio'), isNull);
    });
    test(
      'Auto follows actual audio for coverage and manual Off locks subtitles',
      () async {
        const original = PlaybackAudioTrack('1', 'Original', 'ja');
        const dub = PlaybackAudioTrack('2', 'Dub', 'ru');
        const full = PlaybackSubtitleTrack('1', 'Full', 'ru');
        const signs = PlaybackSubtitleTrack('2', 'Signs', 'ru');
        await prefs.setString('pref_alang', 'rus,jpn');
        restart();
        await open(audio: [original, dub], subtitle: [full, signs]);
        notifier.setAudioTrack(_autoA);
        await pumpEventQueue();
        backend.selections.add(const PlaybackTrackSelection(audio: original));
        await pumpEventQueue();
        expect(backend.subtitlesSelected.last, full);
        backend.selections.add(
          const PlaybackTrackSelection(audio: dub, subtitle: full),
        );
        await pumpEventQueue();
        expect(backend.subtitlesSelected.last, signs);
        expect(persisted('audio'), 'auto');
        expect(persisted('subtitle'), isNull);
        notifier.setSubtitleTrack(_noS);
        await pumpEventQueue();
        backend.selections.add(
          const PlaybackTrackSelection(audio: original, subtitle: _noS),
        );
        await pumpEventQueue();
        expect(backend.subtitlesSelected.last, _noS);
        expect(persisted('subtitle'), 'no');
      },
    );
    test('newer audio choice wins over older delayed completion', () async {
      const older = PlaybackAudioTrack('2', 'Studio A', 'rus');
      const newer = PlaybackAudioTrack('3', 'Studio B', 'eng');
      await open(audio: [older, newer]);
      backend.blockAudio(older.id);
      notifier.setAudioTrack(older);
      notifier.setAudioTrack(newer);
      await pumpEventQueue();
      expect(persisted('audio'), newer.id);
      backend.releaseAudio(older.id);
      await pumpEventQueue();
      expect(persisted('audio'), newer.id);
      expect(backend.audio.last, newer);
    });
    test('stale failed choice keeps newer manual choice', () async {
      const older = PlaybackSubtitleTrack('2', 'Old Studio', 'rus');
      const newer = PlaybackSubtitleTrack('3', 'New Studio', 'eng');
      await open(subtitle: [older, newer]);
      backend.blockSubtitle(older.id);
      notifier.setSubtitleTrack(older);
      notifier.setSubtitleTrack(newer);
      await pumpEventQueue();
      expect(persisted('subtitle'), newer.id);
      expect(backend.subtitlesSelected, [newer]);
      backend.releaseSubtitle(older.id, StateError('stale apply failed'));
      await pumpEventQueue();
      expect(persisted('subtitle'), newer.id);
      expect(backend.subtitlesSelected, [newer]);
      await emit(_tracks(s: [older, newer]));
      expect(backend.subtitlesSelected, [newer]);
    });
    test('delayed track cannot overwrite newer explicit Off/Auto', () async {
      const oldAudio = PlaybackAudioTrack('2', 'Old Audio', 'rus');
      const oldSub = PlaybackSubtitleTrack('2', 'Old Subtitle', 'rus');
      await open(audio: [oldAudio], subtitle: [oldSub]);
      backend.blockAudio(oldAudio.id);
      notifier.setAudioTrack(oldAudio);
      notifier.setAudioTrack(_autoA);
      await pumpEventQueue();
      expect(persisted('audio'), 'auto');
      backend.releaseAudio(oldAudio.id);
      await pumpEventQueue();
      expect(persisted('audio'), 'auto');
      expect(backend.audio.last, _autoA);
      backend.blockSubtitle(oldSub.id);
      notifier.setSubtitleTrack(oldSub);
      notifier.setSubtitleTrack(_noS);
      await pumpEventQueue();
      expect(persisted('subtitle'), 'no');
      backend.releaseSubtitle(oldSub.id);
      await pumpEventQueue();
      expect(persisted('subtitle'), 'no');
      expect(backend.subtitlesSelected.last, _noS);
    });
    test('switching episode discards a pending manual track choice', () async {
      const dub = PlaybackAudioTrack('2', 'Studio', 'rus');
      await open(audio: [dub]);
      backend.blockAudio(dub.id);
      notifier.setAudioTrack(dub);
      await load(second);
      backend.releaseAudio(dub.id);
      await pumpEventQueue();
      expect(persisted('audio'), isNull);
    });
    test('cancelling pending load discards pending manual choice', () async {
      const dub = PlaybackAudioTrack('2', 'Studio', 'rus');
      await open(audio: [dub]);
      backend.blockAudio(dub.id);
      notifier.setAudioTrack(dub);
      notifier.cancelPendingLoad();
      backend.releaseAudio(dub.id);
      await pumpEventQueue();
      expect(persisted('audio'), isNull);
    });
    test('missing saved external choices restore late despite embedded studio collision', () async {
      const ea = PlaybackAudioTrack('1', 'S', 'ru');
      const es = PlaybackSubtitleTrack('1', 'S', 'ru');
      const xa = PlaybackAudioTrack('5', 'S', 'ru', source: _attached);
      const xs = PlaybackSubtitleTrack('5', 'S', 'ru', source: _attached);
      await open(audio: [ea, xa], subtitle: [es, xs]);
      notifier.setAudioTrack(xa);
      notifier.setSubtitleTrack(xs);
      await pumpEventQueue();
      expect(persisted('audio'), xa.id);
      expect(persisted('subtitle'), xs.id);
      restart();
      await load(second);
      await emit(_tracks(a: [ea], s: [es]));
      expect(backend.audio, isEmpty);
      expect(backend.subtitlesSelected, isEmpty);
      const la = PlaybackAudioTrack('9', 'S', 'ru', source: _attached);
      const ls = PlaybackSubtitleTrack('9', 'S', 'ru', source: _attached);
      await emit(_tracks(a: [ea, la], s: [es, ls]));
      expect(backend.audio, [la]);
      expect(backend.subtitlesSelected, [ls]);
      await emit(_tracks(a: [ea], s: [es]));
      await emit(_tracks(a: [ea, la], s: [es, ls]));
      expect(backend.audio, [la, la]);
      expect(backend.subtitlesSelected, [ls, ls]);
      expect(persisted('audio'), xa.id);
      expect(persisted('subtitle'), xs.id);
    });
    test('a temporary language fallback yields to a late saved track without a write', () async {
      const saved = PlaybackAudioTrack(
        '2',
        'Studio B',
        'ru',
        source: _attached,
      );
      const fallback = PlaybackAudioTrack('1', 'Original', 'jpn');
      await open(audio: [saved, fallback]);
      notifier.setAudioTrack(saved);
      await pumpEventQueue();
      final before = prefs.getString('anime_1_audio');
      await prefs.setString('pref_alang', 'jpn');
      restart();
      await load(second);
      await emit(_tracks(a: [fallback]));
      expect(backend.audio, [fallback]);
      const late = PlaybackAudioTrack(
        '8',
        'Studio B',
        'rus',
        source: _attached,
      );
      await emit(_tracks(a: [fallback, late]));
      expect(backend.audio, [fallback, late]);
      expect(prefs.getString('anime_1_audio'), before);
    });

    test('a delayed automatic command cannot undo a manual choice', () async {
      const original = PlaybackAudioTrack('1', 'Original', 'ja');
      const manual = PlaybackAudioTrack(
        '3',
        'Studio B',
        'ru',
        source: _attached,
      );
      await prefs.setString('pref_alang', 'jpn');
      restart();
      backend.blockAudio(original.id);
      await open(audio: [original, manual]);
      notifier.setAudioTrack(manual);
      await pumpEventQueue();
      backend.releaseAudio(original.id);
      await pumpEventQueue();
      expect(backend.audio.last, manual);
      expect(persisted('audio'), manual.id);
    });

    test('late tracks do not restore saved choice over a newer pending manual choice', () async {
      const older = PlaybackAudioTrack('2', 'Old Studio', 'rus');
      const newer = PlaybackAudioTrack('3', 'New Studio', 'eng');
      await open(audio: [older, newer]);
      notifier.setAudioTrack(older);
      await pumpEventQueue();
      expect(persisted('audio'), older.id);
      backend.audio.clear();
      backend.blockAudio(newer.id);
      notifier.setAudioTrack(newer);
      await emit(_tracks(a: [newer, older]));
      expect(backend.audio, isEmpty);
      backend.releaseAudio(newer.id);
      await pumpEventQueue();
      expect(backend.audio, [newer]);
      expect(persisted('audio'), newer.id);
      backend.audio.clear();
      await emit(_tracks(a: [older, newer]));
      expect(backend.audio, isEmpty);
      expect(persisted('audio'), newer.id);
    });
    test('explicit Off/Auto survive late tracks and restart', () async {
      const ra = PlaybackAudioTrack('2', 'Studio A', 'rus');
      const rs = PlaybackSubtitleTrack('2', 'Studio S', 'rus');
      await open(audio: [ra], subtitle: [rs]);
      notifier.setAudioTrack(ra);
      notifier.setSubtitleTrack(rs);
      await pumpEventQueue();
      expect(persisted('audio'), ra.id);
      expect(persisted('subtitle'), rs.id);
      notifier.setAudioTrack(_noA);
      notifier.setSubtitleTrack(_autoS);
      await pumpEventQueue();
      expect(persisted('audio'), 'no');
      expect(persisted('subtitle'), 'auto');
      backend.audio.clear();
      backend.subtitlesSelected.clear();
      await emit(_mix(ra, rs, true));
      expect(backend.audio, isEmpty);
      expect(backend.subtitlesSelected, isEmpty);
      restart();
      await load();
      await emit(_mix(ra, rs, false));
      expect(backend.audio.single.id, 'no');
      expect(backend.subtitlesSelected.single.id, 'auto');
      expect(persisted('audio'), 'no');
      expect(persisted('subtitle'), 'auto');
    });
    test('failed manual choice preserves earlier saved choice and restores it on later list', () async {
      const saved = PlaybackAudioTrack('2', 'Saved Studio', 'rus');
      const failed = PlaybackAudioTrack('3', 'Broken Studio', 'eng');
      await open(audio: [saved, failed]);
      notifier.setAudioTrack(saved);
      await pumpEventQueue();
      expect(persisted('audio'), saved.id);
      backend.audio.clear();
      backend.blockAudio(failed.id);
      notifier.setAudioTrack(failed);
      backend.releaseAudio(failed.id, StateError('cannot apply'));
      await pumpEventQueue();
      expect(persisted('audio'), saved.id);
      await emit(_tracks(a: [saved, failed]));
      expect(backend.audio, [saved]);
      expect(persisted('audio'), saved.id);
    });
    test(
      'manual changes keep the latest before/after across kinds and engine lag',
      () async {
        const original = PlaybackAudioTrack('1', 'Original', 'ja');
        const dub = PlaybackAudioTrack('2', 'Dub', 'ru');
        const later = PlaybackAudioTrack('3', 'Later', 'ru');
        const full = PlaybackSubtitleTrack('1', 'Full', 'ru');
        const signs = PlaybackSubtitleTrack('2', 'Signs', 'ru');
        await open(audio: [original, dub, later], subtitle: [full, signs]);
        backend.selections.add(
          const PlaybackTrackSelection(audio: original, subtitle: full),
        );
        await pumpEventQueue();
        notifier.setAudioTrack(dub);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (before: original, after: dub));
        // The engine has not reported dub yet; the next change uses the last
        // successful manual selection as its prior.
        notifier.setAudioTrack(later);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (before: dub, after: later));
        notifier.setSubtitleTrack(signs);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (before: full, after: signs));
      },
    );
    test('unknown prior and same-track no-op create no example', () async {
      const original = PlaybackAudioTrack('1', 'Original', 'ja');
      const dub = PlaybackAudioTrack('2', 'Dub', 'ru');
      await load();
      notifier.setAudioTrack(original);
      await pumpEventQueue();
      expect(notifier.lastManualTrackChange, isNull);
      notifier.setAudioTrack(dub);
      await pumpEventQueue();
      expect(notifier.lastManualTrackChange, (before: original, after: dub));
      notifier.setAudioTrack(dub);
      await pumpEventQueue();
      expect(notifier.lastManualTrackChange, (before: original, after: dub));
    });
    test(
      'failed manual choice creates no example and keeps the last one',
      () async {
        const original = PlaybackAudioTrack('1', 'Original', 'ja');
        const dub = PlaybackAudioTrack('2', 'Dub', 'ru');
        const broken = PlaybackAudioTrack('3', 'Broken', 'eng');
        await open(audio: [original, dub, broken]);
        backend.selections.add(const PlaybackTrackSelection(audio: original));
        await pumpEventQueue();
        backend.blockAudio(broken.id);
        notifier.setAudioTrack(broken);
        backend.releaseAudio(broken.id, StateError('failed'));
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, isNull);
        notifier.setAudioTrack(dub);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (before: original, after: dub));
        backend.blockAudio(broken.id);
        notifier.setAudioTrack(broken);
        backend.releaseAudio(broken.id, StateError('failed again'));
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (before: original, after: dub));
      },
    );
    test('automatic and restored changes create no example', () async {
      const original = PlaybackAudioTrack('1', 'Original', 'ja');
      const saved = PlaybackAudioTrack('2', 'Saved', 'ru');
      const other = PlaybackAudioTrack('3', 'Other', 'eng');
      await open(audio: [original, saved, other]);
      backend.selections.add(const PlaybackTrackSelection(audio: original));
      await pumpEventQueue();
      expect(notifier.lastManualTrackChange, isNull);
      notifier.setAudioTrack(saved);
      await pumpEventQueue();
      expect(notifier.lastManualTrackChange, (before: original, after: saved));
      backend.selections.add(const PlaybackTrackSelection(audio: original));
      await pumpEventQueue();
      expect(notifier.lastManualTrackChange, (before: original, after: saved));
      restart();
      await load();
      await emit(_tracks(a: [original, saved, other]));
      expect(backend.audio.last, saved);
      expect(notifier.lastManualTrackChange, isNull);
      // A restored choice is still the known prior when the engine has not
      // reported it yet.
      notifier.setAudioTrack(other);
      await pumpEventQueue();
      expect(notifier.lastManualTrackChange, (before: saved, after: other));
    });
    test(
      'obsolete race completions cannot replace the latest manual change',
      () async {
        const original = PlaybackAudioTrack('1', 'Original', 'ja');
        const older = PlaybackAudioTrack('2', 'Old', 'ru');
        const newer = PlaybackAudioTrack('3', 'New', 'eng');
        await open(audio: [original, older, newer]);
        backend.selections.add(const PlaybackTrackSelection(audio: original));
        await pumpEventQueue();
        backend.blockAudio(older.id);
        backend.blockAudio(newer.id);
        notifier.setAudioTrack(older);
        notifier.setAudioTrack(newer);
        backend.releaseAudio(newer.id);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (
          before: original,
          after: newer,
        ));
        backend.releaseAudio(older.id);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (
          before: original,
          after: newer,
        ));
        expect(persisted('audio'), newer.id);
      },
    );
    test(
      'track change tracking clears across episodes, cancellation and dispose',
      () async {
        const original = PlaybackAudioTrack('1', 'Original', 'ja');
        const dub = PlaybackAudioTrack('2', 'Dub', 'ru');
        await open(audio: [original, dub]);
        backend.selections.add(const PlaybackTrackSelection(audio: original));
        await pumpEventQueue();
        notifier.setAudioTrack(dub);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (before: original, after: dub));
        await load(second);
        expect(notifier.lastManualTrackChange, isNull);
        await emit(_tracks(a: [original, dub]));
        backend.selections.add(const PlaybackTrackSelection(audio: original));
        await pumpEventQueue();
        notifier.setAudioTrack(dub);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (before: original, after: dub));
        notifier.cancelPendingLoad();
        expect(notifier.lastManualTrackChange, isNull);
        await load(second);
        await emit(_tracks(a: [original, dub]));
        backend.selections.add(const PlaybackTrackSelection(audio: original));
        await pumpEventQueue();
        notifier.setAudioTrack(dub);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, (before: original, after: dub));
        notifier.dispose();
        expect(notifier.lastManualTrackChange, isNull);
      },
    );
    test(
      'URI and data track changes are omitted from retained changes',
      () async {
        const original = PlaybackAudioTrack('1', 'Original', 'ja');
        const uri = PlaybackAudioTrack(
          '/tmp/private-track.mka',
          'Private',
          'ru',
          source: PlaybackTrackSource.uri,
        );
        const data = PlaybackSubtitleTrack(
          '1: inline subtitle payload',
          'Inline',
          'ru',
          source: PlaybackTrackSource.data,
        );
        await open(audio: [original, uri], subtitle: [data]);
        backend.selections.add(
          const PlaybackTrackSelection(audio: original, subtitle: _autoS),
        );
        await pumpEventQueue();
        notifier.setAudioTrack(uri);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, isNull);
        notifier.setSubtitleTrack(data);
        await pumpEventQueue();
        expect(notifier.lastManualTrackChange, isNull);
      },
    );
  });
}
