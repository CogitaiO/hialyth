import 'playback_types.dart';
import 'playback_video.dart';

/// Boundary between Hialyth's player/session logic and a concrete playback
/// engine. Shared state, controls and tests depend only on this interface and
/// the Hialyth-owned types in `playback_types.dart`.
///
/// Optional configuration operations may throw
/// `PlaybackException.unsupported` when a backend cannot implement them; the
/// notifier logs and ignores that failure without breaking core playback.
abstract interface class PlaybackBackend {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Future<Duration> get currentDuration;
  Stream<bool> get playingStream;
  Stream<double> get volumeStream;
  Stream<PlaybackTracks> get tracksStream;
  Stream<PlaybackTrackSelection> get trackStream;
  Stream<bool> get completedStream;
  Stream<PlaybackLogEvent> get logStream;
  Stream<List<String>> get subtitleStream;
  List<String> get currentSubtitleLines;

  void initialize({
    required double volume,
    required String audioLanguages,
    required String subtitleLanguages,
  });

  /// Applies language preferences to the underlying engine.
  ///
  /// Optional: a backend may throw `PlaybackException.unsupported`.
  void configureLanguages({
    required String audioLanguage,
    required String subtitleLanguage,
  });

  /// Clears explicit track choices before opening a new media item.
  ///
  /// Optional: a backend may throw `PlaybackException.unsupported`.
  void resetTrackSelection();

  /// Configures discovery of external audio/subtitle files and fonts.
  ///
  /// Optional: a backend may throw `PlaybackException.unsupported`.
  void configureExternalMedia({
    required List<String> audioDirectories,
    required List<String> subtitleDirectories,
    String? fontsDirectory,
  });

  /// Adjusts subtitle placement while player chrome is shown or hidden.
  ///
  /// Optional: a backend may throw `PlaybackException.unsupported`.
  void setSubtitlesPosition({required bool controlsVisible});

  PlaybackVideoOutput createVideoOutput(PlaybackVideoConfig config);
  Future<void> open(String path);
  Future<void> pause();
  Future<void> play();
  Future<void> playOrPause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setRate(double rate);
  Future<void> setAudioTrack(PlaybackAudioTrack track);
  Future<void> setSubtitleTrack(PlaybackSubtitleTrack track);

  /// Waits for the opened file's duration; returns null only on cancellation.
  Future<Duration?> waitForDuration({Future<void>? cancelled});
  Future<void> dispose();
}
