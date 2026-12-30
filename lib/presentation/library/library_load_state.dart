import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/localization/l10n.dart';
import '../../theme/app_theme_extension.dart';
import '../../widgets/app_back_button.dart';

/// Keep the data callback in the caller's build so its provider watches
/// belong to the same screen. Only a successful null lookup means missing.
Widget buildLibraryView<T extends Object>(
  BuildContext context,
  AsyncValue<T?> state, {
  required VoidCallback retry,
  required Widget Function(T) data,
  bool details = false,
  T? lastLibrary,
}) {
  final l10n = context.l10n;
  final value = state.value ?? (state.hasValue ? null : lastLibrary);
  if (value != null && !(state.hasError && value is List && value.isEmpty)) {
    final child = data(value);
    return LibraryViewport(
      notice: !state.hasError
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Row(
                children: [
                  Expanded(child: Text(l10n.libraryStale)),
                  _RetryButton(onPressed: state.isLoading ? null : retry),
                ],
              ),
            ),
      child: child,
    );
  }
  final message = state.hasError
      ? (details ? l10n.detailsLoadFailed : l10n.libraryLoadFailed)
      : l10n.detailsTitleNotFound;
  final body = Center(
    child: state.isLoading
        ? details
              ? const CircularProgressIndicator()
              : Text(l10n.libraryLoading)
        : SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(message, textAlign: TextAlign.center),
                if (state.hasError) _RetryButton(onPressed: retry),
              ],
            ),
          ),
  );
  if (!details) return body;
  return SafeArea(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppBackButton(),
        Expanded(child: body),
      ],
    ),
  );
}

/// Keep stacked notices scrollable when the keyboard reduces the viewport.
class LibraryViewport extends StatelessWidget {
  const LibraryViewport({super.key, this.notice, required this.child});

  final Widget? notice;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        if (notice != null)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight * .5),
            child: SingleChildScrollView(primary: false, child: notice),
          ),
        Expanded(child: child),
      ],
    ),
  );
}

class _RetryButton extends StatelessWidget {
  const _RetryButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    onPressed: onPressed,
    child: Text(context.l10n.commonRetry),
  );
}
