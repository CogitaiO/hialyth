import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme_extension.dart';

/// Artwork tint is painted directly; no full-screen backdrop sampling or shadow blur.
class AmbientBackground extends StatelessWidget {
  const AmbientBackground({super.key, required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final black = tokens.pageSurface;
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-.54, 0),
            radius: .47,
            colors: [tokens.artworkWash(color, black), black],
            stops: const [.04, 1],
          ),
        ),
      ),
    );
  }
}
