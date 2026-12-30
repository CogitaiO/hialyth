import 'package:material_ui/material_ui.dart';

import '../../../core/localization/l10n.dart';
import '../../../providers/player/missing_track_check.dart';
import '../../../providers/player/player_state.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_theme_extension.dart';
import 'track_labels.dart';

enum TrackPanelAction { compare, feedback }

class TrackInfoDialog extends StatelessWidget {
  const TrackInfoDialog({super.key, required this.labels});
  final TrackLabels labels;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final fields = <String, String>{
      l10n.metadataSourceLabel: labels.source,
      l10n.playerTrackLanguage: ?labels.language,
      l10n.playerTrackStudio: ?labels.studio,
      l10n.playerTrackRole: ?labels.role,
      if (labels.flags.isNotEmpty)
        l10n.playerTrackLabels: labels.flags.join(' · '),
      l10n.detailsFormat: ?labels.format,
      l10n.playerTrackTitle: ?labels.rawTitle,
      if (labels.file != labels.rawTitle) l10n.playerTrackFile: ?labels.file,
      l10n.playerTrackRawLanguage: ?labels.rawLanguage,
    };
    return TrackPanel(
      title: l10n.playerTrackDetails,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final field in fields.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    field.key,
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: context.appTheme.textSecondary),
                  ),
                  Text(
                    field.value,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
              ),
            ),
          if (!labels.originalNames) ...[
            Divider(color: context.appTheme.borderSubtle),
            Text(
              l10n.playerTrackWrong,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(l10n.playerTrackCompare),
            TextButton(
              key: const ValueKey('track-wrong-result'),
              onPressed: () => Navigator.pop(context, TrackPanelAction.compare),
              child: Text(l10n.playerTrackShowOriginal),
            ),
          ],
          TextButton(
            onPressed: () => Navigator.pop(context, TrackPanelAction.feedback),
            child: Text(l10n.feedbackStart),
          ),
        ],
      ),
    );
  }
}

class MissingTrackDialog extends StatelessWidget {
  const MissingTrackDialog({
    super.key,
    required this.kind,
    required this.check,
  });
  final PlayerTrackKind kind;
  final Future<MissingTrackCheck> check;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TrackPanel(
      title: kind == PlayerTrackKind.audio
          ? l10n.playerTrackCheckAudio
          : l10n.playerTrackCheckSubs,
      child: FutureBuilder<MissingTrackCheck>(
        future: check,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return Text(l10n.playerTrackChecking);
          }
          final result = snapshot.data;
          final message = switch (result?.status) {
            MissingTrackStatus.noFiles => l10n.playerTrackNoFiles,
            MissingTrackStatus.noMatch => l10n.playerTrackNoMatch,
            MissingTrackStatus.ambiguous => l10n.playerTrackAmbiguous,
            MissingTrackStatus.notAttached => l10n.playerTrackNotAttached,
            MissingTrackStatus.available => l10n.playerTrackAvailable,
            MissingTrackStatus.unavailable ||
            null => l10n.playerTrackUnavailable,
          };
          return Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(message),
                if (result != null &&
                    result.status != MissingTrackStatus.unavailable)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(
                      l10n.playerTrackCheckSummary(
                        result.files,
                        result.matched,
                        result.attached,
                      ),
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: context.appTheme.textSecondary),
                    ),
                  ),
                if (result != null && result.attached > 0)
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(context, TrackPanelAction.compare),
                    child: Text(l10n.playerTrackShowOriginal),
                  ),
                TextButton(
                  onPressed: () =>
                      Navigator.pop(context, TrackPanelAction.feedback),
                  child: Text(l10n.feedbackMissing),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class TrackPanel extends StatelessWidget {
  const TrackPanel({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Dialog(
      backgroundColor: tokens.cardSurface,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.dialog),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: AppSpacing.md,
                end: AppSpacing.xxs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: context.l10n.dialogClose,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(AppIcons.close),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.borderSubtle),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
