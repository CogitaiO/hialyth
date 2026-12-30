import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/track_selection_policy.dart';

void main() {
  const original = PlaybackAudioTrack('1', 'Original', 'jpn');
  const dub = PlaybackAudioTrack(
    '2',
    'Studio A Dub',
    'ru',
    source: PlaybackTrackSource.attached,
  );
  const full = PlaybackSubtitleTrack('1', 'Full', 'rus');
  const signs = PlaybackSubtitleTrack('2', 'Надписи', 'ru');
  const english = PlaybackSubtitleTrack('3', 'Full', 'en');

  PlaybackSubtitleTrack? subtitles(
    PlaybackAudioTrack audio, {
    List<PlaybackSubtitleTrack> tracks = const [signs, full],
    String? languages,
    String preferredAudio = 'rus,eng',
    PlaybackSubtitleTrack? current,
  }) => TrackSelectionPolicy.choose(
    tracks: tracks,
    current: current,
    audio: audio,
    explicit: languages != null,
    languages: languages ?? 'eng,rus',
    preferredAudioLanguages: preferredAudio,
  );

  test('full subtitles for original, signs for preferred dub only', () {
    expect(subtitles(original, current: signs), full);
    expect(subtitles(dub, current: full), signs);
    expect(subtitles(dub, preferredAudio: 'jpn,rus'), isNull);
    expect(subtitles(const PlaybackAudioTrack('1', 'Studio A', 'ru')), isNull);
    expect(subtitles(const PlaybackAudioTrack.auto()), isNull);
    expect(subtitles(dub, current: signs), isNull);
  });

  test('explicit language takes priority over subtitle coverage', () {
    expect(
      subtitles(dub, tracks: [signs, english], languages: 'en,ru'),
      english,
    );
    expect(
      subtitles(original, tracks: [english, full], languages: 'rus'),
      full,
    );
    expect(subtitles(dub, languages: 'fr'), isNull);
  });

  test('unresolved ties leave engine selection alone in either order', () {
    const other = PlaybackSubtitleTrack('4', 'Studio B Full', 'ru');
    expect(subtitles(original, tracks: [full, other]), isNull);
    expect(subtitles(original, tracks: [other, full]), isNull);
    const marked = PlaybackSubtitleTrack('5', 'Full', 'ru', isDefault: true);
    expect(subtitles(original, tracks: [full, marked]), marked);
  });

  test('specialized or conflicting metadata cannot win by language', () {
    for (final title in [
      'Commentary Full',
      'Forced',
      'Karaoke',
      'Full Signs',
      'English Full',
    ]) {
      final special = PlaybackSubtitleTrack('3', title, 'ru', isDefault: true);
      expect(
        subtitles(original, tracks: [special], languages: 'ru'),
        isNull,
        reason: title,
      );
    }
    for (final title in ['Commentary', 'Audio description', 'Dub Original']) {
      expect(
        TrackSelectionPolicy.choose(
          tracks: [PlaybackAudioTrack('3', title, 'ru'), original],
          current: original,
          languages: 'rus,jpn',
          explicit: true,
        ),
        isNull,
        reason: title,
      );
    }
  });

  test('uses the matcher label when engine text omits coverage', () {
    final label = TrackLabelParser.parse(
      TrackLabelInput(
        kind: TrackKind.subtitle,
        folderSegments: ['RUS Subs', 'Studio A', 'Надписи'],
        externalBasename: 'Orbit 01.ass',
      ),
    );
    final external = PlaybackSubtitleTrack(
      '7',
      'Studio A',
      null,
      source: PlaybackTrackSource.attached,
      label: label,
    );
    expect(subtitles(dub, tracks: [external, full]), external);
  });

  test(
    'built-in order keeps current audio but can start external-only audio',
    () {
      PlaybackAudioTrack? choose(
        List<PlaybackAudioTrack> tracks,
        PlaybackAudioTrack? current, {
        bool explicit = false,
      }) => TrackSelectionPolicy.choose(
        tracks: tracks,
        current: current,
        languages: 'ru,jpn',
        explicit: explicit,
      );
      expect(choose([original, dub], original), isNull);
      expect(choose([original, dub], original, explicit: true), dub);
      expect(choose([const PlaybackAudioTrack.auto(), dub], null), dub);
      expect(choose([const PlaybackAudioTrack.no()], null), isNull);
    },
  );
}
