import 'dart:io';

import '../../core/logger.dart';
import '../../core/operation.dart';
import '../repositories/anime_repository.dart';
import 'preferences_store.dart';

const progressStatusMigrationMarkerName =
    'progress_status_migration_watching_v1';

/// Durable secondary marker stored beside the anime database.
///
/// It survives SharedPreferences loss or reset so an explicit Planned choice
/// with progress is not clobbered by a rerun of the legacy repair.
File progressStatusMigrationMarkerFile(Directory databaseDirectory) => File(
  '${databaseDirectory.path}${Platform.pathSeparator}'
  '$progressStatusMigrationMarkerName',
);

const _markerContent = 'watching_v1\n';
const _markerFailureEvent = 'startup.migration.marker.failed';

/// Repairs legacy Planned records with existing progress exactly once.
///
/// After either the preferences marker or the marker file is acknowledged, an
/// explicit Planned choice is preserved across launches and only new progress
/// writes may promote it. When only one marker is present, the other is
/// restored best-effort without rerunning the repair. A failed preferences
/// marker restore is logged but is not fatal because the marker file proves
/// the repair already ran; records are never promoted in that path.
Future<int> migrateLegacyProgressStatusesOnce({
  required AnimeRepository repository,
  required PreferencesStore preferences,
  File? markerFile,
}) async {
  final preferencesDone = preferences.readProgressStatusMigrationDone();
  final markerState = markerFile == null
      ? false
      : await _markerFileExists(markerFile);
  if (preferencesDone) {
    if (markerFile != null && markerState == false) {
      await _writeMarkerFile(markerFile);
    }
    return 0;
  }
  if (markerState == null) {
    // The marker's absence cannot be proven; skip this launch rather than
    // risk promoting explicit Planned choices a second time.
    return 0;
  }
  if (markerState) {
    await _restorePreferencesMarker(preferences);
    return 0;
  }

  final changed = await repository.normalizeProgressStatuses();
  final saved = await preferences.writeProgressStatusMigrationDone();
  if (!saved) throw const WriteRejected();
  if (markerFile != null) {
    await _writeMarkerFile(markerFile);
  }
  return changed;
}

/// Null means the marker's state could not be read; callers must not treat
/// that as confirmed absence.
Future<bool?> _markerFileExists(File file) async {
  try {
    return await file.exists();
  } catch (error, stackTrace) {
    _logMarkerFailure('file', error, stackTrace);
    return null;
  }
}

Future<void> _writeMarkerFile(File file) async {
  try {
    await file.writeAsString(_markerContent, flush: true);
  } catch (error, stackTrace) {
    _logMarkerFailure('file', error, stackTrace);
  }
}

Future<void> _restorePreferencesMarker(PreferencesStore preferences) async {
  try {
    final saved = await preferences.writeProgressStatusMigrationDone();
    if (!saved) {
      _logMarkerFailure(
        'preferences',
        const WriteRejected(),
        StackTrace.current,
      );
    }
  } catch (error, stackTrace) {
    _logMarkerFailure('preferences', error, stackTrace);
  }
}

void _logMarkerFailure(String stage, Object error, StackTrace stackTrace) {
  AppLog.warning(
    'Progress status migration marker could not be persisted.',
    event: _markerFailureEvent,
    source: 'startup_migrations',
    data: {'stage': stage, 'reason': failureReason(error).name},
    error: error,
    stackTrace: stackTrace,
  );
}
