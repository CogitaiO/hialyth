import 'package:material_ui/material_ui.dart';

import '../theme/app_theme_extension.dart';

/// Flat tonal tag used for genres, alternative titles and counts on details.
///
/// Uses the chip radius and 12 px label token so labels stay legible and never
/// rely on a border to separate from the backdrop.
class MetadataTag extends StatelessWidget {
  const MetadataTag({super.key, required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.container,
        borderRadius: BorderRadius.circular(AppRadii.chip),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s10,
          vertical: AppSpacing.xxs,
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: color ?? tokens.textSecondary,
            fontWeight: FontWeight.w600,
            height: 16 / 12,
          ),
        ),
      ),
    );
  }
}

/// Section title followed by a wrapping row of flat [MetadataTag] chips.
class MetadataTagSection extends StatelessWidget {
  const MetadataTagSection({
    super.key,
    required this.title,
    required this.tags,
  });

  final String title;
  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [for (final tag in tags) MetadataTag(label: tag)],
        ),
      ],
    );
  }
}
