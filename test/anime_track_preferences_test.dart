import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nekaido_pre/providers/player/anime_track_preferences.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';

void main() {
  late AnimeTrackPreferences preferences;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = AnimeTrackPreferences(await SharedPreferences.getInstance());
  });

  test('choice survives recreation and reordered episode track IDs', () async {
    await preferences.save(
      1,
      'audio',
      id: '2',
      title: 'Studio dub',
      language: 'rus',
      index: 3,
    );
    preferences = AnimeTrackPreferences(await SharedPreferences.getInstance());
    expect(
      preferences.match(1, 'audio', [
        (id: '1', title: 'Studio dub', language: 'rus'),
        (id: '2', title: 'Original', language: 'jpn'),
      ]),
      0,
    );
    expect(
      preferences.match(2, 'audio', [
        (id: '1', title: 'Studio dub', language: 'rus'),
      ]),
      isNull,
    );
    expect(
      preferences.match(1, 'subtitle', [
        (id: '1', title: 'Studio dub', language: 'rus'),
      ]),
      isNull,
    );
  });

  test('off and auto persist without choosing a real track', () async {
    for (final id in ['no', 'auto']) {
      await preferences.save(
        1,
        'subtitle',
        id: id,
        title: null,
        language: null,
        index: 0,
      );
      expect(
        preferences.match(1, 'subtitle', [
          (id: '1', title: 'English', language: 'eng'),
          (id: id, title: null, language: null),
        ]),
        1,
      );
    }
  });

  test('missing track keeps preference for later external discovery', () async {
    await preferences.save(
      1,
      'subtitle',
      id: '3',
      title: 'Show 01.ass',
      language: 'eng',
      index: 2,
    );
    expect(
      preferences.match(1, 'subtitle', [
        (id: '3', title: 'Another studio', language: 'eng'),
      ]),
      isNull,
    );
    expect(
      preferences.match(1, 'subtitle', [
        (id: '5', title: 'Show 02.ass', language: 'eng'),
      ]),
      0,
    );
  });

  test('malformed persisted preference does not interrupt playback', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('anime_1_audio', 'broken');
    expect(preferences.match(1, 'audio', []), isNull);
  });

  test(
    'external m4a filename survives a change of episode and track ID',
    () async {
      const first = PlaybackAudioTrack(
        '3',
        'Show 01.m4a',
        null,
        source: PlaybackTrackSource.attached,
      );
      const second = PlaybackAudioTrack(
        '6',
        'Show 02.m4a',
        null,
        source: PlaybackTrackSource.attached,
      );
      await preferences.saveTrack(1, first, 0);
      expect(preferences.matchTracks(1, 'audio', [second]), 0);
    },
  );

  test('URI and inline IDs stay out of per-title preferences', () async {
    final prefs = await SharedPreferences.getInstance();
    for (final source in [PlaybackTrackSource.uri, PlaybackTrackSource.data]) {
      final selected = PlaybackSubtitleTrack(
        'private-track-payload',
        'Full',
        'rus',
        source: source,
      );
      await preferences.saveTrack(1, selected, 0);
      expect(prefs.getString('anime_1_subtitle'), isNot(contains(selected.id)));
      expect(
        preferences.matchTracks(1, 'subtitle', [
          PlaybackSubtitleTrack('new', 'Полные', 'ru', source: source),
        ]),
        0,
      );
    }
  });

  test(
    'studio, coverage, flags and source survive ID and title changes',
    () async {
      const attached = PlaybackTrackSource.attached;
      const selected = PlaybackSubtitleTrack(
        '2',
        'Studio A Full SDH',
        'rus',
        source: attached,
      );
      await preferences.saveTrack(1, selected, 0);
      final restart = AnimeTrackPreferences(
        await SharedPreferences.getInstance(),
      );
      const others = [
        PlaybackSubtitleTrack('2', 'Studio B Full SDH', 'ru', source: attached),
        PlaybackSubtitleTrack('3', 'Studio A Full SDH', 'ru'),
        PlaybackSubtitleTrack(
          '4',
          'Studio A Signs SDH',
          'ru',
          source: attached,
        ),
        PlaybackSubtitleTrack('5', 'Studio A Full', 'ru', source: attached),
        PlaybackSubtitleTrack('6', 'Studio A Full SDH', 'en', source: attached),
      ];
      expect(restart.matchTracks(1, 'subtitle', others), isNull);
      const wanted = PlaybackSubtitleTrack(
        '9',
        'Студия A · Полные · SDH',
        'ru',
        source: attached,
      );
      expect(
        restart.matchTracks(1, 'subtitle', [...others, wanted]),
        others.length,
      );
      expect(restart.matchTracks(1, 'subtitle', [wanted, ...others]), 0);
    },
  );

  test(
    'folder evidence distinguishes voiceover roles hidden by the same title',
    () async {
      PlaybackAudioTrack voice(String id, String role) => PlaybackAudioTrack(
        id,
        'Studio A',
        'ru',
        source: PlaybackTrackSource.attached,
        label: TrackLabelParser.parse(
          TrackLabelInput(
            kind: TrackKind.audio,
            folderSegments: ['RUS Sound', 'Studio A', role],
            externalBasename: 'Orbit 01.mka',
          ),
        ),
      );
      await preferences.saveTrack(1, voice('3', 'MVO'), 0);
      expect(
        preferences.matchTracks(1, 'audio', [
          voice('3', 'DVO'),
          voice('9', 'MVO'),
        ]),
        1,
      );
      expect(
        preferences.matchTracks(1, 'audio', [
          voice('3', 'MVO'),
          voice('9', 'MVO'),
        ]),
        isNull,
      );
      final raw = (await SharedPreferences.getInstance()).getString(
        'anime_1_audio',
      );
      expect(raw, isNot(contains('Orbit')));
      expect(raw, isNot(contains('RUS Sound')));
    },
  );

  test(
    'legacy language aliases and stable slots are read without a rewrite',
    () async {
      final prefs = await SharedPreferences.getInstance();
      const raw = '{"id":"5","index":1,"title":"Studio A","language":"rus"}';
      await prefs.setString('anime_1_audio', raw);
      expect(
        preferences.matchTracks(1, 'audio', const [
          PlaybackAudioTrack('1', 'Studio A', 'ru'),
          PlaybackAudioTrack('2', 'Studio A', 'ru'),
        ]),
        1,
      );
      expect(prefs.getString('anime_1_audio'), raw);
      await prefs.setString('anime_1_audio', '{"id":"5","index":0}');
      expect(
        preferences.matchTracks(1, 'audio', const [
          PlaybackAudioTrack('5', null, null),
        ]),
        0,
      );
      expect(
        preferences.matchTracks(1, 'audio', const [
          PlaybackAudioTrack('8', null, null),
        ]),
        isNull,
      );
    },
  );
}
