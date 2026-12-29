import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/external_track_matcher.dart';
import 'package:nekaido_pre/data/services/release_media_index.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';

ReleaseMediaFile _file(String path) {
  final extension = path.split('.').last.toLowerCase();
  return ReleaseMediaFile(
    location: 'local:$path',
    relativePath: path,
    kind: switch (extension) {
      'mkv' || 'mp4' || 'avi' => ReleaseMediaKind.video,
      'ass' || 'srt' => ReleaseMediaKind.subtitle,
      'mka' || 'flac' || 'ac3' || 'm4a' => ReleaseMediaKind.audio,
      'ttf' => ReleaseMediaKind.font,
      _ => throw ArgumentError(path),
    },
  );
}

ExternalTrackMatcher _matcher(Iterable<String> paths) => ExternalTrackMatcher(
  ReleaseMediaIndex(rootPath: 'release', files: paths.map(_file)),
);

ExternalTrackMatches _match(
  String video,
  String track, [
  List<String> others = const [],
]) => _matcher([video, track, ...others]).match(_file(video));

void main() {
  group('automatic matches', () {
    for (final suffix in [
      'und.ass',
      'mul.ass',
      'bilingual.ass',
      '5.1.rus.mka',
      '10bit.rus.srt',
      'rus.deadbeef.ass',
      'Studio A.ass',
      'default.eng.srt',
    ]) {
      test('technical or studio suffix $suffix', () {
        final result = _match('Orbit S02E03.mkv', 'Orbit S02E03.$suffix');
        expect(result.matched.single.reason.code, 'trackSuffix');
      });
    }

    for (final (video, track) in [
      ('Orbit - 01-02.mkv', '01-02.srt'),
      ('Orbit S02E03v2.mkv', 'S02E03v2.ass'),
      ('Orbit - 03v2.mkv', '03v2.mka'),
      ('Orbit S02E03.mkv', 'S02.E03.ass'),
    ]) {
      test('unnamed episode $track', () {
        expect(
          _match(video, track).matched.single.reason.code,
          'directoryEpisode',
        );
      });
    }
    for (final (video, track) in [
      ('Orbit - 03.mkv', 'Orbit - 03.ass'),
      ('Orbit.S02E03.mp4', 'RUS Sound/Studio A/Orbit.S02E03.mka'),
      ('Orbit.avi', 'Orbit.srt'),
      ('Orbit (2023).mkv', 'ENG Subs/Orbit (2023).ass'),
      ('Orbit 3.mkv', 'Orbit 3.ac3'),
      ('Orbit - 01-02.mkv', 'Orbit - 01-02.srt'),
      ('Orbit OVA.mkv', 'Orbit OVA.ass'),
      ('星の海 - 01.mkv', '星の海 - 01.flac'),
    ]) {
      test('exact $track', () {
        expect(_match(video, track).matched.single.reason.code, 'exactStem');
      });
    }

    for (final track in [
      'Orbit - 03.rus.ass',
      'Orbit - 03.ru.forced.srt',
      'Orbit - 03.en-US.forced.srt',
      'Orbit - 03.pt_BR.ass',
      'Orbit - 03.[zh-Hant].ass',
      'Orbit - 03 [ENG] [SDH].ass',
      'Orbit - 03[rus][full].ass',
      'Orbit - 03.Надписи.ass',
      'Orbit - 03.Signs & Songs.srt',
      'Orbit - 03.English.Karaoke.ass',
      'Orbit - 03 [Studio A].ass',
      'Orbit - 03 RUS MVO.mka',
      'Orbit - 03.Original.flac',
      'Orbit - 03_DVO.m4a',
      'Orbit - 03.jpn.aac.mka',
      'Orbit - 03 - Commentary.ac3',
    ]) {
      test('recognized suffix $track', () {
        expect(
          _match('Orbit - 03.mkv', track).matched.single.reason.code,
          'trackSuffix',
        );
      });
    }

    for (final (video, track) in [
      ('[Group] Orbit - 03 [1080p].mkv', 'orbit.Ep.03.rus.ass'),
      ('Orbit S02E03.mkv', 'Orbit 2x03.srt'),
      ('Orbit S02E03.mkv', 'Orbit S2 - 03.ENG.ass'),
      ('Orbit S02E03.mkv', 'ORBIT.Ｓ０２Ｅ０３ [720p].ass'),
      ('Mob Psycho 100 - 03.mkv', 'mob_psycho_100_ep_3.rus.mka'),
      ('86 - 01.mkv', '86 Ep 1.ass'),
      ('Orbit - 01-02.mkv', 'Orbit Ep 01-02.ass'),
      ('Orbit OVA 01.mkv', 'orbit.ova01.srt'),
      ('[Group] Орбита - 03.mkv', 'ОРБИТА.Серия.3.рус.ass'),
      ('Orbit S02E03v2.mkv', 'orbit.2x03v2.mka'),
    ]) {
      test('normalized $track', () {
        expect(
          _match(video, track).matched.single.reason.code,
          'episodeIdentity',
        );
      });
    }

    for (final track in [
      '03.ass',
      '3.mka',
      'Subs/03.eng.srt',
      'RUS Subs/Studio A/03.ass',
      'RUS Sound/Studio B/03.mka',
      'ENG Subs/Ep 03.srt',
      'S02E03.rus.ass',
    ]) {
      test('unique directory $track', () {
        final matches = _match('Orbit S02E03.mkv', track, ['Orbit S02E04.mkv']);
        expect(matches.matched.single.reason.code, 'directoryEpisode');
      });
    }
  });

  test('only adjacent videos in the same directory corroborate a suffix', () {
    const video = 'Show 10.mkv';
    const files = ['Show - 10.ass', 'Show Ep 10.mka', '10.ass'];
    final matcher = _matcher([video, 'Show 11.mkv', 'Show 12.mkv', ...files]);
    expect(
      matcher.match(_file(video)).matched.map((m) => m.file.relativePath),
      unorderedEquals(files),
    );
    final unrelated = _matcher([
      video,
      'Elsewhere/Show 11.mkv',
      'Show 11.ass',
      ...files,
    ]);
    expect(unrelated.match(_file(video)).matched, isEmpty);
  });

  test('an explicit episode cannot hide a valid numeric neighbor', () {
    final result = _match('Show 10.mkv', 'Show Ep 10.ass', [
      'Show 11.mkv',
      'Show S02E11.mkv',
    ]);
    expect(result.matched.single.reason.code, 'episodeIdentity');
  });

  test('explicit edition evidence distinguishes year and revision', () {
    for (final (preferred, other, track, unspecified) in [
      (
        'Show (2021) S01E01.mkv',
        'Show (2020) S01E01.mkv',
        'Show [2021] S01E01.ass',
        'Show S01E01.ass',
      ),
      (
        'Show S01E01v2.mkv',
        'Show S01E01v1.mkv',
        'Show S01E01 v2.ass',
        'Show S01E01.ass',
      ),
    ]) {
      final matcher = _matcher([preferred, other, track, unspecified]);
      final result = matcher.match(_file(preferred));
      expect(result.matched.single.file.relativePath, track);
      expect(result.manual.single.file.relativePath, unspecified);
      expect(matcher.match(_file(other)).matched, isEmpty);
    }
  });

  test('matching studio directory takes precedence over a parent video', () {
    const video = 'Orbit S02E03.mkv';
    const studio = 'Studio A/$video';
    const track = 'RUS Subs/Studio A/Orbit S02E03.ass';
    for (final paths in [
      [video, studio, track],
      [studio, track],
    ]) {
      final matcher = _matcher(paths);
      expect(matcher.match(_file(video)).matched, isEmpty);
      expect(
        matcher.match(_file(studio)).matched.single.file.relativePath,
        track,
      );
    }
  });

  test('unowned shared track remains available for manual choice', () {
    const first = 'Studio A/Orbit S02E03.mkv';
    const second = 'Studio B/Orbit S02E03.mkv';
    const track = 'Subs/Orbit S02E03.ass';
    final matcher = _matcher([first, second, track]);
    for (final video in [first, second]) {
      final result = matcher.match(_file(video));
      expect(result.matched, isEmpty);
      expect(result.manual.single.file.relativePath, track);
    }
  });

  for (final folder in [
    'It',
    'No',
    'Hi',
    'Full',
    'Original',
    'Songs',
    'Signs',
  ]) {
    test('a folder called $folder is insufficient for a bare number', () {
      final result = _match('Orbit S02E03.mkv', '$folder/03.ass', [
        'Orbit S02E04.mkv',
      ]);
      expect(result.matched, isEmpty);
      expect(result.manual.single.reason.code, 'ambiguousDirectory');
    });
  }

  group('hard conflicts', () {
    for (final (video, track, reason) in [
      ('Orbit S02E03.mkv', 'Orbit S01E03.ass', 'differentSeason'),
      ('Orbit S02E03.mkv', 'Orbit 1x03.rus.mka', 'differentSeason'),
      ('Orbit S02E03.mkv', 'S01E03.rus.ass', 'differentSeason'),
      ('Orbit S02E03.mkv', 'Season 1/Orbit S02E03.ass', 'differentSeason'),
      ('Orbit S02E03.mkv', 'RUS Subs/Сезон 1/03.ass', 'differentSeason'),
      ('Orbit S02E03.mkv', 'Orbit S02E04.ass', 'differentEpisode'),
      ('Orbit S02E03.mkv', '04.mka', 'differentEpisode'),
      ('Orbit - 03.mkv', 'Orbit - 030.eng.ass', 'differentEpisode'),
      ('Orbit - 03.mkv', 'Orbit - 03-04.ass', 'differentEpisode'),
      ('Orbit - 03-04.mkv', 'Orbit - 03.ass', 'differentEpisode'),
      ('Orbit - 03-04.mkv', 'Orbit - 03-05.mka', 'differentEpisode'),
      ('Orbit - 03.mkv', 'Orbit SP03.ass', 'differentSpecial'),
      ('Orbit NCOP01.mkv', 'Orbit NCED01.ass', 'differentSpecial'),
      ('Orbit OVA 01.mkv', 'Orbit - 01.ass', 'differentSpecial'),
      ('Orbit - 01v2.mkv', 'Orbit - 01v3.srt', 'differentRevision'),
      ('Orbit (2021) - 01.mkv', 'Orbit (2024) - 01.mka', 'differentYear'),
      ('Orbit - 03.mkv', 'Other - 03.ass', 'differentTitle'),
      ('Orbit - 01.mkv', '86 - 01.ass', 'differentTitle'),
      ('86 - 01.mkv', '87 - 01.ass', 'differentTitle'),
      ('Orbit - 03.mkv', 'Оrbit - 03.ass', 'differentTitle'),
      ('Orbit - 03.mkv', 'Orbit Zero - 03.srt', 'differentTitle'),
      ('Orbit - 03.mkv', 'Orbits - 03.flac', 'differentTitle'),
      ('Orbit S02E03.mkv', 'Other S02E03.eng.srt', 'differentTitle'),
      ('Mob Psycho 100 - 03.mkv', 'Mob Psycho 10 - 03.srt', 'differentTitle'),
    ]) {
      test('$video vs $track', () {
        final result = _match(video, track);
        expect(result.matched, isEmpty);
        expect(result.manual, isEmpty);
        expect(result.rejected.single.reason.code, reason);
      });
    }
  });

  group('manual candidates', () {
    for (final (video, track, others) in <(String, String, List<String>)>[
      ('Orbit - 03.mkv', '03.ass', ['Other - 03.mkv']),
      ('Orbit - 03.mkv', '03.ass', ['Other - 04.mkv']),
      ('Orbit - 03.mkv', '03.ass', ['Unknown.mkv']),
      ('Orbit - 03.mkv', 'Other/03.ass', []),
      ('Orbit - 03.mkv', 'Other/ENG Subs/03.ass', []),
      ('Orbit - 03.mkv', 'Subs/Other/03.ass', []),
      ('Orbit - 03.mkv', 'Subs/Studio A/Other/03.ass', []),
      ('Orbit - 03.mkv', 'S02E03.ass', []),
      ('Orbit - 03.mkv', 'Season 2/03.ass', []),
      ('Orbit - 03.mkv', 'Season 2/Orbit - 03.ass', []),
      ('Orbit S02E03.mkv', '03.ass', ['Orbit S01E03.mkv']),
      ('Orbit S02E03.mkv', 'Orbit - 03.ass', []),
      ('Orbit - 03.mkv', 'Orbit S02E03.ass', []),
      ('Orbit - 03.mkv', 'Orbit - 03.ass', ['Orbit - 03.mp4']),
      ('Orbit S02E03.mkv', 'Orbit S02E03.custom.eng.ass', []),
      ('Orbit S02E03.mkv', 'Orbit S02 Other E03.eng.ass', []),
      ('Orbit S02E03.mkv', 'Orbit S02 Other - 03.mka', []),
      ('Orbit S02 Other E03.mkv', 'Orbit S02E03.ass', []),
      ('Orbit S02 Other E03.mkv', '03.ass', []),
      ('Orbit S02E03.mkv', 'Orbit S02E03 [Other].ass', []),
      ('Orbit S02E03.mkv', 'Orbit S02E03 S03E03.ass', []),
      ('Orbit S02E03.mkv', 'Orbit S02E03 Ep 04.ass', []),
      ('Orbit Ep 03 Ep 04.mkv', 'Orbit Ep 03 Ep 04.ass', []),
      ('Orbit - 03.mkv', 'Orbit 3.ass', []),
      ('Orbit - 03.mkv', 'Orbit.ass', []),
      ('Orbit.mkv', 'Orbit - 03.ass', []),
      ('[A] Orbit - 03.mkv', 'Orbit Ep 3.ass', ['[B] Orbit - 03.mkv']),
    ]) {
      test('$video vs $track with $others', () {
        final result = _match(video, track, others);
        expect(result.matched, isEmpty);
        expect(result.manual.single.file.relativePath, track);
      });
    }
  });

  test('a shared season folder supplies season context to both names', () {
    const video = 'Season 2/Orbit - 03.mkv';
    const track = 'Season 2/Subs/03.ass';
    expect(_match(video, track).matched.single.reason.code, 'directoryEpisode');
    expect(
      _match(video, 'Season 2/Orbit S02E03.ass').matched.single.reason.code,
      'episodeIdentity',
    );
    final other = _match(video, 'Season 2/Subs/S01E03.ass');
    expect(other.rejected.single.reason.code, 'differentSeason');
  });

  test('match opaque locations without resolving or rewriting paths', () {
    const video = ReleaseMediaFile(
      location: 'content://provider/document/7',
      relativePath: 'Orbit S01E03.mkv',
      kind: ReleaseMediaKind.video,
    );
    const track = ReleaseMediaFile(
      location: 'content://provider/document/8',
      relativePath: 'RUS Subs/Studio B/Orbit S01E03.ass',
      kind: ReleaseMediaKind.subtitle,
    );
    final index = ReleaseMediaIndex(
      rootPath: 'content://provider/tree/a',
      files: [track, video],
    );
    final result = ExternalTrackMatcher(index).match(video);
    expect(result.matched.single.file, same(track));
    expect(result.matched.single.label.studio.value, 'Studio B');
  });

  test('language conflicts do not change a confirmed episode association', () {
    final result = _match(
      'Orbit - 03.mkv',
      'ENG Subs/Studio A/Orbit - 03.rus.ass',
    );
    final match = result.matched.single;
    expect(match.reason.code, 'trackSuffix');
    expect(match.label.language.value, isNull);
    expect(match.label.languages, ['en', 'ru']);
  });

  test('suffix parsing keeps punctuation at the end of the video name', () {
    final result = _match('Orbit!.mkv', 'Orbit!.rus.srt');
    expect(result.matched.single.reason.code, 'trackSuffix');
  });

  test('stronger ownership prevents fallback to a different edition', () {
    const first = 'Orbit - 03.mkv';
    const second = 'Orbit - 03.eng.mkv';
    const track = 'Orbit - 03.eng.ass';
    final matcher = _matcher([first, second, track]);
    expect(matcher.match(_file(first)).matched, isEmpty);
    expect(
      matcher.match(_file(second)).matched.single.reason.code,
      'exactStem',
    );
    final editions = _matcher([
      '[A] Orbit - 03.mkv',
      '[B] Orbit - 03.mkv',
      '[B] Orbit - 03.rus.ass',
    ]);
    expect(editions.match(_file('[A] Orbit - 03.mkv')).matched, isEmpty);
    expect(
      editions.match(_file('[B] Orbit - 03.mkv')).matched.single.reason.code,
      'trackSuffix',
    );
  });

  test(
    'mixed release never shares a track across titles, seasons or episodes',
    () {
      final expected = <String, Set<String>>{};
      for (final title in ['Orbit', 'Orbital', 'Orbit Zero', 'Оrbit']) {
        for (final season in [1, 2]) {
          for (final episode in ['03', '04', '30']) {
            final stem = '$title S0${season}E$episode';
            expected['$stem.mkv'] = {
              'RUS Subs/Studio A/$stem.ass',
              'RUS Subs/Studio B/$stem.rus.forced.ass',
              'ENG Subs/Studio A/$title ${season}x$episode.eng.srt',
              'RUS Sound/Studio A/$stem.mka',
            };
          }
        }
      }
      final matcher = _matcher([
        ...expected.keys,
        ...expected.values.expand((files) => files),
        'Subs/03.ass',
        'RUS Sound/04.mka',
        'Orbit - 30.ass',
      ]);
      for (final entry in expected.entries) {
        final result = matcher.match(_file(entry.key));
        expect(
          result.matched.map((m) => m.file.relativePath),
          unorderedEquals(entry.value),
          reason: entry.key,
        );
      }
    },
  );

  test('nearest video directory isolates equal numeric names', () {
    const paths = ['A/03.mkv', 'B/03.mkv', 'A/Subs/03.ass', 'B/Subs/03.ass'];
    final result = _matcher(paths).match(_file(paths.first));
    expect(result.matched.single.file.relativePath, paths[2]);
    expect(result.rejected.single.reason.code, 'differentDirectory');
  });

  test(
    'release returns every matching studio, in stable order, with labels',
    () {
      const stem = 'Orbit S02E03';
      const paths = [
        '$stem.mkv',
        'Orbit S02E04.mkv',
        'fonts/font.ttf',
        'RUS Subs/Studio A/$stem.ass',
        'RUS Subs/Studio A/Надписи/$stem.ass',
        'RUS Subs/Studio B/$stem.ass',
        'ENG Subs/Studio B/$stem.ass',
        'RUS Sound/Studio A/$stem.mka',
        'RUS Sound/Studio B/$stem.mka',
        'RUS Sound/Studio C/$stem.mka',
        'RUS Subs/Studio A/Orbit S02E04.ass',
      ];
      final video = _file(paths.first);
      final matcher = _matcher(paths);
      final first = matcher.match(video);
      final second = matcher.match(_file(paths[1]));
      final expected = paths.sublist(3, 10)..sort();
      for (final result in [
        first,
        matcher.match(video),
        _matcher(paths.reversed).match(video),
      ]) {
        expect(result.matched.map((t) => t.file.relativePath), expected);
        expect(
          result.matched.map((t) => t.file.location).toSet(),
          hasLength(7),
        );
        expect(result.manual, isEmpty);
        expect(result.rejected.single.file.relativePath, paths.last);
        expect(
          result.matched.where((t) => t.label.input.kind == TrackKind.audio),
          hasLength(3),
        );
        final signs = result.matched.singleWhere(
          (t) => t.label.role.value == TrackRole.signsSongs,
        );
        expect(signs.label.studio.value, 'Studio A');
        expect(signs.label.language.value, 'ru');
        expect(
          result.matched
              .singleWhere((t) => t.label.language.value == 'en')
              .label
              .studio
              .value,
          'Studio B',
        );
      }
      expect(second.matched.single.file.relativePath, paths.last);
      expect(() => first.matched.clear(), throwsUnsupportedError);
    },
  );

  test('tier ordering does not discard other compatible tracks', () {
    const video = 'Orbit - 03.mkv';
    final result = _matcher([
      video,
      '03.ass',
      'Orbit Ep 3.ass',
      'Orbit - 03.eng.srt',
      'RUS Sound/Orbit - 03.mka',
    ]).match(_file(video));
    expect(result.matched.map((t) => t.reason.code), [
      'exactStem',
      'trackSuffix',
      'episodeIdentity',
      'directoryEpisode',
    ]);
  });

  test('absent videos, non-videos and empty track lists are safe', () {
    final matcher = _matcher(['Orbit.mkv', 'Orbit.ass']);
    for (final path in ['Missing.mkv', 'Orbit.ass']) {
      expect(matcher.match(_file(path)).matched, isEmpty);
    }
    expect(_matcher(['Orbit.mkv']).match(_file('Orbit.mkv')).matched, isEmpty);
  });
}
