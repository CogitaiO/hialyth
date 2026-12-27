import 'package:material_ui/material_ui.dart';

import '../theme/app_theme_extension.dart';

/// Shared tonal surface with a 3 dp start-edge side bar for the current row.
///
/// The bar plus the tonal fill make the current state readable without relying
/// on color alone, and [Semantics] exposes it as selected to TalkBack.
class CurrentRowHighlight extends StatelessWidget {
  const CurrentRowHighlight({
    super.key,
    required this.child,
    this.selected = true,
    this.accentColor,
    this.borderRadius = const BorderRadius.all(Radius.circular(AppRadii.lg)),
    this.sideBarWidth = 3,
  });

  final Widget child;
  final bool selected;
  final Color? accentColor;
  final BorderRadiusGeometry borderRadius;
  final double sideBarWidth;

  @override
  Widget build(BuildContext context) {
    if (!selected) return child;
    final tokens = context.appTheme;
    final accent = accentColor ?? Theme.of(context).colorScheme.primary;
    final surface = tokens.controlSurfaceOn(tokens.container, color: accent);
    final barColor =
        accentColor != null &&
            (tokens.preset.flatSurfaces ||
                tokens.preset.brightness == Brightness.light)
        ? tokens.accentInkFor(accent)
        : accent;
    return Semantics(
      selected: true,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: surface)),
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              width: sideBarWidth,
              child: ColoredBox(
                key: const ValueKey('current-row-bar'),
                color: barColor,
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}
