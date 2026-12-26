import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/aniskip_service.dart';
import 'package:nekaido_pre/providers/player/playback_types.dart';
import 'package:nekaido_pre/providers/player/player_state.dart';

void main() {
  group('AppPlayerState', () {
    test('starts with playback, UI and track defaults', () {
      const state = AppPlayerState();

      expect(state.animeId, isNull);
      expect(state.videoPath, isNull);
      expect(state.playlist, isEmpty);
      expect(state.isPlaying, isFalse);
      expect(state.position, Duration.zero);
      expect(state.duration, Duration.zero);
      expect(state.playbackSpeed, 1.0);
      expect(state.isVideoCompleted, isFalse);

      expect(state.isFullscreen, isFalse);
      expect(state.isUiVisible, isTrue);
      expect(state.isPiP, isFalse);
      expect(state.isSidebarOpen, isFalse);

      expect(state.volume, 100.0);
      expect(state.audioTracks, isEmpty);
      expect(state.subtitleTracks, isEmpty);
      expect(state.currentAudio, isNull);
      expect(state.currentSubtitle, isNull);
      expect(state.externalSubsMap, isEmpty);
    });

    test('updates only the selected state group', () {
      const state = AppPlayerState();

      final updated = state.copyWith(
        playback: state.playback.copyWith(
          animeId: 7,
          videoPath: '/anime/7/01.mkv',
          playlist: const ['/anime/7/01.mkv', '/anime/7/02.mkv'],
          position: const Duration(seconds: 42),
          duration: const Duration(minutes: 24),
          isPlaying: true,
          playbackSpeed: 1.25,
        ),
        ui: state.ui.copyWith(isUiVisible: false, isSidebarOpen: true),
        tracks: state.tracks.copyWith(
          volume: 65,
          audioTracks: const [PlaybackAudioTrack('jpn', null, null)],
          subtitleTracks: const [PlaybackSubtitleTrack('rus', null, null)],
        ),
      );

      expect(updated.animeId, 7);
      expect(updated.videoPath, '/anime/7/01.mkv');
      expect(updated.playlist, ['/anime/7/01.mkv', '/anime/7/02.mkv']);
      expect(updated.position, const Duration(seconds: 42));
      expect(updated.duration, const Duration(minutes: 24));
      expect(updated.isPlaying, isTrue);
      expect(updated.playbackSpeed, 1.25);

      expect(updated.isUiVisible, isFalse);
      expect(updated.isSidebarOpen, isTrue);
      expect(updated.isPiP, isFalse);

      expect(updated.volume, 65);
      expect(
        updated.audioTracks,
        const [PlaybackAudioTrack('jpn', null, null)],
      );
      expect(
        updated.subtitleTracks,
        const [PlaybackSubtitleTrack('rus', null, null)],
      );
    });

    test('keeps flat getters in sync with grouped state', () {
      final skip = SkipInterval(type: 'op', startTime: 10, endTime: 90);
      final playback = PlayerPlaybackState(
        animeId: 3,
        videoPath: '/anime/3/02.mkv',
        windowTitle: 'Test Anime',
        isPlaying: true,
        skipIntervals: [skip],
        activeSkip: skip,
      );
      const ui = PlayerUiState(isFullscreen: true, isPiP: true);
      const tracks = PlayerTracksState(
        volume: 55,
        externalSubsMap: {
          '02.ass': ['Надписи'],
        },
      );

      final state = AppPlayerState(playback: playback, ui: ui, tracks: tracks);

      expect(state.animeId, 3);
      expect(state.videoPath, '/anime/3/02.mkv');
      expect(state.windowTitle, 'Test Anime');
      expect(state.isPlaying, isTrue);
      expect(state.skipIntervals, [skip]);
      expect(state.activeSkip, skip);
      expect(state.isFullscreen, isTrue);
      expect(state.isPiP, isTrue);
      expect(state.volume, 55);
      expect(state.externalSubsMap, {
        '02.ass': ['Надписи'],
      });
    });

    test('clearActiveSkip removes the active interval', () {
      final skip = SkipInterval(type: 'ed', startTime: 1300, endTime: 1380);
      final state = AppPlayerState(
        playback: PlayerPlaybackState(activeSkip: skip),
      );

      final cleared = state.copyWith(
        playback: state.playback.copyWith(clearActiveSkip: true),
      );

      expect(cleared.activeSkip, isNull);
    });
  });

  group('PlayerTrackMetadata', () {
    test('keeps language and title metadata separate', () {
      final audio = PlayerTrackMetadata.fromAudio(
        const PlaybackAudioTrack('2', 'Crunchyroll Dub', 'eng'),
      );
      expect(audio.kind, PlayerTrackKind.audio);
      expect(audio.title, 'Crunchyroll Dub');
      expect(audio.language, 'eng');
      expect(audio.languageLabel, 'English');
      expect(audio.release, isNull);

      final bare = PlayerTrackMetadata.fromAudio(
        const PlaybackAudioTrack('3', null, null),
      );
      expect(bare.title, isNull);
      expect(bare.language, isNull);
      expect(bare.languageLabel, isNull);
    });

    test('resolves external subtitle release metadata and duplicates', () {
      final resolved = PlayerTrackMetadata.resolveSubtitles(
        const [
          PlaybackSubtitleTrack('s1', '02.ass', 'rus'),
          PlaybackSubtitleTrack('s2', '02.ass', 'rus'),
          PlaybackSubtitleTrack('s3', 'Signs.ass', null),
          PlaybackSubtitleTrack('s4', '03.srt', 'eng'),
        ],
        externalSubsMap: const {
          '02.ass': ['Crunchyroll', 'Надписи'],
          'Signs.ass': ['Signs / Songs'],
        },
      );

      expect(resolved.map((track) => track.release).toList(), [
        'Crunchyroll',
        'Надписи',
        'Signs / Songs',
        null,
      ]);
      expect(resolved[0].title, '02.ass');
      expect(resolved[0].language, 'rus');
      expect(resolved[0].languageLabel, 'Russian');
      expect(resolved[2].languageLabel, isNull);
      expect(resolved[3].languageLabel, 'English');
    });

    test('maps common ISO codes and hides undetermined languages', () {
      expect(PlayerTrackLanguage.label('jpn'), 'Japanese');
      expect(PlayerTrackLanguage.label('ru'), 'Russian');
      expect(PlayerTrackLanguage.label('pt-BR'), 'Portuguese');
      expect(PlayerTrackLanguage.label('und'), isNull);
      expect(PlayerTrackLanguage.label('  '), isNull);
      expect(PlayerTrackLanguage.label('xyz'), 'XYZ');
    });
  });
}
