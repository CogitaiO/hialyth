import 'package:material_ui/material_ui.dart';

import '../core/localization/l10n.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme_extension.dart';

/// Shared 48 dp back control with a consistent optical size and tooltip.
class AppBackButton extends StatelessWidget {
  const AppBackButton({super.key, this.onPressed, this.color});

  static const double targetSize = 48;
  static const double iconSize = 22;

  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final foreground = color ?? tokens.textPrimary;
    return IconButton(
      tooltip: context.l10n.playerBack,
      icon: Icon(AppIcons.back, size: iconSize, color: foreground),
      onPressed: onPressed ?? () => Navigator.maybePop(context),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(
        width: targetSize,
        height: targetSize,
      ),
      style: IconButton.styleFrom(
        minimumSize: const Size.square(targetSize),
        fixedSize: const Size.square(targetSize),
        tapTargetSize: MaterialTapTargetSize.padded,
        foregroundColor: foreground,
      ),
    );
  }
}
