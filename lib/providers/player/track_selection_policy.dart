import '../../data/services/media_parser/parse_field.dart';
import '../../data/services/media_parser/track_language.dart';
import '../../data/services/track_label_parser.dart';
import 'playback_types.dart';

/// Automatic selection only. An explicit per-title or in-session choice
/// bypasses these heuristics, including for commentary, Auto and Off.
abstract final class TrackSelectionPolicy {
  static List<String> _codes(String languages) => languages
      .toLowerCase()
      .split(',')
      .map((s) => TrackLanguage.canonical(s.trim()) ?? s.trim())
      .toSet()
      .toList();

  static bool _suitable(TrackLabel label) =>
      label.language.confidence != ParseConfidence.ambiguous &&
      label.role.confidence != ParseConfidence.ambiguous &&
      label.role.value != TrackRole.commentary &&
      label.role.value != TrackRole.audioDescription &&
      !const [
        TrackFlag.commentary,
        TrackFlag.audioDescription,
        TrackFlag.forced,
        TrackFlag.karaoke,
      ].any((flag) => label.flag(flag).value == true);

  static T? choose<T extends PlaybackTrack>({
    required List<T> tracks,
    required T? current,
    required String languages,
    required bool explicit,
    PlaybackAudioTrack? audio,
    String? preferredAudioLanguages,
  }) {
    final order = _codes(languages);
    final playing = audio?.resolvedLabel;
    final dub = const {
      TrackRole.dub,
      TrackRole.mvo,
      TrackRole.dvo,
      TrackRole.vo,
    }.contains(playing?.role.value);
    final signs =
        dub &&
        playing?.language.value != null &&
        playing!.language.value == _codes(preferredAudioLanguages ?? '').first;
    final coverage = signs
        ? TrackRole.signsSongs
        : playing?.role.value == TrackRole.original
        ? TrackRole.full
        : null;

    final needsAudio =
        tracks.isNotEmpty &&
        tracks.first is PlaybackAudioTrack &&
        !tracks.any((t) => !t.isExternal && !t.isAuto && !t.isOff);
    final active =
        current != null &&
        !current.isAuto &&
        !current.isOff &&
        tracks.contains(current);
    final candidates = <T>[];
    int? bestRank;
    for (final track in tracks) {
      if (track.isAuto || track.isOff) continue;
      final label = track.resolvedLabel;
      if (!_suitable(label)) continue;
      final language = label.language.value;
      final languageRank = language == null ? -1 : order.indexOf(language);
      if (explicit && languageRank < 0) continue;
      final matchesCoverage =
          coverage != null &&
          label.role.value == coverage &&
          (signs ? language == playing.language.value : languageRank >= 0);
      final isDefault =
          track.isDefault || label.flag(TrackFlag.defaultTrack).value == true;
      // Built-in language lists alone do not justify replacing an active
      // stream. An external-only audio release may have no active audio yet.
      if (!explicit && !matchesCoverage && !isDefault && !needsAudio) continue;
      if (!explicit && !matchesCoverage && active) continue;
      // Language takes precedence over coverage and the default flag.
      // Without an explicit list, compare coverage first.
      final preference = languageRank < 0 ? order.length : languageRank;
      final rank =
          (explicit
              ? preference * 4 + (matchesCoverage ? 0 : 2)
              : (matchesCoverage ? 0 : order.length + 1) * 2 + preference * 2) +
          (isDefault ? 0 : 1);
      if (bestRank == null || rank < bestRank) {
        bestRank = rank;
        candidates.clear();
      }
      if (rank == bestRank) candidates.add(track);
    }
    if (candidates.contains(current) || candidates.length != 1) return null;
    return candidates.single;
  }
}
