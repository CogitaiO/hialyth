import 'package:material_ui/material_ui.dart';

import '../theme/app_icons.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme_extension.dart';

/// Popup menu item styled as a destructive action: danger text, delete icon.
PopupMenuItem<T> destructiveMenuItem<T>({
  Key? key,
  required T value,
  required String label,
  IconData icon = AppIcons.delete,
}) {
  return PopupMenuItem<T>(
    key: key,
    value: value,
    child: DestructiveMenuLabel(label: label, icon: icon),
  );
}

/// Visible label shared by destructive menu items and dialogs.
class DestructiveMenuLabel extends StatelessWidget {
  const DestructiveMenuLabel({
    super.key,
    required this.label,
    this.icon = AppIcons.delete,
  });

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final danger = context.appTheme.danger;
    return Row(
      children: [
        Icon(icon, size: 18, color: danger),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: danger),
          ),
        ),
      ],
    );
  }
}

/// Danger-tinted 48 dp confirm button used by destructive dialogs.
ButtonStyle destructiveConfirmButtonStyle(BuildContext context) {
  final danger = context.appTheme.danger;
  return FilledButton.styleFrom(
    minimumSize: const Size(64, 48),
    backgroundColor: danger,
    foregroundColor: AppPalette.onAccent(danger),
  );
}
