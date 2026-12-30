import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../data/services/media_parser/media_text.dart';
import '../../data/services/media_parser/track_language.dart';
import '../../data/services/preferences_store.dart';
import '../../data/services/release_media_index.dart';
import '../../data/services/track_label_parser.dart';
import 'playback_types.dart';

/// Explicit per-title choices, independent of mpv's automatic track changes.
/// Metadata survives reordered track IDs between episodes. Missing choices are
/// left pending, so a later external-track discovery can still restore them.
class AnimeTrackPreferences {
  AnimeTrackPreferences(SharedPreferences prefs)
    : _store = PreferencesStore(prefs);

  final PreferencesStore _store;

  Future<bool> saveTrack(int animeId, PlaybackTrack track, int index) => save(
    animeId,
    track.kind.name,
    id: track.id,
    title: track.title,
    language: track.language,
    index: index,
    track: track,
  );

  Future<bool> save(
    int animeId,
    String kind, {
    required String id,
    required String? title,
    required String? language,
    required int index,
    PlaybackTrack? track,
  }) => _store.writeAnimeTrackPreference(
    animeId,
    kind,
    jsonEncode({
      // URI and inline tracks can use a path or the entire subtitle as ID.
      'id':
          track?.source == PlaybackTrackSource.uri ||
              track?.source == PlaybackTrackSource.data
          ? null
          : id,
      'title': _normalize(title),
      'language': language,
      'index': index,
      if (track != null && !track.isAuto && !track.isOff) ..._identity(track),
    }),
  );

  int? match(
    int animeId,
    String kind,
    List<({String id, String? title, String? language})> tracks,
  ) => matchTracks(animeId, kind, [
    for (final t in tracks)
      if (kind == 'audio')
        PlaybackAudioTrack(t.id, t.title, t.language)
      else
        PlaybackSubtitleTrack(t.id, t.title, t.language),
  ]);

  int? matchTracks(int animeId, String kind, List<PlaybackTrack> tracks) {
    final raw = _store.readAnimeTrackPreference(animeId, kind);
    if (raw == null) return null;
    try {
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      final id = saved['id'] as String?;
      if (id == 'auto' || id == 'no') {
        final index = tracks.indexWhere((t) => t.id == id);
        return index < 0 ? null : index;
      }
      final title = _normalize(saved['title'] as String?);
      if (saved.containsKey('source')) {
        return _matchIdentity(saved, title, tracks);
      }
      final language = _language(saved['language'] as String?);
      final candidates = <int>[];
      for (var i = 0; i < tracks.length; i++) {
        final track = tracks[i];
        if (track.id == 'auto' || track.id == 'no') continue;
        if (title != null && _normalize(track.title) != title) continue;
        if (language != null && _language(track.language) != language) continue;
        candidates.add(i);
      }
      if (candidates.isEmpty) return null;
      if (title != null || language != null) {
        if (candidates.length == 1) return candidates.single;
        // Preserve the slot when several tracks have identical metadata.
        if (candidates.contains(saved['index'])) return saved['index'] as int;
        return null;
      }
      // With no metadata, only the same slot/ID is a defensible fallback.
      final slot = saved['index'];
      if (slot is int && candidates.contains(slot) && tracks[slot].id == id) {
        return slot;
      }
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
    return null;
  }

  static String? _language(String? value) {
    final code = value?.trim().toLowerCase();
    if (code == null || code.isEmpty) return null;
    return TrackLanguage.canonical(code) ?? code;
  }

  // Persist semantic fields only. Neither paths, raw parser inputs nor
  // episode-specific engine identifiers are part of the semantic match.
  static Map<String, String?> _identity(PlaybackTrack track) {
    final label = track.resolvedLabel;
    final studio = label.studio.value;
    final words = studio == null
        ? null
        : MediaText.parse(studio).tokens.map((t) => t.normalized).toList();
    if (words != null &&
        words.length > 1 &&
        (words.first == 'studio' || words.first == 'студия')) {
      words.removeAt(0);
    }
    return {
      'source': track.isExternal ? 'external' : 'embedded',
      'studio': words?.join(' '),
      'role': label.role.value?.name,
      'code': label.language.value ?? _language(track.language),
      'flags': [
        for (final flag in const [
          TrackFlag.commentary,
          TrackFlag.audioDescription,
          TrackFlag.forced,
          TrackFlag.sdh,
          TrackFlag.karaoke,
        ])
          if (label.flag(flag).value == true) flag.name,
      ].join(','),
    };
  }

  static int? _matchIdentity(
    Map<String, dynamic> saved,
    String? title,
    List<PlaybackTrack> tracks,
  ) {
    final candidates = <int>[];
    for (var i = 0; i < tracks.length; i++) {
      final track = tracks[i];
      if (track.isAuto || track.isOff) continue;
      final identity = _identity(track);
      if (identity.entries.any((e) => saved[e.key] != e.value)) continue;
      if (saved['studio'] == null &&
          saved['role'] == null &&
          title != null &&
          _normalize(track.title) != title) {
        continue;
      }
      candidates.add(i);
    }
    if (candidates.isEmpty) return null;
    if (title == null &&
        saved['studio'] == null &&
        saved['role'] == null &&
        saved['code'] == null &&
        saved['flags'] == '') {
      final slot = saved['index'];
      return slot is int &&
              candidates.contains(slot) &&
              tracks[slot].id == saved['id']
          ? slot
          : null;
    }
    if (candidates.length == 1) return candidates.single;
    final exact = candidates.where((i) => _normalize(tracks[i].title) == title);
    return exact.length == 1 ? exact.single : null;
  }

  static String? _normalize(String? title) {
    if (title == null || title.trim().isEmpty) return null;
    // External files often differ only in the episode number.
    final normalized = title
        .trim()
        .replaceAll('\\', '/')
        .split('/')
        .last
        .toLowerCase();
    const extensions = {
      ...releaseAudioExtensions,
      ...releaseSubtitleExtensions,
      'ssa',
      'vtt',
      'aac',
    };
    final dot = normalized.lastIndexOf('.');
    if (dot >= 0 && extensions.contains(normalized.substring(dot + 1))) {
      return normalized.replaceAll(RegExp(r'\d+'), '#');
    }
    return normalized;
  }
}
