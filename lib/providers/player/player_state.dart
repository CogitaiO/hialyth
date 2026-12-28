import '../../data/services/aniskip_service.dart';
import 'playback_types.dart';

/// Immutable state for the currently loaded playback session.
class PlayerPlaybackState {
  const PlayerPlaybackState({
    this.animeId,
    this.videoPath,
    this.playlist = const [],
    this.windowTitle,
    this.sessionId = 0,
    this.isPlaying = false,
    this.isLoading = false,
    this.errorCode,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.playbackSpeed = 1.0,
    this.isVideoCompleted = false,
    this.isPlaybackConfirmed = false,
    this.progressSaveFailed = false,
    this.skipIntervals = const [],
    this.activeSkip,
  });

  final int? animeId;
  final String? videoPath;
  final List<String> playlist;
  final String? windowTitle;
  final int sessionId;
  final bool isPlaying;
  final bool isLoading;
  final String? errorCode;
  final Duration position;
  final Duration duration;
  final double playbackSpeed;
  final bool isVideoCompleted;
  final bool isPlaybackConfirmed;
  final bool progressSaveFailed;
  final List<SkipInterval> skipIntervals;
  final SkipInterval? activeSkip;

  PlayerPlaybackState copyWith({
    int? animeId,
    String? videoPath,
    List<String>? playlist,
    String? windowTitle,
    int? sessionId,
    bool? isPlaying,
    bool? isLoading,
    String? errorCode,
    bool clearError = false,
    Duration? position,
    Duration? duration,
    double? playbackSpeed,
    bool? isVideoCompleted,
    bool? isPlaybackConfirmed,
    bool? progressSaveFailed,
    List<SkipInterval>? skipIntervals,
    SkipInterval? activeSkip,
    bool clearActiveSkip = false,
  }) {
    return PlayerPlaybackState(
      animeId: animeId ?? this.animeId,
      videoPath: videoPath ?? this.videoPath,
      playlist: playlist ?? this.playlist,
      windowTitle: windowTitle ?? this.windowTitle,
      sessionId: sessionId ?? this.sessionId,
      isPlaying: isPlaying ?? this.isPlaying,
      isLoading: isLoading ?? this.isLoading,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      position: position ?? this.position,
      duration: duration ?? this.duration,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      isVideoCompleted: isVideoCompleted ?? this.isVideoCompleted,
      isPlaybackConfirmed: isPlaybackConfirmed ?? this.isPlaybackConfirmed,
      progressSaveFailed: progressSaveFailed ?? this.progressSaveFailed,
      skipIntervals: skipIntervals ?? this.skipIntervals,
      activeSkip: clearActiveSkip ? null : (activeSkip ?? this.activeSkip),
    );
  }
}

/// Window and overlay state that is independent from media playback.
class PlayerUiState {
  const PlayerUiState({
    this.isFullscreen = false,
    this.isUiVisible = true,
    this.isPiP = false,
    this.isSidebarOpen = false,
    this.scrubPosition,
  });

  final bool isFullscreen;
  final bool isUiVisible;
  final bool isPiP;
  final bool isSidebarOpen;
  final Duration? scrubPosition;

  PlayerUiState copyWith({
    bool? isFullscreen,
    bool? isUiVisible,
    bool? isPiP,
    bool? isSidebarOpen,
    Duration? scrubPosition,
    bool clearScrubPosition = false,
  }) {
    return PlayerUiState(
      isFullscreen: isFullscreen ?? this.isFullscreen,
      isUiVisible: isUiVisible ?? this.isUiVisible,
      isPiP: isPiP ?? this.isPiP,
      isSidebarOpen: isSidebarOpen ?? this.isSidebarOpen,
      scrubPosition: clearScrubPosition
          ? null
          : (scrubPosition ?? this.scrubPosition),
    );
  }
}

/// Audio, subtitle and volume state owned by Hialyth.
class PlayerTracksState {
  const PlayerTracksState({
    this.volume = 100.0,
    this.audioTracks = const [],
    this.subtitleTracks = const [],
    this.currentAudio,
    this.currentSubtitle,
    this.externalSubsMap = const {},
  });

  final double volume;
  final List<PlaybackAudioTrack> audioTracks;
  final List<PlaybackSubtitleTrack> subtitleTracks;
  final PlaybackAudioTrack? currentAudio;
  final PlaybackSubtitleTrack? currentSubtitle;
  final Map<String, List<String>> externalSubsMap;

  PlayerTracksState copyWith({
    double? volume,
    List<PlaybackAudioTrack>? audioTracks,
    List<PlaybackSubtitleTrack>? subtitleTracks,
    PlaybackAudioTrack? currentAudio,
    PlaybackSubtitleTrack? currentSubtitle,
    Map<String, List<String>>? externalSubsMap,
  }) {
    return PlayerTracksState(
      volume: volume ?? this.volume,
      audioTracks: audioTracks ?? this.audioTracks,
      subtitleTracks: subtitleTracks ?? this.subtitleTracks,
      currentAudio: currentAudio ?? this.currentAudio,
      currentSubtitle: currentSubtitle ?? this.currentSubtitle,
      externalSubsMap: externalSubsMap ?? this.externalSubsMap,
    );
  }
}

/// Track type used by the player track selector.
enum PlayerTrackKind { audio, subtitle }

/// Stable language/title/release metadata exposed to the track selector UI.
///
/// Raw [title] and [language] stay independent; release metadata comes from
/// sibling external-subtitle folders when it is available.
class PlayerTrackMetadata {
  const PlayerTrackMetadata({
    required this.kind,
    required this.id,
    this.title,
    this.language,
    this.release,
  });

  final PlayerTrackKind kind;
  final String id;
  final String? title;
  final String? language;
  final String? release;

  bool get isAuto => id == 'auto';
  bool get isOff => id == 'no';

  String? get languageLabel => PlayerTrackLanguage.label(language);

  factory PlayerTrackMetadata.fromAudio(PlaybackAudioTrack track) =>
      PlayerTrackMetadata(
        kind: PlayerTrackKind.audio,
        id: track.id,
        title: _clean(track.title),
        language: _clean(track.language),
      );

  factory PlayerTrackMetadata.fromSubtitle(
    PlaybackSubtitleTrack track, {
    Map<String, List<String>> externalSubsMap = const {},
    required Map<String, int> fileCounters,
  }) {
    final rawTitle = _clean(track.title);
    final base = rawTitle == null ? null : _baseName(rawTitle);
    String? release;
    if (base != null && _isSubtitleFile(base)) {
      final studios = externalSubsMap[base] ?? externalSubsMap[rawTitle!];
      if (studios != null && studios.isNotEmpty) {
        final count = fileCounters[base] ?? 0;
        final index = count < studios.length ? count : studios.length - 1;
        release = _clean(studios[index]);
        fileCounters[base] = count + 1;
      }
    }
    return PlayerTrackMetadata(
      kind: PlayerTrackKind.subtitle,
      id: track.id,
      title: rawTitle,
      language: _clean(track.language),
      release: release,
    );
  }

  static List<PlayerTrackMetadata> resolveAudio(
    List<PlaybackAudioTrack> tracks,
  ) => [for (final track in tracks) PlayerTrackMetadata.fromAudio(track)];

  static List<PlayerTrackMetadata> resolveSubtitles(
    List<PlaybackSubtitleTrack> tracks, {
    Map<String, List<String>> externalSubsMap = const {},
  }) {
    final fileCounters = <String, int>{};
    return [
      for (final track in tracks)
        PlayerTrackMetadata.fromSubtitle(
          track,
          externalSubsMap: externalSubsMap,
          fileCounters: fileCounters,
        ),
    ];
  }

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    return slash < 0 ? normalized : normalized.substring(slash + 1);
  }

  static bool _isSubtitleFile(String name) =>
      RegExp(r'\.(ass|ssa|srt|vtt|sub)$', caseSensitive: false).hasMatch(name);
}

/// Maps ISO language codes to readable language names.
abstract final class PlayerTrackLanguage {
  static const Map<String, String> _names = {
    'ar': 'Arabic',
    'ara': 'Arabic',
    'bn': 'Bengali',
    'ben': 'Bengali',
    'cs': 'Czech',
    'ces': 'Czech',
    'cze': 'Czech',
    'da': 'Danish',
    'dan': 'Danish',
    'de': 'German',
    'deu': 'German',
    'ger': 'German',
    'el': 'Greek',
    'ell': 'Greek',
    'gre': 'Greek',
    'en': 'English',
    'eng': 'English',
    'es': 'Spanish',
    'spa': 'Spanish',
    'fi': 'Finnish',
    'fin': 'Finnish',
    'fr': 'French',
    'fra': 'French',
    'fre': 'French',
    'he': 'Hebrew',
    'heb': 'Hebrew',
    'hi': 'Hindi',
    'hin': 'Hindi',
    'hu': 'Hungarian',
    'hun': 'Hungarian',
    'id': 'Indonesian',
    'ind': 'Indonesian',
    'it': 'Italian',
    'ita': 'Italian',
    'ja': 'Japanese',
    'jpn': 'Japanese',
    'jp': 'Japanese',
    'ko': 'Korean',
    'kor': 'Korean',
    'kr': 'Korean',
    'nl': 'Dutch',
    'nld': 'Dutch',
    'dut': 'Dutch',
    'no': 'Norwegian',
    'nor': 'Norwegian',
    'nb': 'Norwegian',
    'nob': 'Norwegian',
    'pl': 'Polish',
    'pol': 'Polish',
    'pt': 'Portuguese',
    'por': 'Portuguese',
    'ro': 'Romanian',
    'ron': 'Romanian',
    'rum': 'Romanian',
    'ru': 'Russian',
    'rus': 'Russian',
    'sv': 'Swedish',
    'swe': 'Swedish',
    'th': 'Thai',
    'tha': 'Thai',
    'tr': 'Turkish',
    'tur': 'Turkish',
    'uk': 'Ukrainian',
    'ukr': 'Ukrainian',
    'vi': 'Vietnamese',
    'vie': 'Vietnamese',
    'zh': 'Chinese',
    'zho': 'Chinese',
    'chi': 'Chinese',
    'cn': 'Chinese',
  };

  static const Set<String> _ignored = {
    'und',
    'unk',
    'unknown',
    'mul',
    'mis',
    'zxx',
  };

  static String? label(String? code) {
    final raw = code?.trim();
    if (raw == null || raw.isEmpty) return null;
    final normalized = raw.toLowerCase().replaceAll('_', '-');
    final token = normalized.split('-').first;
    if (_ignored.contains(normalized) || _ignored.contains(token)) {
      return null;
    }
    final mapped = _names[token] ?? _names[normalized];
    if (mapped != null) return mapped;
    if (raw.length <= 3) return raw.toUpperCase();
    return raw;
  }
}

/// Aggregate state exposed to the player UI.
///
/// The flat getters keep the existing widget API stable while the state is
/// internally split into cohesive groups. UI call sites can gradually switch
/// to reading [playback], [ui] and [tracks] directly.
class AppPlayerState {
  const AppPlayerState({
    this.playback = const PlayerPlaybackState(),
    this.ui = const PlayerUiState(),
    this.tracks = const PlayerTracksState(),
  });

  final PlayerPlaybackState playback;
  final PlayerUiState ui;
  final PlayerTracksState tracks;

  int? get animeId => playback.animeId;
  String? get videoPath => playback.videoPath;
  List<String> get playlist => playback.playlist;
  String? get windowTitle => playback.windowTitle;
  bool get isPlaying => playback.isPlaying;
  bool get isLoading => playback.isLoading;
  String? get errorCode => playback.errorCode;
  Duration get position => playback.position;
  Duration get duration => playback.duration;
  double get playbackSpeed => playback.playbackSpeed;
  bool get isVideoCompleted => playback.isVideoCompleted;
  bool get isPlaybackConfirmed => playback.isPlaybackConfirmed;
  bool get progressSaveFailed => playback.progressSaveFailed;
  List<SkipInterval> get skipIntervals => playback.skipIntervals;
  SkipInterval? get activeSkip => playback.activeSkip;

  bool get isFullscreen => ui.isFullscreen;
  bool get isUiVisible => ui.isUiVisible;
  bool get isPiP => ui.isPiP;
  bool get isSidebarOpen => ui.isSidebarOpen;

  double get volume => tracks.volume;
  List<PlaybackAudioTrack> get audioTracks => tracks.audioTracks;
  List<PlaybackSubtitleTrack> get subtitleTracks => tracks.subtitleTracks;
  PlaybackAudioTrack? get currentAudio => tracks.currentAudio;
  PlaybackSubtitleTrack? get currentSubtitle => tracks.currentSubtitle;
  Map<String, List<String>> get externalSubsMap => tracks.externalSubsMap;

  AppPlayerState copyWith({
    PlayerPlaybackState? playback,
    PlayerUiState? ui,
    PlayerTracksState? tracks,
  }) {
    return AppPlayerState(
      playback: playback ?? this.playback,
      ui: ui ?? this.ui,
      tracks: tracks ?? this.tracks,
    );
  }
}
