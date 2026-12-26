import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../providers/media_library_mode.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';

/// Height of the visual tile in the shared bottom Anime/Manga switch.
const double kLibraryModeTileHeight = 60;

/// Shared bottom Anime/Manga switcher rendered as two equal tiles.
///
/// Owned by [MediaLibraryShell] so both libraries share one persistent control
/// below the content and above the system navigation inset.
class LibraryModeTiles extends ConsumerWidget {
  const LibraryModeTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(mediaLibraryModeProvider);
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final tokens = context.appTheme;
    return ColoredBox(
      color: tokens.pageSurface,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: AppSpacing.xs),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.xs,
          ),
          child: Align(
            alignment: Alignment.center,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Row(
                children: [
                  Expanded(
                    child: _ModeTile(
                      key: const ValueKey('media-mode-anime'),
                      label: context.l10n.libraryMediaAnime,
                      icon: AppIcons.videoLibrary,
                      selectedIcon: AppIcons.videoLibrarySelected,
                      selected: mode == MediaLibraryMode.anime,
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        ref
                            .read(mediaLibraryModeProvider.notifier)
                            .setMode(MediaLibraryMode.anime);
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: _ModeTile(
                      key: const ValueKey('media-mode-manga'),
                      label: context.l10n.libraryMediaManga,
                      icon: AppIcons.image,
                      selectedIcon: AppIcons.imageSelected,
                      selected: mode == MediaLibraryMode.manga,
                      onTap: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        ref
                            .read(mediaLibraryModeProvider.notifier)
                            .setMode(MediaLibraryMode.manga);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    super.key,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = context.appTheme;
    final duration = AppMotion.resolveDuration(context, AppMotion.normal);
    final radius = BorderRadius.circular(AppRadii.xl);
    final labelStyle = theme.textTheme.labelLarge!.copyWith(
      color: selected ? tokens.textPrimary : tokens.textSecondary,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
    );
    return Semantics(
      button: true,
      enabled: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: SizedBox(
          height: kLibraryModeTileHeight,
          child: AnimatedContainer(
            duration: duration,
            curve: AppMotion.enter,
            decoration: BoxDecoration(
              color: selected
                  ? Color.alphaBlend(
                      scheme.primary.withValues(alpha: .24),
                      tokens.containerHigh,
                    )
                  : tokens.container,
              borderRadius: radius,
              border: Border.all(
                color: selected
                    ? scheme.primary.withValues(alpha: .7)
                    : tokens.borderSubtle,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                borderRadius: radius,
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        selected ? selectedIcon : icon,
                        size: 22,
                        color: selected ? scheme.primary : tokens.textSecondary,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: labelStyle,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
