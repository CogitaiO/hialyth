import 'package:material_ui/material_ui.dart';

import '../../../core/localization/l10n.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/player_tokens.dart';

/// Full-screen countdown shown when an episode finishes.
class PlayerNextEpisodeOverlay extends StatelessWidget {
  const PlayerNextEpisodeOverlay({
    super.key,
    required this.onCancel,
    required this.onWatchNow,
    this.countdownSeconds = 5,
  });

  final VoidCallback onCancel;
  final VoidCallback onWatchNow;
  final int countdownSeconds;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ColoredBox(
      key: const ValueKey('NextEpisodeScreen'),
      color: PlayerTokens.panel,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.playerNextEpisodePrompt,
                textAlign: TextAlign.center,
                style: AppTypography.headline.copyWith(
                  color: PlayerTokens.ivory,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              SizedBox.square(
                dimension: PlayerTokens.nextEpisodeCountdownSize,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 1.0, end: 0.0),
                  duration: Duration(seconds: countdownSeconds),
                  curve: Curves.linear,
                  builder: (context, value, child) {
                    final secondsLeft = (value * countdownSeconds).ceil();
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: value,
                          color: PlayerTokens.ivory,
                          backgroundColor: PlayerTokens.trackInactive,
                          strokeWidth: PlayerTokens.nextEpisodeRingStroke,
                        ),
                        Center(
                          child: Text(
                            '$secondsLeft',
                            style: AppTypography.displayLarge.copyWith(
                              color: PlayerTokens.ivory,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.sm,
                children: [
                  OutlinedButton(
                    onPressed: onCancel,
                    style: OutlinedButton.styleFrom(
                      minimumSize: PlayerTokens.nextEpisodeButtonMinSize,
                      foregroundColor: PlayerTokens.ivory,
                      side: const BorderSide(color: PlayerTokens.hairline),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.sm,
                      ),
                    ),
                    child: Text(
                      l10n.playerCancel,
                      style: AppTypography.title.copyWith(
                        color: PlayerTokens.ivory,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: onWatchNow,
                    style: FilledButton.styleFrom(
                      minimumSize: PlayerTokens.nextEpisodeButtonMinSize,
                      backgroundColor: PlayerTokens.ivory,
                      foregroundColor: PlayerTokens.ink,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                        vertical: AppSpacing.sm,
                      ),
                    ),
                    child: Text(
                      l10n.playerWatchNow,
                      style: AppTypography.title.copyWith(
                        color: PlayerTokens.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
