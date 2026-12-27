import 'package:material_ui/material_ui.dart';

import '../../../core/localization/l10n.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/player_tokens.dart';

/// Non-blocking notice shown when playback progress could not be persisted.
///
/// Playback stays usable; the user can retry the pending write explicitly.
class PlayerProgressNotice extends StatelessWidget {
  const PlayerProgressNotice({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.appTheme;
    return DecoratedBox(
      key: const ValueKey('player-progress-save-notice'),
      decoration: BoxDecoration(
        color: tokens.surfaceOverlay,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: tokens.warning.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                l10n.playerProgressSaveFailed,
                style: AppTypography.body.copyWith(color: tokens.textPrimary),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            TextButton(
              key: const ValueKey('player-progress-save-retry'),
              onPressed: onRetry,
              style: TextButton.styleFrom(foregroundColor: PlayerTokens.ivory),
              child: Text(
                l10n.commonRetry,
                style: AppTypography.body.copyWith(color: PlayerTokens.ivory),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
