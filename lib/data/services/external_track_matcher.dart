import 'anime_filename_parser.dart';
import 'media_parser/media_text.dart';
import 'media_parser/parse_field.dart';
import 'release_media_index.dart';
import 'track_label_parser.dart';

enum TrackMatchStatus { matched, manual, rejected }

/// Stable decision codes. Only [TrackMatchStatus.matched] permits automatic
/// attachment. The order of matching rules is also their display priority.
enum TrackMatchReason {
  exactStem('exactStem', TrackMatchStatus.matched),
  trackSuffix('trackSuffix', TrackMatchStatus.matched),
  episodeIdentity('episodeIdentity', TrackMatchStatus.matched),
  directoryEpisode('directoryEpisode', TrackMatchStatus.matched),
  ambiguousName('ambiguousName', TrackMatchStatus.manual),
  ambiguousDirectory('ambiguousDirectory', TrackMatchStatus.manual),
  multipleVideos('multipleVideos', TrackMatchStatus.manual),
  missingSeason('missingSeason', TrackMatchStatus.manual),
  unknownSuffix('unknownSuffix', TrackMatchStatus.manual),
  insufficientEvidence('insufficientEvidence', TrackMatchStatus.manual),
  differentDirectory('differentDirectory', TrackMatchStatus.rejected),
  differentTitle('differentTitle', TrackMatchStatus.rejected),
  differentSeason('differentSeason', TrackMatchStatus.rejected),
  differentEpisode('differentEpisode', TrackMatchStatus.rejected),
  differentSpecial('differentSpecial', TrackMatchStatus.rejected),
  differentYear('differentYear', TrackMatchStatus.rejected),
  differentRevision('differentRevision', TrackMatchStatus.rejected),
  otherVideo('otherVideo', TrackMatchStatus.rejected);

  const TrackMatchReason(this.code, this.status);
  final String code;
  final TrackMatchStatus status;
}

TrackKind _kind(ReleaseMediaFile file) =>
    file.kind == ReleaseMediaKind.audio ? TrackKind.audio : TrackKind.subtitle;

final class ExternalTrackMatch {
  ExternalTrackMatch._(this.file, this.reason, this._stem);

  final ReleaseMediaFile file;
  final TrackMatchReason reason;
  final String _stem;

  /// Parse only labels requested by the caller. Language or studio confidence
  /// never changes which episode owns a track.
  late final TrackLabel label = TrackLabelParser.parse(
    TrackLabelInput(
      kind: _kind(file),
      externalBasename: file.name,
      videoStem: _stem,
      folderSegments: file.folderSegments,
    ),
  );
}

final class ExternalTrackMatches {
  ExternalTrackMatches._(List<ExternalTrackMatch> entries, this._outside)
    : matched = _select(entries, TrackMatchStatus.matched),
      manual = _select(entries, TrackMatchStatus.manual),
      _rejected = _select(entries, TrackMatchStatus.rejected);

  final List<ExternalTrackMatch> matched;
  final List<ExternalTrackMatch> manual;
  final List<ExternalTrackMatch> _rejected;
  final Iterable<ExternalTrackMatch> _outside;
  late final List<ExternalTrackMatch> rejected = List.unmodifiable([
    ..._rejected,
    ..._outside,
  ]);

  static List<ExternalTrackMatch> _select(
    List<ExternalTrackMatch> entries,
    TrackMatchStatus status,
  ) => List.unmodifiable(entries.where((item) => item.reason.status == status));
}

typedef _Candidate = (ReleaseMediaFile, _Name);

/// One matcher per complete release index. All lookups use relative names;
/// the opaque location is retained for playback, never opened or rewritten.
final class ExternalTrackMatcher {
  ExternalTrackMatcher(ReleaseMediaIndex index) {
    for (final file in index.ofKind(ReleaseMediaKind.video)) {
      final scope = _directories.putIfAbsent(
        file.relativeDirectory,
        () => _Directory(file.folderSegments),
      );
      scope.videos[file] = _name(file.stem);
    }
    for (final scope in _directories.values) {
      scope.prepare();
    }
    // Resolve the strongest possible stem once, after all videos are known.
    // Reusing the index for the next episode must not retokenize every file.
    for (final file in index.files) {
      if (file.kind != ReleaseMediaKind.audio &&
          file.kind != ReleaseMediaKind.subtitle) {
        continue;
      }
      final scope = _owner(file);
      var stem = file.stem;
      if (scope?.stems.containsKey(stem.toLowerCase()) != true) {
        for (final shorter in TrackLabelParser.stemsWithoutTrackSuffix(
          stem,
          _kind(file),
        )) {
          stem = shorter;
          if (scope?.stems.containsKey(stem.toLowerCase()) == true) break;
        }
      }
      (scope?.tracks ?? _shared).add((file, _name(stem)));
    }
  }

  final _directories = <String, _Directory>{};
  final _shared = <_Candidate>[];
  final _names = <String, _Name>{};
  _Name _name(String stem) => _names.putIfAbsent(stem, () => _Name(stem));

  ExternalTrackMatches match(ReleaseMediaFile video) {
    final directory = video.relativeDirectory;
    final scope = _directories[directory];
    final target = scope?.videos[video];
    if (scope == null || target == null) {
      return ExternalTrackMatches._([], const []);
    }
    final entries = <ExternalTrackMatch>[];
    for (final (file, track) in scope.tracks) {
      final reason = scope.decide(target, track, file, track.stem == file.stem);
      entries.add(ExternalTrackMatch._(file, reason, track.stem));
    }
    for (final (file, track) in _shared) {
      final reason = scope.decide(target, track, file, track.stem == file.stem);
      entries.add(
        ExternalTrackMatch._(
          file,
          reason.status == TrackMatchStatus.rejected
              ? reason
              : TrackMatchReason.ambiguousDirectory,
          track.stem,
        ),
      );
    }
    entries.sort((a, b) {
      final rule = a.reason.index.compareTo(b.reason.index);
      if (rule != 0) return rule;
      final path = a.file.relativePath.compareTo(b.file.relativePath);
      return path != 0 ? path : a.file.location.compareTo(b.file.location);
    });
    return ExternalTrackMatches._(entries, _outside(scope));
  }

  // Playback only needs matches. Enumerate unrelated directories solely
  // when a caller asks for a full rejection report.
  Iterable<ExternalTrackMatch> _outside(_Directory scope) sync* {
    for (final other in _directories.values) {
      if (other == scope) continue;
      for (final (file, name) in other.tracks) {
        yield ExternalTrackMatch._(
          file,
          TrackMatchReason.differentDirectory,
          name.stem,
        );
      }
    }
  }

  _Directory? _owner(ReleaseMediaFile file) {
    final folders = file.folderSegments;
    for (var depth = folders.length; depth >= 0; depth--) {
      final parent = folders.take(depth).join('/');
      final direct = _directories[parent];
      // Some releases mirror "Studio A/video" under "Subs/Studio A/track".
      // Prefer that explicit branch to a less specific parent video.
      if (depth + 1 < folders.length &&
          TrackLabelParser.isTrackFolder(folders[depth])) {
        final sibling = [...folders.take(depth), folders[depth + 1]].join('/');
        if (_directories[sibling] case final studio?) return studio;
      }
      if (direct != null) return direct;
    }
    return null;
  }
}

typedef _EpisodeKey = (String, int?, int?, int?, AnimeSpecial?);

final class _Name {
  _Name(this.stem, [Iterable<String> adjacent = const []])
    : parsed = AnimeFilenameParser.parse(stem, adjacentFileNames: adjacent);
  final String stem;
  final AnimeFilename parsed;
  late final String key = stem.toLowerCase();
  // "86 - 01" has a confirmed numeric title; "01-02" is a range.
  late final bool bare = parsed.title.value == null && _bare.hasMatch(key);
  late final int? episode = bare
      ? parsed.episode.candidate
      : parsed.episode.value;
  late final String title = bare
      ? ''
      : MediaText.parse(parsed.title.value ?? '').tokens
            .map((t) => t.normalized)
            .join(' ');
  _EpisodeKey identity(int? folderSeason) => (
    title,
    parsed.season.value ?? folderSeason,
    episode,
    parsed.episodeEnd.value,
    parsed.special.value,
  );
  late final bool ambiguous = [
    parsed.season,
    parsed.episode,
    parsed.episodeEnd,
    parsed.special,
    parsed.year,
    parsed.revision,
  ].any((field) => field.confidence == ParseConfidence.ambiguous);

  static final _bare = RegExp(
    r'^(?:(?:s\d{1,2}[ ._-]*)?(?:ep(?:isode)?|e|серия)[ ._-]*|\d{1,2}x)?'
    r'\d{1,4}(?:\s*[-–—]\s*e?\d{1,4})?(?:v\d{1,2})?$',
  );
  static final _checksum = RegExp(r'^[a-f0-9]{8}$');

  // The filename parser deliberately ignores an episode title after the
  // marker. Matching must not treat that text as a known track suffix.
  late final bool unknownTail = _hasUnknownTail();
  bool _hasUnknownTail() {
    final offset = parsed.episodeMarkerEnd;
    if (offset == null) return false;
    return MediaText.parse(stem).tokens.any(
      (t) =>
          t.start >= offset &&
          t.kind == MediaTokenKind.word &&
          !(t.tag != null && _checksum.hasMatch(t.normalized)) &&
          t.normalized != parsed.year.value?.toString(),
    );
  }
}

final class _Directory {
  _Directory(this.parents);

  final List<String> parents;
  final videos = <ReleaseMediaFile, _Name>{};
  final tracks = <_Candidate>[];
  final stems = <String, int>{};
  final _identities = <_EpisodeKey, List<_Name>>{};
  final _episodes = <int, int>{};
  final _series = <(String, int?, int?)>{};
  bool _uncertain = false;

  // A directory-local lookup avoids passing the entire video list to the
  // parser for every weak number. The parser still validates each neighbor.
  void prepare() {
    final neighbors = <(String, int?, int), String>{};
    final weak = <ReleaseMediaFile, (String, int?, int)>{};
    for (final entry in videos.entries) {
      final name = entry.value;
      final number = name.parsed.episode.candidate;
      if (number == null || name.bare || name.ambiguous) continue;
      var prefix = name.title;
      if (name.parsed.episode.confidence == ParseConfidence.medium) {
        final words = MediaText.parse(name.parsed.title.candidate ?? '').tokens;
        if (words.length < 2) continue;
        prefix = words
            .take(words.length - 1)
            .map((w) => w.normalized)
            .join(' ');
        weak[entry.key] = (prefix, name.parsed.year.value, number);
      } else if (!name.parsed.episode.reasons.contains(
        EvidenceReason.delimitedEpisode,
      )) {
        // Explicit markers like S02E11 cannot corroborate "Show 10".
        continue;
      }
      neighbors[(prefix, name.parsed.year.value, number)] = name.stem;
    }
    for (final entry in weak.entries) {
      final (prefix, year, number) = entry.value;
      videos[entry.key] = _Name(entry.key.stem, [
        ?neighbors[(prefix, year, number - 1)],
        ?neighbors[(prefix, year, number + 1)],
      ]);
    }
    for (final name in videos.values) {
      _index(name);
    }
  }

  void _index(_Name name) {
    stems.update(name.key, (n) => n + 1, ifAbsent: () => 1);
    _identities.putIfAbsent(name.identity(_folderSeason), () => []).add(name);
    final episode = name.episode;
    if (episode == null ||
        name.ambiguous ||
        name.parsed.hasMarkerGap ||
        (name.title.isEmpty && !name.bare)) {
      _uncertain = true;
    } else {
      _episodes.update(episode, (n) => n + 1, ifAbsent: () => 1);
      _series.add((
        name.title,
        name.parsed.season.value ?? _folderSeason,
        name.parsed.year.value,
      ));
    }
  }

  static final _seasonFolder = RegExp(
    r'^(?:s|season|сезон)[ ._-]*(\d{1,2})$',
    caseSensitive: false,
  );
  late final int? _folderSeason = _seasons(parents).firstOrNull;

  Iterable<int> _seasons(Iterable<String> folders) sync* {
    for (final part in folders) {
      if (_seasonFolder.firstMatch(part) case final match?) {
        yield int.parse(match[1]!);
      }
    }
  }

  TrackMatchReason decide(
    _Name video,
    _Name track,
    ReleaseMediaFile file,
    bool exact,
  ) {
    final a = video.parsed;
    final b = track.parsed;
    final folders = file.folderSegments;
    final subfolders = folders.skip(parents.length);
    final videoSeason = a.season.value ?? _folderSeason;
    final trackSeason = b.season.value ?? _seasons(folders).firstOrNull;
    final seasons = <int>{
      ?videoSeason,
      ?trackSeason,
      ..._seasons(parents),
      ..._seasons(folders),
    };
    if (seasons.length > 1) return TrackMatchReason.differentSeason;
    if (video.episode != null &&
        track.episode != null &&
        (video.episode != track.episode ||
            a.episodeEnd.value != b.episodeEnd.value)) {
      return TrackMatchReason.differentEpisode;
    }
    if (a.special.value != b.special.value) {
      return TrackMatchReason.differentSpecial;
    }
    if (a.year.value != null &&
        b.year.value != null &&
        a.year.value != b.year.value) {
      return TrackMatchReason.differentYear;
    }
    if (a.revision.value != null &&
        b.revision.value != null &&
        a.revision.value != b.revision.value) {
      return TrackMatchReason.differentRevision;
    }
    if (video.title.isNotEmpty &&
        track.title.isNotEmpty &&
        video.title != track.title) {
      return TrackMatchReason.differentTitle;
    }
    final owners = stems[track.key];
    if (owners != null && track.key != video.key) {
      return TrackMatchReason.otherVideo;
    }
    if (video.ambiguous || track.ambiguous || track.key.trim().isEmpty) {
      return TrackMatchReason.ambiguousName;
    }
    if (owners != null && owners > 1) return TrackMatchReason.multipleVideos;
    if (videoSeason == null && trackSeason != null) {
      return TrackMatchReason.missingSeason;
    }
    if (track.bare) {
      if (track.episode == null || video.episode == null) {
        return TrackMatchReason.insufficientEvidence;
      }
      if (_uncertain || _series.length != 1 || _episodes[track.episode] != 1) {
        return TrackMatchReason.ambiguousDirectory;
      }
      var inside = false;
      for (final part in subfolders) {
        if (_seasonFolder.hasMatch(part)) continue;
        if (!TrackLabelParser.isTrackFolder(part, insideTrackTree: inside)) {
          return TrackMatchReason.ambiguousDirectory;
        }
        inside = true;
      }
      return TrackMatchReason.directoryEpisode;
    }
    if (owners == 1) {
      return exact ? TrackMatchReason.exactStem : TrackMatchReason.trackSuffix;
    }
    if (a.hasMarkerGap || b.hasMarkerGap) return TrackMatchReason.ambiguousName;
    if (video.episode == null ||
        track.episode == null ||
        video.title.isEmpty ||
        track.title.isEmpty) {
      return TrackMatchReason.insufficientEvidence;
    }
    if (videoSeason != trackSeason) return TrackMatchReason.missingSeason;
    if (track.unknownTail) return TrackMatchReason.unknownSuffix;
    final editions = _identities[track.identity(trackSeason)] ?? const [];
    if (editions.any(
      (other) =>
          other != video &&
          (b.year.value == null ||
              other.parsed.year.value == null ||
              other.parsed.year.value == b.year.value) &&
          (b.revision.value == null ||
              other.parsed.revision.value == null ||
              other.parsed.revision.value == b.revision.value),
    )) {
      return TrackMatchReason.multipleVideos;
    }
    return TrackMatchReason.episodeIdentity;
  }
}
