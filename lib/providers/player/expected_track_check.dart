import '../../data/services/external_track_matcher.dart';
import '../../data/services/release_media_index.dart';
import '../../data/services/track_label_parser.dart';
import 'external_media_discovery.dart';
import 'missing_track_check.dart';
import 'playback_types.dart';
import 'player_state.dart';

/// Outcome of a read-only check for one user-specified external track basename.
enum ExpectedTrackStatus {
  unavailable,
  notFound,
  duplicate,
  unmatched,
  ambiguous,
  notAttached,
  attached,
}

/// Immutable result. [label] is present only when the requested basename names
/// one unique release file; it is intended for local display and never
/// describes any other candidate.
final class ExpectedTrackCheck {
  const ExpectedTrackCheck({required this.status, this.reason, this.label});

  const ExpectedTrackCheck.unavailable()
    : this(status: ExpectedTrackStatus.unavailable);

  final ExpectedTrackStatus status;
  final TrackMatchReason? reason;
  final TrackLabel? label;

  @override
  bool operator ==(Object other) =>
      other is ExpectedTrackCheck &&
      other.status == status &&
      other.reason == reason &&
      other.label == label;

  @override
  int get hashCode => Object.hash(status, reason, label);

  @override
  String toString() =>
      'ExpectedTrackCheck(status: ${status.name}, '
      'reason: ${reason?.name}, hasLabel: ${label != null})';
}

bool isExpectedTrackBasename(String basename) {
  if (basename.trim().isEmpty ||
      basename.length > 255 ||
      basename == '.' ||
      basename == '..') {
    return false;
  }
  if (basename.contains('/') || basename.contains('\\')) return false;
  // A colon would introduce a URI scheme or a Windows drive prefix.
  if (basename.contains(':')) return false;
  for (final codeUnit in basename.codeUnits) {
    if (codeUnit < 0x20 || codeUnit == 0x7f) return false;
  }
  return true;
}

/// Checks whether [basename] names an external file for the current video and
/// whether its automatically matched file is attached as an engine track.
///
/// Only [basename] is accepted: paths, URIs and control characters fail closed
/// as [ExpectedTrackStatus.unavailable]. Discovery is bounded by [discovery]
/// and cancellation errors are treated the same way. No file is opened, and no
/// path, directory listing or other candidate is returned.
Future<ExpectedTrackCheck> checkExpectedTrack({
  required ExternalMediaDiscovery discovery,
  required String videoPath,
  required PlayerTrackKind kind,
  required String basename,
  required Iterable<PlaybackTrack> engineTracks,
  Future<void>? cancellation,
}) async {
  const unavailable = ExpectedTrackCheck.unavailable();
  if (!isExpectedTrackBasename(basename)) return unavailable;

  final media = await discoverMediaForMissingTrackCheck(
    discovery,
    videoPath,
    cancellation: cancellation,
  );
  if (media == null || media.index == null) return unavailable;
  final matches = media.matchesFor(videoPath);
  if (matches == null) return unavailable;

  final releaseKind = kind == PlayerTrackKind.audio
      ? ReleaseMediaKind.audio
      : ReleaseMediaKind.subtitle;
  final named = media.index!
      .ofKind(releaseKind)
      .where((file) => file.name == basename)
      .take(2)
      .toList(growable: false);
  if (named.isEmpty) {
    return const ExpectedTrackCheck(status: ExpectedTrackStatus.notFound);
  }
  if (named.length > 1) {
    return const ExpectedTrackCheck(status: ExpectedTrackStatus.duplicate);
  }

  final file = named.single;
  final found =
      matches.matched
          .followedBy(matches.manual)
          .where((m) => m.file == file)
          .firstOrNull ??
      matches.rejected.where((m) => m.file == file).firstOrNull;
  if (found == null) {
    return const ExpectedTrackCheck(status: ExpectedTrackStatus.unmatched);
  }

  final reason = found.reason;
  final label = found.label;
  final ExpectedTrackStatus status;
  switch (reason.status) {
    case TrackMatchStatus.rejected:
      status = ExpectedTrackStatus.unmatched;
    case TrackMatchStatus.manual:
      status = ExpectedTrackStatus.ambiguous;
    case TrackMatchStatus.matched:
      final attached = attachedTrackFiles(kind, engineTracks);
      if (attached == null) return unavailable;
      status = attached.contains(file.relativePath)
          ? ExpectedTrackStatus.attached
          : ExpectedTrackStatus.notAttached;
  }
  return ExpectedTrackCheck(status: status, reason: reason, label: label);
}
