import 'package:material_ui/material_ui.dart';

import '../theme/app_theme_extension.dart';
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
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (_) => ArtworkThemeScope(
      artworkColor: artworkColor,
      artworkSource: artworkSource,
      builder: (themedContext) {
        final tokens = themedContext.appTheme;
        return Material(
          key: const ValueKey('artwork-sheet-surface'),
          color: tokens.containerHigh,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppRadii.sheet),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: builder(themedContext),
        );
      },
    ),
  );
}
