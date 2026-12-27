import 'package:material_ui/material_ui.dart';

import '../theme/app_theme_extension.dart';

/// Slim progress row shared by the Anime and Manga details screens.
///
/// Shows the prepared label on the left, the percentage on the right and a
/// thin progress bar below. The visual subtree is excluded from semantics so
/// TalkBack reads one concise progress value instead of reading every part.
class DetailsProgress extends StatelessWidget {
  const DetailsProgress({
    super.key,
    required this.label,
    required this.percent,
    required this.value,
    required this.progressKey,
    this.semanticsLabel,
    this.muted = false,
  });

  final String label;
  final String? percent;
  final double value;
  final Key progressKey;
  final String? semanticsLabel;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final ink = muted ? tokens.textMuted : tokens.accentInk;
    final clamped = value.clamp(0.0, 1.0).toDouble();
    final visual = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: muted ? tokens.textMuted : tokens.textSecondary,
                ),
              ),
            ),
            if (percent != null) ...[
              const SizedBox(width: AppSpacing.xs),
              Text(
                percent!,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: muted ? tokens.textMuted : tokens.textPrimary,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.pill),
          child: LinearProgressIndicator(
            key: progressKey,
            value: clamped,
            minHeight: 3,
            color: ink,
            backgroundColor: tokens.borderSubtle,
          ),
        ),
      ],
    );
    return Semantics(
      container: true,
      label: semanticsLabel,
      value: percent == null ? label : '$label, $percent',
      child: ExcludeSemantics(child: visual),
    );
  }
}
