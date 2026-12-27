import '../../core/operation.dart';
import '../repositories/anime_repository.dart';
import 'preferences_store.dart';

/// Repairs legacy Planned records with existing progress exactly once.
///
/// After the marker is acknowledged, an explicit Planned choice is preserved
/// across launches and only new progress writes may promote it.
Future<int> migrateLegacyProgressStatusesOnce({
  required AnimeRepository repository,
  required PreferencesStore preferences,
}) async {
  if (preferences.readProgressStatusMigrationDone()) return 0;
  final changed = await repository.normalizeProgressStatuses();
  final saved = await preferences.writeProgressStatusMigrationDone();
  if (!saved) throw const WriteRejected();
  return changed;
}
