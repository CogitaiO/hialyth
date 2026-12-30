import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/color_provider.dart';
import '../theme/app_theme.dart';

/// Applies a poster/neutral theme around a route surface.
///
/// A known [artworkColor] is used immediately. Otherwise [artworkSource] is
/// resolved asynchronously and the subtree rebuilds when its color arrives.
class ArtworkThemeScope extends ConsumerWidget {
  const ArtworkThemeScope({
    super.key,
    this.artworkColor,
    this.artworkSource,
    required this.builder,
  });

  final Color? artworkColor;
  final String? artworkSource;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Color? accent = artworkColor;
    final source = artworkSource?.trim();
    if (accent == null && source != null && source.isNotEmpty) {
      if (hasCachedArtworkColor(source)) {
        accent = cachedArtworkColor(source);
      } else {
        accent = ref.watch(artworkColorProvider(source)).value;
      }
    }
    final theme = AppTheme.forArtworkContext(context, accent);
    return Theme(
      data: theme,
      child: Builder(builder: builder),
    );
  }
}

/// Captures the active inherited themes for route overlays (dialogs, sheets)
/// so a title-scoped [ArtworkThemeScope] is preserved outside the route tree.
Widget inheritAppTheme(BuildContext context, Widget child) {
  final navigator = Navigator.of(context);
  return InheritedTheme.capture(
    from: context,
    to: navigator.context,
  ).wrap(child);
}

/// Ensures video playback chrome stays dark and legible when a light visual
/// preset is active.
class DarkPlayerThemeScope extends StatelessWidget {
  const DarkPlayerThemeScope({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final resolved = AppTheme.forDarkPlayerContext(context);
    if (identical(resolved, Theme.of(context))) {
      return Builder(builder: builder);
    }
    return Theme(
      data: resolved,
      child: Builder(builder: builder),
    );
  }
}
