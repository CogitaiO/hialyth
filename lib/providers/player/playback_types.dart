/// Own playback-track types. These types deliberately contain no media_kit
/// references so state, controls and tests can run without the playback engine.
enum PlaybackTrackSource { embedded, uri, data, attached }

/// A matched file, not yet a playable track. Only the backend can assign
/// a selectable ID after inspecting the active media's tracks.
final class PlaybackExternalTrack {
  const PlaybackExternalTrack({
    required this.location,
    required this.audio,
    required this.title,
    this.language,
  });

  final String location;
  final bool audio;
  final String title;
  final String? language;
}

enum PlaybackLogLevel { verbose, info, warning, error, fatal }

enum PlaybackFailure { unsupported, open, timeout, unknown }

class PlaybackException implements Exception {
  const PlaybackException(this.failure, this.message, {this.cause});

  factory PlaybackException.unsupported(String operation) => PlaybackException(
    PlaybackFailure.unsupported,
    'Playback operation unsupported: $operation',
  );

  final PlaybackFailure failure;
  final String message;
  final Object? cause;

  @override
  String toString() =>
      'PlaybackException(${failure.name}): $message${cause == null ? '' : ' ($cause)'}';
}

class PlaybackAudioTrack {
  const PlaybackAudioTrack(
    this.id,
    this.title,
    this.language, {
    this.source = PlaybackTrackSource.embedded,
  });

  const PlaybackAudioTrack.auto() : this('auto', null, null);

  const PlaybackAudioTrack.no() : this('no', null, null);

  final String id;
  final String? title;
  final String? language;
  final PlaybackTrackSource source;

  bool get isAuto => id == 'auto';

  bool get isOff => id == 'no';

  bool get isExternal => source != PlaybackTrackSource.embedded;

  @override
  bool operator ==(Object other) =>
      other is PlaybackAudioTrack && id == other.id && source == other.source;

  @override
  int get hashCode => Object.hash(id, source);

  @override
  String toString() =>
      'PlaybackAudioTrack($id, title: $title, language: $language)';
}

class PlaybackSubtitleTrack {
  const PlaybackSubtitleTrack(
    this.id,
    this.title,
    this.language, {
    this.source = PlaybackTrackSource.embedded,
  });

  const PlaybackSubtitleTrack.auto() : this('auto', null, null);

  const PlaybackSubtitleTrack.no() : this('no', null, null);

  final String id;
  final String? title;
  final String? language;
  final PlaybackTrackSource source;

  bool get isAuto => id == 'auto';

  bool get isOff => id == 'no';

  bool get isExternal => source != PlaybackTrackSource.embedded;

  @override
  bool operator ==(Object other) =>
      other is PlaybackSubtitleTrack &&
      id == other.id &&
      source == other.source;

  @override
  int get hashCode => Object.hash(id, source);

  @override
  String toString() =>
      'PlaybackSubtitleTrack($id, title: $title, language: $language)';
}

class PlaybackTracks {
  const PlaybackTracks({
    this.audio = const [PlaybackAudioTrack.auto(), PlaybackAudioTrack.no()],
    this.subtitle = const [
      PlaybackSubtitleTrack.auto(),
      PlaybackSubtitleTrack.no(),
    ],
  });

  final List<PlaybackAudioTrack> audio;
  final List<PlaybackSubtitleTrack> subtitle;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PlaybackTracks) return false;
    if (audio.length != other.audio.length ||
        subtitle.length != other.subtitle.length) {
      return false;
    }
    for (var i = 0; i < audio.length; i++) {
      if (audio[i] != other.audio[i]) return false;
    }
    for (var i = 0; i < subtitle.length; i++) {
      if (subtitle[i] != other.subtitle[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(audio), Object.hashAll(subtitle));
}

class PlaybackTrackSelection {
  const PlaybackTrackSelection({
    this.audio = const PlaybackAudioTrack.auto(),
    this.subtitle = const PlaybackSubtitleTrack.auto(),
  });

  final PlaybackAudioTrack audio;
  final PlaybackSubtitleTrack subtitle;

  @override
  bool operator ==(Object other) =>
      other is PlaybackTrackSelection &&
      audio == other.audio &&
      subtitle == other.subtitle;

  @override
  int get hashCode => Object.hash(audio, subtitle);
}

class PlaybackLogEvent {
  const PlaybackLogEvent({
    required this.prefix,
    required this.level,
    required this.text,
  });

  final String prefix;
  final PlaybackLogLevel level;
  final String text;
}
