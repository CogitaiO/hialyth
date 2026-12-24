import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../providers/manga_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import '../library_screen.dart';
import '../manga/manga_library_screen.dart';

/// Top-level library host with the temporary Anime | Manga switch and an
/// IndexedStack so both libraries keep their scroll/filter state.
class MediaLibraryShell extends ConsumerWidget {
  const MediaLibraryShell({super.key, this.showcaseMode = false});

  final bool showcaseMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final mode = ref.watch(mediaLibraryModeProvider);
    return Scaffold(
      backgroundColor: tokens.pageSurface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _MediaModeBar(
              mode: mode,
              onChanged: (next) =>
                  ref.read(mediaLibraryModeProvider.notifier).setMode(next),
            ),
            Expanded(
              child: IndexedStack(
                index: mode == MediaLibraryMode.anime ? 0 : 1,
                children: [
                  LibraryScreen(showcaseMode: showcaseMode),
                  const MangaLibraryScreen(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaModeBar extends StatelessWidget {
  const _MediaModeBar({required this.mode, required this.onChanged});

  final MediaLibraryMode mode;
  final ValueChanged<MediaLibraryMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final l10n = context.l10n;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: tokens.titleBarSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Semantics(
        container: true,
        label: l10n.libraryMediaSwitchLabel,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Row(
              children: [
                Expanded(
                  child: _MediaModeButton(
                    key: const ValueKey('media-mode-anime'),
                    label: l10n.libraryMediaAnime,
                    icon: AppIcons.videoLibrary,
                    selected: mode == MediaLibraryMode.anime,
                    onTap: () => onChanged(MediaLibraryMode.anime),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: _MediaModeButton(
                    key: const ValueKey('media-mode-manga'),
                    label: l10n.libraryMediaManga,
                    icon: AppIcons.image,
                    selected: mode == MediaLibraryMode.manga,
                    onTap: () => onChanged(MediaLibraryMode.manga),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaModeButton extends StatelessWidget {
  const _MediaModeButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    final duration = AppMotion.resolveDuration(context, AppMotion.normal);
    final content = AnimatedContainer(
      duration: duration,
      curve: AppMotion.enter,
      constraints: const BoxConstraints(minHeight: 48, minWidth: 96),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      decoration: BoxDecoration(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: selected ? scheme.primary : tokens.textSecondary),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: selected ? scheme.primary : tokens.textSecondary,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      enabled: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: content,
          ),
        ),
      ),
    );
  }
}
