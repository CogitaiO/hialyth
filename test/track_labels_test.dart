import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/track_label_parser.dart';
import 'package:nekaido_pre/l10n/app_localizations_en.dart';
import 'package:nekaido_pre/presentation/player/widgets/track_labels.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/player_state.dart';

void main() {
  final l10n = AppLocalizationsEn();
  TrackLabels labels(PlaybackTrack track, {bool original = false}) {
    final metadata = switch (track) {
      PlaybackAudioTrack() => PlayerTrackMetadata.fromAudio(track),
      PlaybackSubtitleTrack() => PlayerTrackMetadata.fromSubtitle(
        track,
        fileCounters: {},
      ),
    };
    return TrackLabels(l10n, track, metadata, 4, originalNames: original);
  }

  test('audio roles are independent of language and source', () {
    for (final entry in {
      'Original': 'Original',
      'Дубляж': 'Dub',
      'MVO': 'Multi-voice translation',
      'DVO': 'Two-voice translation',
      'VO': 'Voice-over',
      'Commentary': 'Commentary',
      'Audio description': 'Audio description',
    }.entries) {
      final text = labels(
        PlaybackAudioTrack('1', entry.key, 'rus', codec: 'eac3'),
      );
      expect(text.title, entry.value);
      expect(text.detail, 'Russian · E-AC-3 · Embedded');
      expect(text.rawTitle, entry.key);
    }
    final bare = labels(const PlaybackAudioTrack('2', null, 'jpn'));
    expect(bare.title, 'Japanese');
    expect(bare.role, isNull);
    expect(bare.format, isNull);
    expect(bare.detail, 'Embedded');
  });

  test(
    'file labels and engine codecs coexist without inferring a container codec',
    () {
      PlaybackAudioTrack dub(String? codec) => PlaybackAudioTrack(
        '3',
        'Studio A',
        'ru',
        label: TrackLabelParser.parse(
          TrackLabelInput(
            kind: TrackKind.audio,
            externalBasename: 'Orbit 01.mka',
            folderSegments: ['RUS Sound', 'Studio A', 'MVO'],
          ),
        ),
        codec: codec,
        source: PlaybackTrackSource.attached,
      );
      expect(labels(dub(null)).format, isNull);
      final text = labels(dub('aac'));
      expect(text.title, 'Studio A · Multi-voice translation');
      expect(text.detail, 'Russian · AAC · External');
      expect(labels(dub('aac'), original: true).title, 'Orbit 01.mka');
    },
  );

  test('subtitle coverage keeps simultaneous flags and default marker', () {
    final text = labels(
      const PlaybackSubtitleTrack(
        '1',
        'Полные Forced SDH Commentary Karaoke',
        'eng',
        isDefault: true,
        codec: 'subrip',
      ),
    );
    expect(text.role, 'Full subtitles');
    expect(text.flags, ['Forced', 'SDH', 'Karaoke', 'Commentary', 'Default']);
    expect(text.detail, 'English · SRT · Embedded');
  });

  test('ambiguous and tentative fields stay visible as uncertain', () {
    final conflict = labels(
      const PlaybackSubtitleTrack('1', 'English Full Signs', 'rus'),
    );
    expect(conflict.language, 'English / Russian · Uncertain');
    expect(conflict.role, 'Uncertain');
    expect(conflict.rawTitle, 'English Full Signs');
    expect(
      labels(const PlaybackAudioTrack('2', 'Orbit Dub', 'ru')).studio,
      'Orbit · Uncertain',
    );
    expect(
      labels(const PlaybackAudioTrack('2', 'Orbit Dub', 'ru')).title,
      'Orbit · Uncertain · Dub',
    );
    expect(
      labels(const PlaybackAudioTrack('3', null, 'mul')).language,
      'Multiple languages',
    );
    expect(labels(const PlaybackAudioTrack('4', null, 'und')).title, 'Track 4');
  });

  test('mix names distinguish tracks in one language without repeating language tags', () {
    for (final name in ['Stereo', '5.1', 'Atmos']) {
      final text = labels(PlaybackAudioTrack('1', name, 'eng'));
      expect(text.title, name);
      expect(text.detail, 'English · Embedded');
    }
    for (final tag in ['en', 'eng', 'English']) {
      final text = labels(PlaybackAudioTrack('1', tag, 'eng'));
      expect(text.title, 'English');
      expect(text.detail, 'Embedded');
    }
  });
}
