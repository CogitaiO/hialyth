import 'dart:async';

import '../../data/services/document_access.dart';
import '../../data/services/external_track_matcher.dart';
import '../../data/services/release_media_index.dart';
import 'external_media_discovery.dart';
import 'playback_types.dart';
import 'player_state.dart';

/// Outcome of a read-only check for an external audio or subtitle track.
enum MissingTrackStatus {
  unavailable,
  noFiles,
  noMatch,
  ambiguous,
  notAttached,
  available,
}

/// Count-only result. It never carries paths, names or other user data.
final class MissingTrackCheck {
  const MissingTrackCheck({
    required this.status,
    this.files = 0,
    this.matched = 0,
    this.attached = 0,
  });

  const MissingTrackCheck.unavailable()
    : this(status: MissingTrackStatus.unavailable);

  final MissingTrackStatus status;
  final int files;
  final int matched;
  final int attached;

  @override
  bool operator ==(Object other) =>
      other is MissingTrackCheck &&
      other.status == status &&
      other.files == files &&
      other.matched == matched &&
      other.attached == attached;

  @override
  int get hashCode => Object.hash(status, files, matched, attached);

  @override
  String toString() =>
      'MissingTrackCheck(status: ${status.name}, files: $files, '
      'matched: $matched, attached: $attached)';
}

/// Document trees lack directory timestamps, so an explicit check must
/// refresh their listing even when a previous scan is still cached.
///
/// Any failure, unsupported storage, timeout or cancellation is represented
/// as `null` so callers can fail closed without logging user data.
Future<ExternalMedia?> discoverMediaForMissingTrackCheck(
  ExternalMediaDiscovery discovery,
  String videoPath, {
  Future<void>? cancellation,
}) async {
  try {
    return await discovery
        .discover(
          videoPath,
          refresh: DocumentAccess.isDocumentUri(videoPath),
          cancellation: cancellation,
        )
        .timeout(discovery.timeout);
  } catch (_) {
    return null;
  }
}

/// One external file can supply several streams. A title alone cannot identify
/// the file when two studios use the same basename.
Set<String>? attachedTrackFiles(
  PlayerTrackKind kind,
  Iterable<PlaybackTrack> tracks,
) {
  final files = <String>{};
  for (final track in tracks) {
    if (track.source != PlaybackTrackSource.attached ||
        (track is PlaybackAudioTrack) != (kind == PlayerTrackKind.audio)) {
      continue;
    }
    final input = track.label?.input;
    if (input == null || input.externalBasename == null) return null;
    files.add([...input.folderSegments, input.externalBasename].join('/'));
  }
  return files;
}

/// Evaluates a discovered index against the current video and engine tracks.
///
/// Only automatic matches and engine tracks explicitly marked as attached are
/// counted. Unmatched or ambiguous files are never treated as missing files.
MissingTrackCheck evaluateMissingTrackCheck({
  required ExternalMedia? media,
  required String videoPath,
  required PlayerTrackKind kind,
  required Iterable<PlaybackTrack> engineTracks,
}) {
  const unavailable = MissingTrackCheck.unavailable();
  if (media == null || media.index == null) return unavailable;
  final matches = media.matchesFor(videoPath);
  if (matches == null) return unavailable;

  final releaseKind = kind == PlayerTrackKind.audio
      ? ReleaseMediaKind.audio
      : ReleaseMediaKind.subtitle;
  final files = media.index!.ofKind(releaseKind).length;
  if (files == 0) {
    return const MissingTrackCheck(status: MissingTrackStatus.noFiles);
  }

  bool ofKind(ExternalTrackMatch match) => match.file.kind == releaseKind;
  final pending = {
    for (final match in matches.matched.where(ofKind)) match.file.relativePath,
  };
  final matched = pending.length;
  final attached = attachedTrackFiles(kind, engineTracks);
  if (attached == null) return unavailable;
  pending.removeAll(attached);
  return MissingTrackCheck(
    status: switch (matched) {
      _ when matches.manual.any(ofKind) => MissingTrackStatus.ambiguous,
      0 => MissingTrackStatus.noMatch,
      _ when pending.isNotEmpty => MissingTrackStatus.notAttached,
      _ => MissingTrackStatus.available,
    },
    files: files,
    matched: matched,
    attached: matched - pending.length,
  );
}
