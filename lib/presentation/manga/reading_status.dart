import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../domain/media_status.dart';
import '../../theme/app_icons.dart';

extension ReadingStatusLabel on MediaStatus {
  String readingLabel(BuildContext context) => switch (this) {
    MediaStatus.planned => context.l10n.statusPlanned,
    MediaStatus.active => context.l10n.statusReading,
    MediaStatus.completed => context.l10n.statusCompleted,
    MediaStatus.dropped => context.l10n.statusDropped,
  };

  IconData get readingIcon => switch (this) {
    MediaStatus.planned => AppIcons.planned,
    MediaStatus.active => AppIcons.chapters,
    MediaStatus.completed => AppIcons.completed,
    MediaStatus.dropped => AppIcons.dropped,
  };
}
