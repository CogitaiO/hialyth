import 'package:material_ui/material_ui.dart';

import 'destructive_action.dart';
import 'dialog_cancel_button.dart';

/// Only explicit confirmation returns true. The caller owns the operation.
class ConfirmationDialog extends StatelessWidget {
  const ConfirmationDialog({
    super.key,
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.destructive,
    this.confirmKey,
    this.confirmEnabled = true,
    this.input,
  });

  final String title;
  final String body;
  final String confirmLabel;
  final bool destructive;
  final Key? confirmKey;
  final bool confirmEnabled;
  final Widget? input;

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(body), ?input],
    ),
    actions: [
      DialogCancelButton(onPressed: () => Navigator.pop(context, false)),
      FilledButton(
        key: confirmKey,
        style: destructive
            ? destructiveConfirmButtonStyle(context)
            : FilledButton.styleFrom(minimumSize: const Size(64, 48)),
        onPressed: confirmEnabled ? () => Navigator.pop(context, true) : null,
        child: Text(confirmLabel),
      ),
    ],
  );
}
