import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/media_parser/media_text.dart';
import 'package:nekaido_pre/data/services/release_media_index.dart';

// Each row pins the token sequence, including technical hints in place.
// Unmarked tokens are ordinary words, even if they look numeric.
const _corpus = [
  (
    '[Group] Orbit - 01v2 [1080p][H.265]',
    'group orbit 01 revision:v2 resolution:1080p codec:h265',
  ),
  ('Ｏｒｂｉｔ＿Ｓ０２Ｅ０５Ｖ３（Ｈ．２６４）', 'orbit s02e05 revision:v3 codec:h264'),
  ('【星の海】　СЕРИЯ\u00a0０３ — ЁЖ', '星の海 серия 03 ёж'),
  ('「日本語」 Русский / EN-us', '日本語 русский en us'),
  ('हिन्दी · Cafe\u0301', 'हिन्दी cafe\u0301'),
  ('Orbit.S02E03', 'orbit s02e03'),
  ('Orbit.S01E03', 'orbit s01e03'),
  ('Orbit.S02E04', 'orbit s02e04'),
  ('Оrbit.S02E03', 'оrbit s02e03'), // Cyrillic initial, not Latin.
  ('Orbit 2x05', 'orbit 2x05'),
  ('Orbit 2x05v2', 'orbit 2x05 revision:v2'),
  ('Orbit - 01–02', 'orbit 01 02'),
  ('86 - 01', '86 01'),
  ('Mob Psycho 100 - 03', 'mob psycho 100 03'),
  ('Movie (2024) [ABC123]', 'movie 2024 abc123'),
  (
    '[1920×1080 HEVC AAC] v2',
    'resolution:1920x1080 codec:hevc codec:aac revision:v2',
  ),
  ('3840x2160.x265.FLAC', 'resolution:3840x2160 codec:x265 codec:flac'),
  ('[720P] [AV1] [4K]', 'resolution:720p codec:av1 resolution:4k'),
  (
    '1080p60 720p50 1080i50 2160P120',
    'resolution:1080p60 resolution:720p50 resolution:1080i50 resolution:2160p120',
  ),
  (
    'Orbit.1080pH.264.720P50x265',
    'orbit resolution:1080p codec:h264 resolution:720p50 codec:x265',
  ),
  (
    '[XviD MP3] DivX MPEG4 VC1',
    'codec:xvid codec:mp3 codec:divx codec:mpeg4 codec:vc1',
  ),
  ('StudioH264 1080pH264mix 720p50hz', 'studioh264 1080ph264mix 720p50hz'),
  (
    '1080pExtra X264fans StudioV2 01v2mix v0',
    '1080pextra x264fans studiov2 01v2mix v0',
  ),
  ('[Studio A] Signs & Songs / Forced', 'studio a signs songs forced'),
  ('НАДПИСИ_и_песни (SDH)', 'надписи и песни sdh'),
  ('und, mul | rus / eng', 'und mul rus eng'),
  ('Том 02. Глава 3.5', 'том 02 глава 3 5'),
  ('', ''),
  (' \t — ... [] 🎬 ', ''),
];

void main() {
  for (final (input, expected) in _corpus) {
    test('normalize "$input"', () {
      final text = MediaText.parse(input);
      expect(text.original, input);
      expect(text.tokens, MediaText.parse(input).tokens);
      final words = text.tokens.map((token) {
        final prefix = token.kind == MediaTokenKind.word
            ? ''
            : '${token.kind.name}:';
        return '$prefix${token.normalized}';
      });
      expect(words.join(' '), expected);
    });
  }

  test(
    'original spans survive width folding, punctuation and non-BMP text',
    () {
      final text = MediaText.parse('🎬【Ｓｔｕｄｉｏ Ａ】 星 — ０１Ｖ２ [H.265]');
      String raw(MediaToken token) =>
          text.original.substring(token.start, token.end);
      expect(text.tokens.map(raw), ['Ｓｔｕｄｉｏ', 'Ａ', '星', '０１', 'Ｖ２', 'H.265']);
      expect(
        text.tokens.map((token) {
          final tag = token.tag;
          return tag == null
              ? null
              : text.original.substring(tag.start, tag.end);
        }),
        ['【Ｓｔｕｄｉｏ Ａ】', '【Ｓｔｕｄｉｏ Ａ】', null, null, null, '[H.265]'],
      );
      expect(() => text.tokens.clear(), throwsUnsupportedError);
    },
  );

  test('nested, adjacent and unbalanced delimiters keep usable evidence', () {
    final text = MediaText.parse('[a (b) c]{d} [broken) title [e] (tail');
    expect(text.tokens.map((token) => token.tag?.start), [
      0,
      0,
      0,
      9,
      null,
      null,
      text.original.indexOf('[e]'),
      null,
    ]);
  });

  test('Japanese and double angle brackets preserve distinct groups', () {
    final text = MediaText.parse('『星』《月》');
    expect(text.tokens.map((t) => t.tag), [
      (start: 0, end: 3),
      (start: 3, end: 6),
    ]);
  });

  test('ranges and decimals keep their original separators', () {
    for (final separator in ['–', '-', '.', ',']) {
      final text = MediaText.parse('03${separator}04');
      expect(
        text.original.substring(text.tokens.first.end, text.tokens.last.start),
        separator,
      );
    }
  });

  test('release candidates retain separate stems and ordered folder hints', () {
    const stem = 'Orbit.S02E03';
    const paths = {
      'RUS Subs/Studio A': 'rus subs|studio a',
      'RUS Subs/Studio A/Надписи': 'rus subs|studio a|надписи',
      'RUS Subs/Studio B': 'rus subs|studio b',
      'ENG Subs/Studio B': 'eng subs|studio b',
      'RUS Sound/Studio A': 'rus sound|studio a',
      'RUS Sound/Studio B': 'rus sound|studio b',
      'RUS Sound/Studio C': 'rus sound|studio c',
    };
    ReleaseMediaFile file(String path, ReleaseMediaKind kind) =>
        ReleaseMediaFile(location: path, relativePath: path, kind: kind);
    final index = ReleaseMediaIndex(
      rootPath: 'release',
      files: [
        file('$stem.mkv', ReleaseMediaKind.video),
        for (final dir in paths.keys)
          if (dir.startsWith('RUS Sound'))
            file('$dir/$stem.mka', ReleaseMediaKind.audio)
          else
            file('$dir/$stem.ass', ReleaseMediaKind.subtitle),
      ],
    );
    String key(String input) =>
        MediaText.parse(input).tokens.map((t) => t.normalized).join(' ');
    expect(index.subtitles, hasLength(4));
    expect(index.audioTracks, hasLength(3));
    expect(
      index.files.map((file) => key(file.stem)),
      everyElement('orbit s02e03'),
    );
    expect({
      for (final track in [...index.subtitles, ...index.audioTracks])
        track.relativeDirectory: track.folderSegments.map(key).join('|'),
    }, paths);
  });
}
