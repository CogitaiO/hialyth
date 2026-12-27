import 'package:material_ui/material_ui.dart';

import 'app_sheet.dart';
import 'artwork_theme_scope.dart';

/// Modal bottom sheet whose surface follows the title's artwork or neutral
/// theme. The route itself stays transparent so the themed material can update
/// when a cover color finishes resolving.
Future<T?> showArtworkModalBottomSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  Color? artworkColor,
  String? artworkSource,
  bool isScrollControlled = true,
  bool useSafeArea = false,
}) {
  return showAppSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    transparent: true,
    builder: (_) => ArtworkThemeScope(
      artworkColor: artworkColor,
      artworkSource: artworkSource,
      builder: (themedContext) {
        final theme = Theme.of(themedContext).bottomSheetTheme;
        return Material(
          key: const ValueKey('artwork-sheet-surface'),
          color: theme.modalBackgroundColor,
          shape: theme.shape,
          clipBehavior: Clip.antiAlias,
          child: builder(themedContext),
        );
      },
    ),
  );
}
