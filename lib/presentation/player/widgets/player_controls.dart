import 'package:material_ui/material_ui.dart';

import '../../../theme/app_icons.dart';
import '../../../theme/app_theme_extension.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/player_tokens.dart';
import '../../../widgets/glass_surface.dart';
import 'player_chrome_metrics.dart';

String formatPlayerSpeed(double speed) {
  final text = speed == speed.truncateToDouble()
      ? speed.toInt().toString()
      : speed.toString();
  return '$text×';
}

/// Quiet rounded-square secondary control used across player surfaces.
class PlayerControlButton extends StatelessWidget {
  const PlayerControlButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = PlayerTokens.controlDesktopSize,
    this.iconSize = 24,
    this.selected = false,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final radius = BorderRadius.circular(AppRadii.md);
    final shape = RoundedRectangleBorder(borderRadius: radius);
    return SizedBox.square(
      dimension: size,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        isSelected: selected,
        iconSize: iconSize,
        padding: EdgeInsets.zero,
        style: ButtonStyle(
          fixedSize: WidgetStateProperty.all(Size.square(size)),
          minimumSize: WidgetStateProperty.all(Size.square(size)),
          maximumSize: WidgetStateProperty.all(Size.square(size)),
          padding: WidgetStateProperty.all(EdgeInsets.zero),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: WidgetStateProperty.all(shape),
          splashFactory: NoSplash.splashFactory,
          overlayColor: WidgetStateProperty.all(Colors.transparent),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return Colors.transparent;
            }
            if (states.contains(WidgetState.pressed)) {
              return PlayerTokens.controlFillStrong;
            }
            if (states.contains(WidgetState.selected)) {
              return accent.withValues(alpha: .16);
            }
            if (states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused)) {
              return PlayerTokens.controlFill;
            }
            return Colors.transparent;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return PlayerTokens.disabledContent;
            }
            if (states.contains(WidgetState.selected)) return accent;
            return PlayerTokens.ivory;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return BorderSide.none;
            }
            if (states.contains(WidgetState.focused)) {
              return BorderSide(
                color: accent,
                width: PlayerTokens.focusRingWidth,
              );
            }
            if (states.contains(WidgetState.selected)) {
              return BorderSide(color: accent.withValues(alpha: .45));
            }
            return BorderSide.none;
          }),
        ),
        icon: IconTheme.merge(
          data: IconThemeData(size: iconSize),
          child: icon,
        ),
      ),
    );
  }
}

/// Circular translucent scrim transport control for the mobile player overlay.
class PlayerCircleButton extends StatelessWidget {
  const PlayerCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.size,
    required this.iconSize,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final enabled = onPressed != null;
    final button = SizedBox.square(
      dimension: size,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        iconSize: iconSize,
        padding: EdgeInsets.zero,
        style: ButtonStyle(
          fixedSize: WidgetStateProperty.all(Size.square(size)),
          minimumSize: WidgetStateProperty.all(Size.square(size)),
          maximumSize: WidgetStateProperty.all(Size.square(size)),
          padding: WidgetStateProperty.all(EdgeInsets.zero),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: WidgetStateProperty.all(const CircleBorder()),
          splashFactory: NoSplash.splashFactory,
          overlayColor: WidgetStateProperty.all(Colors.transparent),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed)) {
              return PlayerTokens.mobileTransportPressedFill;
            }
            return PlayerTokens.mobileTransportFill;
          }),
          foregroundColor: WidgetStateProperty.all(Colors.white),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.focused)) {
              return BorderSide(
                color: accent,
                width: PlayerTokens.focusRingWidth,
              );
            }
            return BorderSide.none;
          }),
        ),
        icon: IconTheme.merge(
          data: IconThemeData(size: iconSize, color: Colors.white),
          child: icon,
        ),
      ),
    );
    if (enabled) return button;
    return Opacity(opacity: PlayerTokens.mobileDisabledOpacity, child: button);
  }
}

/// Glass pill used for the OP/ED skip action in desktop and mobile overlays.
class PlayerSkipButton extends StatelessWidget {
  const PlayerSkipButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.reduceTransparency,
  });

  final String label;
  final VoidCallback onPressed;
  final bool reduceTransparency;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      reduceTransparency: reduceTransparency,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: SizedBox(
        height: PlayerChromeMetrics.skipButtonHeight,
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: PlayerTokens.ivory,
            minimumSize: const Size(0, PlayerChromeMetrics.skipButtonHeight),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const StadiumBorder(),
          ),
          onPressed: onPressed,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.skipForward, size: 20, color: PlayerTokens.ivory),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: AppTypography.title.copyWith(
                    color: PlayerTokens.ivory,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
