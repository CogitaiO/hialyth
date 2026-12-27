import 'package:material_ui/material_ui.dart';

import '../theme/app_theme_extension.dart';
import 'artwork_sheet.dart';

/// One action shown in the shared cover+title bottom action sheet.
class MediaActionSheetItem {
  const MediaActionSheetItem({
    this.key,
    required this.icon,
    required this.label,
    required this.onSelected,
    this.destructive = false,
  });

  final Key? key;
  final IconData icon;
  final String label;
  final VoidCallback onSelected;
  final bool destructive;
}

/// Opens a bottom sheet with the media cover and title at the top, followed
/// by the provided actions. Destructive actions use the danger token and a
/// divider separates them from regular actions.
Future<void> showMediaActionSheet(
  BuildContext context, {
  required String title,
  required Widget cover,
  required List<MediaActionSheetItem> actions,
  Color? artworkColor,
  String? artworkSource,
}) {
  return showArtworkModalBottomSheet<void>(
    context,
    artworkColor: artworkColor,
    artworkSource: artworkSource,
    builder: (_) =>
        _MediaActionSheet(title: title, cover: cover, actions: actions),
  );
}

class _MediaActionSheet extends StatelessWidget {
  const _MediaActionSheet({
    required this.title,
    required this.cover,
    required this.actions,
  });

  final String title;
  final Widget cover;
  final List<MediaActionSheetItem> actions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final maxHeight = MediaQuery.sizeOf(context).height * .78;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        key: const ValueKey('media-action-sheet'),
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 56,
                    child: AspectRatio(
                      aspectRatio: 2 / 3,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadii.md),
                        child: cover,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xxs),
                      child: Text(
                        title,
                        key: const ValueKey('media-action-sheet-title'),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(color: tokens.textPrimary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                children: [
                  for (var index = 0; index < actions.length; index++) ...[
                    if (index > 0 &&
                        actions[index].destructive &&
                        !actions[index - 1].destructive)
                      Divider(
                        height: 1,
                        color: tokens.borderSubtle,
                        indent: AppSpacing.md,
                        endIndent: AppSpacing.md,
                      ),
                    _MediaActionRow(item: actions[index]),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaActionRow extends StatelessWidget {
  const _MediaActionRow({required this.item});

  final MediaActionSheetItem item;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final foreground = item.destructive ? tokens.danger : tokens.textPrimary;
    final iconColor = item.destructive ? tokens.danger : tokens.textSecondary;
    final icon = item.icon;
    return ListTile(
      key: item.key,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      minLeadingWidth: 24,
      leading: Icon(icon, size: 22, color: iconColor),
      title: Text(
        item.label,
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(color: foreground),
      ),
      onTap: () {
        Navigator.of(context).pop();
        item.onSelected();
      },
    );
  }
}
