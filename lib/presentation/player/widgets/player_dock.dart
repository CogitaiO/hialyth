import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme_extension.dart';
import '../../../theme/player_tokens.dart';
import '../../../widgets/glass_surface.dart';

class PlayerDock extends StatelessWidget {
  const PlayerDock({
    super.key,
    required this.child,
    required this.reduceTransparency,
    this.horizontalInset = 16,
    this.bottomInset = 16,
  });

  final Widget child;
  final bool reduceTransparency;
  final double horizontalInset;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalInset,
        0,
        horizontalInset,
        bottomInset,
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: PlayerTokens.dockMaxWidth,
          ),
          child: SizedBox(
            width: double.infinity,
            child: GlassSurface(
              reduceTransparency: reduceTransparency,
              borderRadius: BorderRadius.circular(AppRadii.xl),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
