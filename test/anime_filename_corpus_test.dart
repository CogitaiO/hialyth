import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/anime_filename_parser.dart';
import 'package:nekaido_pre/data/services/media_parser/parse_field.dart';

void main() {
  for (final (name, title, season, episode) in [
    ('Orbit.S02E05.mkv', 'Orbit', 2, 5),
    ('Orbit 2x05.avi', 'Orbit', 2, 5),
    ('Orbit S2 - 05.MP4', 'Orbit', 2, 5),
    ('Orbit_S02_E05.mkv', 'Orbit', 2, 5),
    ('Orbit Ep 12.mkv', 'Orbit', null, 12),
    ('Orbit Episode_12', 'Orbit', null, 12),
    ('Орбита — Серия 3.mkv', 'Орбита', null, 3),
    ('Орбита.СЕРИЯ03.mkv', 'Орбита', null, 3),
    ('【空】星の海　Ｓ０２Ｅ０５.mkv', '星の海', 2, 5),
    ('Orbit [S02E05].mkv', 'Orbit', 2, 5),
    ('Orbit [Ep 3].mkv', 'Orbit', null, 3),
    ('Orbit [24].mkv', 'Orbit', null, 24),
    ('Orbit [03v2].mkv', 'Orbit', null, 3),
    ('Orbit - 01.mkv', 'Orbit', null, 1),
    ('Orbit_03.mp4', 'Orbit', null, 3),
    ('86 - 01.mkv', '86', null, 1),
    ('86 S02E03.mkv', '86', 2, 3),
    ('Mob Psycho 100 - 03.mkv', 'Mob Psycho 100', null, 3),
    ('Mob Psycho 100 S02E05.mkv', 'Mob Psycho 100', 2, 5),
    ('2001 A Space Odyssey - 02.mkv', '2001 A Space Odyssey', null, 2),
    ('[Group 42] Orbit - 01 [ABC12345].mkv', 'Orbit', null, 1),
    ('[Group Ep 42] Orbit - 01.mkv', 'Orbit', null, 1),
    ('Orbit Ep 1999.mkv', 'Orbit', null, 1999),
    ('Orbit Episode 1080.mkv', 'Orbit', null, 1080),
    ('Orbit - 1150.mkv', 'Orbit', null, 1150),
    ('Orbit - 01v2.mkv', 'Orbit', null, 1),
    ('Orbit - 01 [1080p][HEVC AAC].mkv', 'Orbit', null, 1),
    ('Orbit S02E05 - The Return.mkv', 'Orbit', 2, 5),
    ('Orbit - 01 - The Return.mkv', 'Orbit', null, 1),
    ('Orbit - 12 - The Return 2.mkv', 'Orbit', null, 12),
    ('Special A - 01.mkv', 'Special A', null, 1),
    ('Orbit Special Edition - 01.mkv', 'Orbit Special Edition', null, 1),
    ('[Ep 03] Orbit.mkv', 'Orbit', null, 3),
  ]) {
    test('episode: $name', () {
      final result = AnimeFilenameParser.parse(name);
      expect(result.original, name);
      expect(result.title.value, title);
      expect(result.season.value, season);
      expect(result.episode.value, episode);
      expect(result.episodeEnd.value, isNull);
      expect(result.special.confidence, ParseConfidence.unknown);
      expect(AnimeFilenameParser.parseEpisodeNumber(name), episode);
      expect(AnimeFilenameParser.parseTitle(name), title);
    });
  }

  test('release metadata retains display spelling and normalized values', () {
    final result = AnimeFilenameParser.parse(
      '[Studio A] Bocchi the Rock! - S02E05v3 (2023) [1920×1080 H.265].mkv',
    );
    expect(result.releaseGroup.value, 'Studio A');
    expect(result.title.value, 'Bocchi the Rock!');
    expect(result.year.value, 2023);
    expect(result.season.value, 2);
    expect(result.episode.value, 5);
    expect(result.episode.reasons.single.code, 'explicitEpisodeMarker');
    expect(result.revision.value, 3);
    expect(result.resolution.value, '1920x1080');
  });

  for (final (name, year) in [
    ('Orbit (1999).mkv', 1999),
    ('Orbit.2024.1080p.mkv', 2024),
    ('Orbit [2024] [720p].mp4', 2024),
    ('Orbit - 1984.mkv', 1984),
  ]) {
    test('movie: $name', () {
      final result = AnimeFilenameParser.parse(name);
      expect(result.title.value, 'Orbit');
      expect(result.year.value, year);
      expect(result.episode.confidence, ParseConfidence.unknown);
    });
  }

  for (final name in [
    'Orbit [1080p].mkv',
    'Orbit 720.mkv',
    'Orbit 2160.mkv',
    'Orbit x265.mkv',
    'Orbit 1920x1080.mkv',
    'Orbit [A1234567].mkv',
    'Orbit [Studio 42].mkv',
    'Orbit 01mix.mkv',
    'Orbit 100 Days.mkv',
    'Orbit 12.5.mkv',
    'Orbit Ep 12.5.mkv',
    'Orbit - 03-01.mkv',
    'Orbit - 01-02-03.mkv',
    'Orbit Episode 03 Episode 04.mkv',
    'Orbit S01E03 S02E04.mkv',
    '2024.mkv',
    '1080p.mkv',
    '',
  ]) {
    test('no single episode: "$name"', () {
      expect(AnimeFilenameParser.parse(name).episode.value, isNull);
      expect(AnimeFilenameParser.parseEpisodeNumber(name), isNull);
    });
  }

  for (final (name, kind, episode) in [
    ('Orbit OVA.mkv', AnimeSpecial.ova, null),
    ('[OVA] Orbit - 01.mkv', AnimeSpecial.ova, 1),
    ('Orbit OVA 02.mkv', AnimeSpecial.ova, 2),
    ('Orbit [OAD].mkv', AnimeSpecial.oad, null),
    ('Orbit SP01.mkv', AnimeSpecial.sp, 1),
    ('Orbit Special 2.mkv', AnimeSpecial.sp, 2),
    ('Orbit NCOP.mkv', AnimeSpecial.ncop, null),
    ('Orbit NCED02.mkv', AnimeSpecial.nced, 2),
  ]) {
    test('special: $name', () {
      final result = AnimeFilenameParser.parse(name);
      expect(result.special.value, kind);
      expect(result.episode.value, episode);
      expect(result.title.value, 'Orbit');
      expect(AnimeFilenameParser.parseEpisodeNumber(name), isNull);
    });
  }

  for (final name in [
    '01-02.mkv',
    'Orbit - 01-02.mkv',
    'Orbit - 01 – 02.mkv',
    'Orbit 01 – 02.mkv',
    'Orbit 01 [1080p] - 02.mkv',
    'Orbit 01 HEVC - 02.mkv',
    'Orbit [01-02].mkv',
    'Orbit S02E01-E02.mkv',
    'Orbit Ep 01-02.mkv',
    'Orbit 01-02v2.mkv',
  ]) {
    test('one range: $name', () {
      final result = AnimeFilenameParser.parse(name);
      expect(result.episode.value, 1);
      expect(result.episodeEnd.value, 2);
      expect(result.title.value, name.startsWith('Orbit') ? 'Orbit' : isNull);
      expect(AnimeFilenameParser.parseEpisodeNumber(name), isNull);
    });
  }

  test('bare revision does not invent a title', () {
    final result = AnimeFilenameParser.parse('01v2.mkv');
    expect(result.title.value, isNull);
    expect(result.episode.value, 1);
    expect(result.revision.value, 2);
  });

  test('release year after an explicit episode is independent', () {
    final result = AnimeFilenameParser.parse('Orbit Ep12 (2024).mkv');
    expect(result.episode.value, 12);
    expect(result.year.value, 2024);
  });

  test('a tagged release year does not erase numbers in a title', () {
    final result = AnimeFilenameParser.parse('Blade Runner 2049 (2017).mkv');
    expect(result.title.value, 'Blade Runner 2049');
    expect(result.year.value, 2017);
    expect(result.episode.value, isNull);
    final numeric = AnimeFilenameParser.parse('Space: 1999.mkv');
    expect(numeric.title.value, 'Space: 1999');
    expect(numeric.year.value, isNull);
    expect(numeric.episode.value, isNull);
  });

  test('plain year-like suffix stays in the title without corroboration', () {
    final result = AnimeFilenameParser.parse('Blade Runner 2049.mkv');
    expect(result.title.value, 'Blade Runner 2049');
    expect(result.year.candidate, 2049);
    expect(result.year.value, isNull);
    expect(result.episode.value, isNull);
  });

  for (final chain in ['01 - 02 - 03', '01 - 02-03', '01-02-03']) {
    test('reject multi-part suffix: $chain', () {
      final result = AnimeFilenameParser.parse('Orbit - $chain.mkv');
      expect(result.title.value, 'Orbit');
      expect(result.episode.confidence, ParseConfidence.ambiguous);
      expect(result.episodeEnd.confidence, ParseConfidence.ambiguous);
      expect(AnimeFilenameParser.parseEpisodeNumber(result.original), isNull);
    });
  }

  test('a range preserves numeric title and revision', () {
    final result = AnimeFilenameParser.parse('86 - 01-02v3.mkv');
    expect(result.title.value, '86');
    expect(result.episode.value, 1);
    expect(result.episodeEnd.value, 2);
    expect(result.revision.value, 3);
  });

  test('conflicting explicit numbers retain their stable reasons', () {
    final result = AnimeFilenameParser.parse('Orbit S02E03 Ep 4.mkv');
    expect(result.season.value, 2);
    expect(result.episode.confidence, ParseConfidence.ambiguous);
    expect(result.episode.reasons.map((r) => r.code), [
      'ambiguousEpisode',
      'explicitEpisodeMarker',
    ]);
  });

  test('contradictions only affect the fields in dispute', () {
    final result = AnimeFilenameParser.parse(
      'Orbit S01E03v2 S02E03v3 [720p] [1080p] (2020) (2021).mkv',
    );
    expect(result.title.value, 'Orbit');
    expect(result.episode.value, 3);
    expect(result.season.confidence, ParseConfidence.ambiguous);
    expect(result.revision.confidence, ParseConfidence.ambiguous);
    expect(result.resolution.confidence, ParseConfidence.ambiguous);
    expect(result.year.confidence, ParseConfidence.ambiguous);
    expect(AnimeFilenameParser.parseEpisodeNumber(result.original), isNull);
  });

  for (final title in ['86', 'Mob Psycho 100', 'District 9', 'Orbit 3']) {
    test('keep unconfirmed suffix: $title', () {
      final result = AnimeFilenameParser.parse('$title.mkv');
      expect(result.episode.confidence, ParseConfidence.medium);
      expect(result.episode.value, isNull);
      expect(result.title.candidate, title);
      expect(AnimeFilenameParser.parseTitle('$title.mkv'), title);
    });
  }

  test('adjacency requires the same title and a neighboring episode', () {
    const name = '[Studio] Orbit 3 [1080p].mkv';
    const unrelated = [
      'Orbit 3.mkv',
      'Orbit 5.mkv',
      'Orbit S02E04.mkv',
      'Оrbit 4.mkv',
      'Orbit 4 (2020).mkv',
      'Other 4.mkv',
      'Orbit 4.ass',
    ];
    final weak = AnimeFilenameParser.parse(name, adjacentFileNames: unrelated);
    expect(weak.episode.candidate, 3);
    expect(weak.episode.value, isNull);
    final result = AnimeFilenameParser.parse(
      name,
      adjacentFileNames: [...unrelated, 'ORBIT_4.mp4'],
    );
    expect(result.title.value, 'Orbit');
    expect(result.episode.value, 3);
    expect(result.episode.reasons.map((r) => r.code), [
      'adjacentEpisodes',
      'numericSuffix',
    ]);
  });

  test('strong and conflicting markers never consult neighbors', () {
    Iterable<String> unused() sync* {
      throw StateError('unexpected neighbor lookup');
    }

    for (final name in [
      'Orbit S02E05.mkv',
      'Orbit Ep 3 Ep 4.mkv',
      'Orbit (2024).mkv',
      'Orbit - 01.mkv',
    ]) {
      AnimeFilenameParser.parse(name, adjacentFileNames: unused());
    }
  });
}
