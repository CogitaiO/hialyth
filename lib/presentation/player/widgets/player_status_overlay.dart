import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/localization/l10n.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/player_tokens.dart';
import 'player_controls.dart';

class PlayerStatusOverlay extends StatelessWidget {
  const PlayerStatusOverlay({
    super.key,
    required this.loading,
    this.errorCode,
    required this.onRetry,
    required this.onBack,
  });
  final bool loading;
  final String? errorCode;
  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    final accent = Theme.of(context).colorScheme.primary;
    final mobile = Platform.isAndroid || Platform.isIOS;
    final title = loading
        ? l10n.playerLoading
        : errorCode == 'missing'
        ? l10n.detailsMissingFile
        : l10n.playerLoadFailed;
    return ColoredBox(
      color: tokens.scrim(.86),
      child: SafeArea(
        child: Stack(
          children: [
            if (loading)
              Positioned(
                top: AppSpacing.xs,
                left: AppSpacing.xs,
                child: PlayerControlButton(
                  key: const ValueKey('player-status-back'),
                  icon: Icon(mobile ? AppIcons.collapse : AppIcons.back),
                  tooltip: l10n.playerBack,
                  size: PlayerTokens.controlTouchSize,
                  onPressed: onBack,
                ),
              ),
            Center(
              child: Semantics(
                liveRegion: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (loading)
                          AppMotion.isReduced(context)
                              ? const Icon(
                                  AppIcons.movie,
                                  size: 36,
                                  color: PlayerTokens.ivory,
                                )
                              : SizedBox.square(
                                  dimension: 32,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: accent,
                                  ),
                                )
                        else
                          Icon(
                            AppIcons.imageBroken,
                            size: 40,
                            color: tokens.textSecondary,
                          ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: AppTypography.titleLarge.copyWith(
                            color: tokens.textPrimary,
                          ),
                        ),
                        if (!loading) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            l10n.playerLoadFailedBody,
                            textAlign: TextAlign.center,
                            style: AppTypography.body.copyWith(
                              color: tokens.textMuted,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            children: [
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(96, 48),
                                  foregroundColor: tokens.textPrimary,
                                  side: BorderSide(color: tokens.borderStrong),
                                ),
                                onPressed: onBack,
                                child: Text(
                                  l10n.playerBack,
                                  style: AppTypography.title.copyWith(
                                    color: tokens.textPrimary,
                                  ),
                                ),
                              ),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(96, 48),
                                ),
                                onPressed: onRetry,
                                child: Text(
                                  l10n.commonRetry,
                                  style: AppTypography.title.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
