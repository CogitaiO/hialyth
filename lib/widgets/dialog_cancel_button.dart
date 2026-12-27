import 'package:material_ui/material_ui.dart';

import '../core/localization/l10n.dart';
import '../theme/app_theme_extension.dart';

class DialogCancelButton extends StatelessWidget {
  const DialogCancelButton({
    super.key,
    required this.onPressed,
    this.foreground,
  });

  final VoidCallback? onPressed;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(64, 48),
        foregroundColor: foreground ?? tokens.accentInk,
        disabledForegroundColor: tokens.textDisabled,
      ),
      onPressed: onPressed,
      child: Text(context.l10n.dialogCancel),
    );
  }
}
