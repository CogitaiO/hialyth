import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/media_parser/parse_field.dart';
import 'package:nekaido_pre/data/services/release_media_index.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';

TrackLabel _parse({
  TrackKind kind = TrackKind.audio,
  TrackSource? source,
  String? title,
  String? language,
  String? codec,
  String? file,
  String? video,
  List<String> folders = const [],
  Set<TrackFlag> flags = const {},
}) => TrackLabelParser.parse(
  TrackLabelInput(
    kind: kind,
    source: source,
    title: title,
    language: language,
    codec: codec,
    externalBasename: file,
    videoStem: video,
    folderSegments: folders,
    flags: flags,
  ),
);

void main() {
  const sub = TrackKind.subtitle;
  group('language', () {
    for (final (label, code) in [
      ('English (UK)', 'en'),
      ('English [US]', 'en'),
      ('English - AU', 'en'),
      ('en-UK', 'en'),
      ('Portuguese (BR)', 'pt'),
      ('French (CA)', 'fr'),
      ('zh-Hant-TW', 'zh'),
      ('Japanese (JP)', 'ja'),
    ]) {
      test('locale $label', () {
        final track = _parse(title: label);
        expect(track.language.value, code);
        expect(track.studio.candidate, isNull);
      });
    }

    test('language codes in prose and studio names are not metadata', () {
      for (final title in [
        'No commentary',
        'It',
        'No Name',
        'It Studio',
        'He Said',
      ]) {
        final track = _parse(language: 'eng', title: title);
        expect(track.language.value, 'en', reason: title);
        expect(track.role.value, isNull);
      }
      final track = _parse(language: 'jpn', folders: ['No Game No Life']);
      expect(track.language.value, 'ja');
      expect(_parse(language: 'no').language.value, 'no');
      expect(_parse(title: '[IT] Dub').language.value, 'it');
    });

    test('release-wide multilingual hints leave track languages intact', () {
      for (final folder in ['Dual Audio', 'Bilingual', 'Multilingual', 'mul']) {
        final track = _parse(language: 'eng', folders: [folder]);
        expect(track.language.value, 'en');
      }
    });

    for (final (raw, expected) in [
      ('RU', 'ru'),
      ('rus', 'ru'),
      ('Russian', 'ru'),
      ('русский', 'ru'),
      ('РУС', 'ru'),
      ('Русская', 'ru'),
      ('Русские', 'ru'),
      ('ru_RU', 'ru'),
      ('en', 'en'),
      ('eng', 'en'),
      ('English', 'en'),
      ('en-US', 'en'),
      ('EN_gb', 'en'),
      ('английская', 'en'),
      ('АНГЛ', 'en'),
      ('ja', 'ja'),
      ('jp', 'ja'),
      ('jpn', 'ja'),
      ('Japanese', 'ja'),
      ('японский', 'ja'),
      ('日本語', 'ja'),
      ('ＪＰＮ', 'ja'),
      ('zh-Hant', 'zh'),
      ('chi', 'zh'),
      ('zho', 'zh'),
      ('китайский', 'zh'),
      ('por', 'pt'),
      ('pt-BR', 'pt'),
      ('ko', 'ko'),
      ('kor', 'ko'),
      ('spa', 'es'),
      ('Spanish', 'es'),
      ('deu', 'de'),
      ('ger', 'de'),
      ('fre', 'fr'),
      ('fra', 'fr'),
      ('UKR', 'uk'),
      ('українська', 'uk'),
      ('ces', 'cs'),
      ('cze', 'cs'),
      ('nob', 'no'),
      ('dut', 'nl'),
    ]) {
      test('canonicalize $raw without inferring the role', () {
        final track = _parse(language: raw, source: TrackSource.embedded);
        expect(track.language.value, expected);
        expect(track.language.reasons.single.code, 'languageFromMetadata');
        expect(track.input.language, raw);
        expect(track.role.confidence, ParseConfidence.unknown);
        expect(track.source.value, TrackSource.embedded);
      });
    }

    for (final raw in [
      null,
      '',
      '  ',
      'und',
      'unk',
      'unknown',
      'zxx',
      'mis',
      'xyz',
    ]) {
      test('abstain on "$raw"', () {
        final track = _parse(language: raw);
        expect(track.language.confidence, ParseConfidence.unknown);
        expect(track.languages, isEmpty);
      });
    }

    for (final raw in [
      'mul',
      'Bilingual',
      'dual audio',
      'русский / English',
      'JPN + ENG',
      'RU|EN',
      'ru/en',
      'en + ja',
      'Japanese (Russian)',
    ]) {
      test('no single choice for $raw', () {
        final track = _parse(title: raw);
        expect(track.language.value, isNull);
        expect(track.language.confidence, ParseConfidence.ambiguous);
      });
    }

    test('und permits explicit labels, mul prevents a single choice', () {
      expect(
        _parse(language: 'und', title: 'Russian Dub').language.value,
        'ru',
      );
      final multi = _parse(language: 'mul', title: 'Russian Dub');
      expect(multi.language.reasons.single.code, 'multipleLanguages');
      expect(multi.languages, ['ru']);
      expect(multi.role.value, TrackRole.dub);
    });

    test('contradictions do not invalidate independent fields', () {
      final track = _parse(
        kind: sub,
        language: 'eng',
        title: 'Русские полные',
        file: 'Orbit - 01.rus.ass',
        folders: ['RUS Subs', 'Studio A'],
      );
      expect(track.languages, ['en', 'ru']);
      expect(track.language.value, isNull);
      expect(track.language.reasons.map((r) => r.code), [
        'conflictingLanguage',
        'languageFromDirectory',
        'languageFromFilename',
        'languageFromLabel',
        'languageFromMetadata',
      ]);
      expect(track.studio.value, 'Studio A');
      expect(track.role.value, TrackRole.full);
      expect(track.format.value, 'ass');
      expect(track.source.value, TrackSource.external);
    });
  });

  group('audio', () {
    for (final (title, role) in [
      ('Original', TrackRole.original),
      ('JPN Original audio', TrackRole.original),
      ('Оригинал', TrackRole.original),
      ('Оригинальная дорожка', TrackRole.original),
      ('Japanese Dub', TrackRole.dub),
      ('Dubbed', TrackRole.dub),
      ('Дубляж', TrackRole.dub),
      ('Дублированный перевод', TrackRole.dub),
      ('Дублированная', TrackRole.dub),
      ('RUS MVO', TrackRole.mvo),
      ('МВО', TrackRole.mvo),
      ('Многоголосая озвучка', TrackRole.mvo),
      ('Многоголосый закадровый перевод', TrackRole.mvo),
      ('DVO', TrackRole.dvo),
      ('ДВО', TrackRole.dvo),
      ('Двухголосая', TrackRole.dvo),
      ('Двухголосый закадровый', TrackRole.dvo),
      ('VO', TrackRole.vo),
      ('Voice-over', TrackRole.vo),
      ('Voiceover', TrackRole.vo),
      ('Одноголосая озвучка', TrackRole.vo),
      ('Одноголосый перевод', TrackRole.vo),
      ('Commentary', TrackRole.commentary),
      ('Комментарий', TrackRole.commentary),
      ('Комментарии', TrackRole.commentary),
      ('Audio description', TrackRole.audioDescription),
      ('Тифлокомментарий', TrackRole.audioDescription),
      ('English [AD]', TrackRole.audioDescription),
      ('Аудиодескрипция', TrackRole.audioDescription),
    ]) {
      test(title, () {
        final track = _parse(title: title);
        expect(track.role.value, role);
        expect(track.role.reasons.single.code, 'roleFromLabel');
        expect(track.studio.value, isNull);
      });
    }

    for (final title in [
      'Russian',
      'Японская озвучка',
      'Studio A',
      'Audio 2',
      'Forced',
      'SDH',
      'Full',
      'Songs',
      'Karaoke',
      'Stereo 2.0',
    ]) {
      test('no implied audio role: $title', () {
        final track = _parse(title: title);
        expect(track.role.value, isNull);
        expect(track.flags, isEmpty);
      });
    }
    for (final (flag, role) in [
      (TrackFlag.original, TrackRole.original),
      (TrackFlag.dub, TrackRole.dub),
      (TrackFlag.commentary, TrackRole.commentary),
      (TrackFlag.audioDescription, TrackRole.audioDescription),
    ]) {
      test('metadata: ${flag.name}', () {
        final track = _parse(
          flags: {flag, TrackFlag.defaultTrack, TrackFlag.sdh},
        );
        expect(track.role.value, role);
        expect(track.flag(TrackFlag.defaultTrack).value, isTrue);
        expect(track.flag(TrackFlag.sdh).value, isNull);
        expect(track.language.value, isNull);
      });
    }
    test('conflicting commentary and dub have no actionable role', () {
      final track = _parse(title: 'ENG Dub', flags: {TrackFlag.commentary});
      expect(track.language.value, 'en');
      expect(track.role.confidence, ParseConfidence.ambiguous);
      expect(track.flag(TrackFlag.commentary).value, isTrue);
    });
  });

  group('subtitles', () {
    for (final (title, role) in [
      ('English Full Commentary', TrackRole.full),
      ('Signs & Songs (Commentary)', TrackRole.signsSongs),
    ]) {
      test('commentary can coexist with coverage: $title', () {
        final track = _parse(kind: sub, title: title);
        expect(track.role.value, role);
        expect(track.flag(TrackFlag.commentary).value, isTrue);
        expect(
          track.flag(TrackFlag.commentary).reasons.single.code,
          'flagFromLabel',
        );
      });
    }

    test('non-applicable flags are preserved only in raw metadata', () {
      final track = _parse(
        kind: sub,
        title: 'Non-forced',
        flags: {TrackFlag.dub},
      );
      expect(track.input.flags, {TrackFlag.dub});
      expect(track.flags, isEmpty);
      expect(track.role.value, isNull);
    });
    for (final (title, role) in [
      ('Full', TrackRole.full),
      ('Complete', TrackRole.full),
      ('Полные субтитры', TrackRole.full),
      ('Полный перевод', TrackRole.full),
      ('Signs', TrackRole.signsSongs),
      ('Songs', TrackRole.signsSongs),
      ('Signs & Songs', TrackRole.signsSongs),
      ('Надписи и песни', TrackRole.signsSongs),
      ('Только песни', TrackRole.signsSongs),
      ('НАДПИСИ', TrackRole.signsSongs),
      ('Commentary', TrackRole.commentary),
      ('Комментарии', TrackRole.commentary),
    ]) {
      test(title, () {
        final track = _parse(kind: sub, title: title);
        expect(track.role.value, role);
        expect(track.flag(TrackFlag.forced).value, isNull);
        expect(track.studio.value, isNull);
      });
    }
    for (final (title, flag) in [
      ('Forced', TrackFlag.forced),
      ('Принудительные', TrackFlag.forced),
      ('Форсированные', TrackFlag.forced),
      ('SDH', TrackFlag.sdh),
      ('Hearing impaired', TrackFlag.sdh),
      ('Для слабослышащих', TrackFlag.sdh),
      ('karaoke', TrackFlag.karaoke),
      ('Караоке', TrackFlag.karaoke),
    ]) {
      test('$title alone does not determine coverage', () {
        final track = _parse(kind: sub, title: title);
        expect(track.flag(flag).value, isTrue);
        expect(track.role.value, isNull);
      });
    }
    for (final title in [
      'Russian',
      'Subtitles',
      'Track 1',
      'Original',
      'DUB',
      'MVO',
      'Дубляж',
      'Voice over',
      'Audio description',
    ]) {
      test('no implied subtitle role: $title', () {
        expect(_parse(kind: sub, title: title).role.value, isNull);
      });
    }
    test('multiple flags coexist with coverage and contain provenance', () {
      final track = _parse(
        kind: sub,
        title: 'FULL / SDH / Караоке',
        file: 'Orbit - 02.forced.ass',
        flags: {TrackFlag.sdh, TrackFlag.defaultTrack, TrackFlag.dub},
      );
      expect(track.role.value, TrackRole.full);
      expect(
        track.flags.keys,
        unorderedEquals([
          TrackFlag.sdh,
          TrackFlag.karaoke,
          TrackFlag.forced,
          TrackFlag.defaultTrack,
        ]),
      );
      expect(track.flag(TrackFlag.sdh).reasons.map((r) => r.code), [
        'flagFromLabel',
        'trackFlag',
      ]);
      expect(track.flag(TrackFlag.forced).value, isTrue);
      expect(track.flag(TrackFlag.karaoke).value, isTrue);
    });
    test('contradictory coverage leaves flags intact', () {
      final track = _parse(
        kind: sub,
        title: 'Full SDH',
        folders: ['RUS Subs', 'Надписи'],
      );
      expect(track.role.confidence, ParseConfidence.ambiguous);
      expect(track.flag(TrackFlag.sdh).value, isTrue);
      expect(track.studio.value, isNull);
    });
  });

  group('format and source', () {
    test('folder context alone never determines track source', () {
      final embedded = _parse(
        source: TrackSource.embedded,
        folders: ['Season 1'],
      );
      expect(embedded.source.value, TrackSource.embedded);
      expect(
        _parse(folders: ['RUS Subs']).source.confidence,
        ParseConfidence.unknown,
      );
    });
    for (final (title, kind, expected) in [
      ('English (CC)', sub, null),
      ('English (Dolby Digital 5.1)', TrackKind.audio, 'ac3'),
      ('English [E-AC-3]', TrackKind.audio, 'eac3'),
      ('English (AC-3)', TrackKind.audio, 'ac3'),
      ('English [DTS-HD MA]', TrackKind.audio, 'dts'),
      ('English [HDMV PGS]', sub, 'pgs'),
      ('English [dvd_subtitle]', sub, 'vobsub'),
    ]) {
      test('technical label $title', () {
        final track = _parse(kind: kind, title: title);
        expect(track.format.value, expected);
        expect(track.studio.candidate, isNull);
      });
    }
    for (final (kind, codec, file, format) in [
      (sub, 'subrip', '01.SRT', 'srt'),
      (sub, 'ASS', null, 'ass'),
      (sub, 'hdmv_pgs_subtitle', null, 'pgs'),
      (sub, 'dvd_subtitle', null, 'vobsub'),
      (sub, null, '01.vtt', 'webvtt'),
      (sub, null, '01.ssa', 'ssa'),
      (sub, null, '01.sub', null),
      (sub, 'aac', null, null),
      (TrackKind.audio, 'E-AC-3', null, 'eac3'),
      (TrackKind.audio, 'AC-3', '01.ac3', 'ac3'),
      (TrackKind.audio, 'AAC', '01.mka', 'aac'),
      (TrackKind.audio, null, '01.flac', 'flac'),
      (TrackKind.audio, null, '01.mka', null),
      (TrackKind.audio, null, '01.m4a', null),
      (TrackKind.audio, 'unsupported', null, null),
      (TrackKind.audio, 'ass', null, null),
    ]) {
      test('$codec / $file', () {
        final track = _parse(kind: kind, codec: codec, file: file);
        expect(track.format.value, format);
        expect(
          track.source.value,
          file == null ? isNull : TrackSource.external,
        );
      });
    }
    test('conflicting source and format evidence abstains', () {
      final track = _parse(
        kind: sub,
        file: '01.eng.ass',
        source: TrackSource.embedded,
        codec: 'srt',
      );
      expect(track.language.value, 'en');
      expect(track.format.confidence, ParseConfidence.ambiguous);
      expect(track.source.confidence, ParseConfidence.ambiguous);
    });
  });

  group('studio and filename hints', () {
    test('studio markers require a name and are optional for comparison', () {
      for (final title in ['Studio', '[Studio]', 'Студия']) {
        expect(_parse(title: title).studio.candidate, isNull);
      }
      final track = _parse(
        title: '[Studio ExampleTeam]',
        folders: ['RUS Sound', 'ExampleTeam'],
      );
      expect(track.studio.value, 'Studio ExampleTeam');
      expect(_parse(title: 'English [Team] [Other]').studio.candidate, isNull);
      expect(_parse(title: '[Team]').studio.confidence, ParseConfidence.medium);
    });
    test('language and role directories can precede a studio', () {
      final nested = _parse(
        kind: sub,
        folders: ['Subs', 'English', 'Full', 'ExampleTeam'],
      );
      expect(nested.studio.value, 'ExampleTeam');
      expect(nested.language.value, 'en');
      expect(nested.role.value, TrackRole.full);
      final repeated = _parse(
        kind: sub,
        folders: ['RUS Subs', 'Studio A', 'Subtitles'],
      );
      expect(repeated.language.value, 'ru');
      expect(repeated.studio.value, 'Studio A');
    });
    test('read only the trailing markers for unknown video stems', () {
      for (final name in [
        'Show English.srt',
        'Show - English.srt',
        'Show.English.SDH.srt',
      ]) {
        expect(
          _parse(kind: sub, file: name).language.value,
          'en',
          reason: name,
        );
      }
      expect(
        _parse(kind: sub, file: 'English.Teacher.srt').language.value,
        isNull,
      );
    });
    test('preserve numeric studio names and their independent identity', () {
      final a = _parse(folders: ['RUS Sound', 'Studio 1']);
      final b = _parse(folders: ['RUS Sound', 'Studio 2']);
      expect(a.studio.value, 'Studio 1');
      expect(b.studio.value, 'Studio 2');
      final tagged = _parse(title: '[Studio 42] DVO 5.1');
      expect(tagged.studio.value, 'Studio 42');
    });

    test('release checksums and generic technical tags are not studios', () {
      for (final tag in [
        'ABC12345',
        'BDRip',
        'WEB-DL',
        '10bit',
        '1080p',
        '5.1',
      ]) {
        final track = _parse(kind: sub, file: 'Orbit - 01 [$tag].ass');
        expect(track.studio.candidate, isNull, reason: tag);
      }
    });

    test('keep separate language and category folder hints', () {
      final track = _parse(
        kind: sub,
        folders: ['English Teacher', 'RUS', 'Subs', 'ExampleTeam'],
      );
      expect(track.language.value, 'ru');
      expect(track.studio.value, 'ExampleTeam');
    });

    test('filename channel layout must not swallow language or voice type', () {
      final track = _parse(file: 'Orbit - 01.rus.MVO.AAC.5.1.mka');
      expect(track.language.value, 'ru');
      expect(track.role.value, TrackRole.mvo);
      expect(track.format.value, 'aac');
      expect(track.studio.value, isNull);
    });

    test('do not treat free-text paths as studio names', () {
      final track = _parse(
        kind: sub,
        title: 'RUS Subs/Studio A/Orbit - 01.ass',
      );
      expect(track.studio.candidate, isNull);
    });

    test('preserve studio spelling and compare normalized values', () {
      final track = _parse(
        title: '[Studio-A] RUS DVO',
        folders: ['RUS Sound', 'studio_a'],
      );
      expect(track.studio.value, 'Studio-A');
      expect(track.studio.reasons.map((r) => r.code), [
        'studioFromDirectory',
        'studioFromLabel',
      ]);
    });
    test('studio conflict is independent of language', () {
      final track = _parse(
        title: 'Studio A',
        folders: ['RUS Sound', 'Studio B'],
      );
      expect(track.studio.confidence, ParseConfidence.ambiguous);
      expect(track.language.value, 'ru');
    });
    test('an unmarked label stays tentative until confirmed', () {
      final track = _parse(title: 'ExampleTeam Dub');
      expect(track.studio.confidence, ParseConfidence.medium);
      expect(track.studio.candidate, 'ExampleTeam');
      expect(track.studio.value, isNull);
      expect(
        _parse(
          title: 'ExampleTeam Dub',
          folders: ['RUS Sound', 'ExampleTeam'],
        ).studio.value,
        'ExampleTeam',
      );
    });
    test('ignore language and role words from the video title', () {
      const file = 'English Signs - 01.rus.full.[Studio A].ass';
      final track = _parse(
        kind: sub,
        title: file,
        file: file,
        video: 'English Signs - 01',
      );
      expect(track.language.value, 'ru');
      expect(track.language.reasons.single.code, 'languageFromFilename');
      expect(track.studio.value, 'Studio A');
      expect(track.role.value, TrackRole.full);
    });
    test('fallback suffix excludes the release title and leading group', () {
      final track = _parse(
        file: '[Group] No Game No Life - 03.jpn.original.mka',
      );
      expect(track.language.value, 'ja');
      expect(track.role.value, TrackRole.original);
      expect(track.studio.value, isNull);
      expect(track.format.value, isNull);
    });
    test(
      'unrecognized extensions and label fragments do not match substrings',
      () {
        final track = _parse(
          kind: sub,
          title: 'Englishman Fullmetal Unforced',
          file: '01.srtbackup',
        );
        expect(track.language.value, isNull);
        expect(track.role.value, isNull);
        expect(track.format.value, isNull);
        expect(track.flags, isEmpty);
      },
    );
    test('immutable input and result preserve raw values', () {
      final folders = ['RUS Subs', 'Studio A'];
      final flags = {TrackFlag.forced};
      final track = _parse(
        kind: sub,
        language: ' RUS ',
        title: '  Полные  ',
        folders: folders,
        flags: flags,
      );
      folders.clear();
      flags.clear();
      expect(track.input.language, ' RUS ');
      expect(track.input.title, '  Полные  ');
      expect(track.input.folderSegments, ['RUS Subs', 'Studio A']);
      expect(track.input.flags, {TrackFlag.forced});
      expect(() => track.languages.clear(), throwsUnsupportedError);
      expect(() => track.flags.clear(), throwsUnsupportedError);
    });
  });

  test('equal basenames in four subtitle and three audio folders stay distinct', () {
    const cases = {
      'RUS Subs/Studio A': ('ru', 'Studio A', null),
      'RUS Subs/Studio A/Надписи': ('ru', 'Studio A', TrackRole.signsSongs),
      'RUS Subs/Studio B': ('ru', 'Studio B', null),
      'ENG Subs/Studio B': ('en', 'Studio B', null),
      'RUS Sound/Studio A': ('ru', 'Studio A', null),
      'RUS Sound/Studio B': ('ru', 'Studio B', null),
      'RUS Sound/Studio C': ('ru', 'Studio C', null),
    };
    final index = ReleaseMediaIndex(
      rootPath: 'release',
      files: [
        for (final folder in cases.keys)
          ReleaseMediaFile(
            location: folder,
            relativePath:
                '$folder/Orbit - 01.${folder.contains('Subs') ? 'ass' : 'mka'}',
            kind: folder.contains('Subs')
                ? ReleaseMediaKind.subtitle
                : ReleaseMediaKind.audio,
          ),
      ],
    );
    final results = <String, (String?, String?, TrackRole?)>{};
    for (final file in index.files) {
      final track = _parse(
        kind: file.kind == ReleaseMediaKind.subtitle ? sub : TrackKind.audio,
        file: file.name,
        folders: file.folderSegments,
      );
      expect(track.source.value, TrackSource.external);
      results[file.relativeDirectory] = (
        track.language.value,
        track.studio.value,
        track.role.value,
      );
    }
    expect(results, cases);
  });
}
