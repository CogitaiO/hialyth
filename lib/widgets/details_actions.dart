import 'package:material_ui/material_ui.dart';

import '../core/localization/l10n.dart';
import '../theme/app_icons.dart';
import '../theme/app_motion.dart';
import '../theme/app_theme_extension.dart';

class DetailsOption {
  const DetailsOption(
    this.icon,
    this.label,
    this.onPressed, {
    this.key,
    this.danger = false,
  });

  final Key? key;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool danger;
}

/// Keep the current status visible alongside the three most used shortcuts.
class DetailsActions extends StatelessWidget {
  const DetailsActions({
    super.key,
    required this.prefix,
    required this.status,
    required this.onStatus,
    required this.contents,
    required this.onCollection,
    required this.options,
  });

  final String prefix;
  final String status;
  final VoidCallback onStatus;
  final DetailsOption contents;
  final VoidCallback onCollection;
  final List<DetailsOption> options;

  @override
  Widget build(BuildContext context) {
    final colors = context.appTheme;
    final l10n = context.l10n;
    final button = TextButton(
      key: ValueKey('$prefix-reading-status'),
      style: TextButton.styleFrom(
        backgroundColor: colors.detailsChipSurface,
        foregroundColor: colors.accentInk,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
        ),
      ),
      onPressed: onStatus,
      child: Row(
        children: [
          Expanded(
            child: Text(
              status,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: colors.accentInk),
            ),
          ),
          const Icon(AppIcons.dropdown, size: 18),
        ],
      ),
    );
    final shortcuts = [
      IconButton(
        key: contents.key,
        tooltip: contents.label,
        icon: Icon(contents.icon),
        onPressed: contents.onPressed,
      ),
      IconButton(
        key: ValueKey('$prefix-add-collection'),
        tooltip: l10n.detailsCollection,
        icon: const Icon(AppIcons.collectionAdd),
        onPressed: onCollection,
      ),
      PopupMenuButton<DetailsOption>(
        key: ValueKey('$prefix-details-more'),
        tooltip: l10n.detailsMoreOptions,
        icon: const Icon(AppIcons.more),
        color: colors.menuSurface,
        popUpAnimationStyle: AppMotion.popup(context),
        onSelected: (action) => action.onPressed?.call(),
        itemBuilder: (_) => [
          for (final option in options) ...[
            if (option.danger) const PopupMenuDivider(),
            PopupMenuItem(
              key: option.key,
              value: option,
              enabled: option.onPressed != null,
              child: Row(
                children: [
                  Icon(
                    option.icon,
                    size: 20,
                    color: option.danger ? colors.danger : null,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      option.label,
                      style: option.danger
                          ? TextStyle(color: colors.danger)
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    ];
    Widget tile(Widget child) => Material(
      color: colors.detailsChipSurface,
      borderRadius: BorderRadius.circular(AppRadii.lg),
      clipBehavior: Clip.antiAlias,
      child: IconTheme(
        data: IconThemeData(color: colors.accentInk, size: 22),
        child: SizedBox(height: 48, child: child),
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final stacked =
            bounds.maxWidth < 168 + MediaQuery.textScalerOf(context).scale(112);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (stacked) ...[button, const SizedBox(height: AppSpacing.xs)],
            Row(
              children: [
                if (!stacked) Expanded(child: button),
                for (final shortcut in shortcuts) ...[
                  if (!stacked || shortcut != shortcuts.first)
                    const SizedBox(width: AppSpacing.xs),
                  if (stacked)
                    Expanded(child: tile(shortcut))
                  else
                    SizedBox(width: 48, child: tile(shortcut)),
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}
