import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../providers/library_provider.dart';
import '../../providers/manga_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import 'library_drawer_host.dart';

/// Fixed height of the shared library toolbar. 56 dp keeps 48 x 48 targets
/// comfortable under the finger while staying compact above the content.
const double kLibraryToolbarHeight = 56;

/// Opens the library search row and focuses its field after the next frame.
void openLibrarySearch(BuildContext context, WidgetRef ref) {
  ref.read(librarySearchOpenProvider.notifier).setOpen(true);
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    ref.read(librarySearchEditingProvider).focusNode.requestFocus();
  });
}

/// Collapses the library search row, releases focus and hides the keyboard.
/// The committed query is deliberately preserved.
void closeLibrarySearch(WidgetRef ref) {
  ref.read(librarySearchOpenProvider.notifier).close();
  ref.read(librarySearchEditingProvider).focusNode.unfocus();
  FocusManager.instance.primaryFocus?.unfocus();
}

/// Shared library toolbar used by both Anime and Manga libraries.
///
/// Left side: menu button (when a drawer or no sidebar is available) and the
/// Anime/Manga switch in a fixed position. Right side: per-library actions.
class LibraryToolbar extends StatelessWidget {
  const LibraryToolbar({
    super.key,
    required this.showMenu,
    required this.actions,
  });

  final bool showMenu;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('library-toolbar'),
      height: kLibraryToolbarHeight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        child: Row(
          children: [
            if (showMenu)
              LibraryToolbarAction(
                key: const ValueKey('library-menu-button'),
                icon: const Icon(AppIcons.menu, size: 22),
                tooltip: context.l10n.libraryNavigation,
                onTap: () => LibraryDrawerHost.open(context),
              ),
            if (showMenu) const SizedBox(width: AppSpacing.xxs),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => Align(
                  alignment: Alignment.centerLeft,
                  child: _MediaModeSwitch(maxWidth: constraints.maxWidth),
                ),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

class LibraryToolbarAction extends StatelessWidget {
  const LibraryToolbarAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      isSelected: selected,
      icon: icon,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        fixedSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
        foregroundColor: selected ? scheme.primary : tokens.textSecondary,
        backgroundColor: selected
            ? scheme.primary.withValues(alpha: .16)
            : Colors.transparent,
      ),
    );
  }
}

class LibrarySearchButton extends ConsumerWidget {
  const LibrarySearchButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(librarySearchOpenProvider);
    final query = ref.watch(searchQueryProvider);
    final scheme = Theme.of(context).colorScheme;
    final tokens = context.appTheme;
    final showDot = query.isNotEmpty && !open;
    return LibraryToolbarAction(
      key: const ValueKey('library-search-button'),
      tooltip: context.l10n.librarySearch,
      selected: open,
      onTap: () {
        if (open) {
          closeLibrarySearch(ref);
        } else {
          openLibrarySearch(context, ref);
        }
      },
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(AppIcons.search, size: 22),
          if (showDot)
            Positioned(
              key: const ValueKey('library-search-active-dot'),
              top: -2,
              right: -2,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.pageSurface, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class LibrarySearchField extends ConsumerWidget {
  const LibrarySearchField({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editing = ref.watch(librarySearchEditingProvider);
    final tokens = context.appTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: TextField(
        key: const ValueKey('library-search-field'),
        controller: editing.controller,
        focusNode: editing.focusNode,
        textInputAction: TextInputAction.search,
        onChanged: editing.onChanged,
        style: Theme.of(context).textTheme.bodyLarge,
        decoration: InputDecoration(
          hintText: context.l10n.librarySearchHint,
          prefixIcon: Icon(AppIcons.search, size: 21, color: tokens.textMuted),
          filled: true,
          fillColor: tokens.container,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            borderSide: BorderSide(
              color: scheme.primary.withValues(alpha: .7),
              width: 1.5,
            ),
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: editing.controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: context.l10n.libraryClearSearch,
                    icon: const Icon(AppIcons.close),
                    onPressed: editing.clear,
                  ),
          ),
        ),
      ),
    );
  }
}

class _MediaModeSwitch extends ConsumerWidget {
  const _MediaModeSwitch({required this.maxWidth});

  final double maxWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(mediaLibraryModeProvider);
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final labelStyle = theme.textTheme.labelLarge!.copyWith(
      fontWeight: FontWeight.w600,
    );
    final measureStyle = labelStyle.copyWith(fontWeight: FontWeight.w700);
    double measure(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: measureStyle),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final animeLabel = l10n.libraryMediaAnime;
    final mangaLabel = l10n.libraryMediaManga;
    final animeWidth = measure(animeLabel);
    final mangaWidth = measure(mangaLabel);
    const segmentGap = AppSpacing.xxs;
    double widthForLabel(double labelWidth) =>
        (18 + AppSpacing.xxs + labelWidth + AppSpacing.xs * 2 + 4).clamp(
          48.0,
          double.infinity,
        );
    final animeSegmentWidth = widthForLabel(animeWidth);
    final mangaSegmentWidth = widthForLabel(mangaWidth);
    final showLabels =
        maxWidth >= animeSegmentWidth + mangaSegmentWidth + segmentGap;
    final selectedIconColor = theme.colorScheme.primary;
    final unselectedIconColor = context.appTheme.textSecondary;

    if (maxWidth < 96) {
      final isAnime = mode == MediaLibraryMode.anime;
      return SizedBox(
        width: 48,
        height: 48,
        child: PopupMenuButton<MediaLibraryMode>(
          key: const ValueKey('media-mode-compact'),
          tooltip: l10n.libraryMediaSwitchLabel,
          initialValue: mode,
          padding: EdgeInsets.zero,
          iconSize: 22,
          icon: Icon(
            isAnime ? AppIcons.videoLibrarySelected : AppIcons.imageSelected,
            color: theme.colorScheme.primary,
          ),
          onSelected: (next) =>
              ref.read(mediaLibraryModeProvider.notifier).setMode(next),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: MediaLibraryMode.anime,
              child: Row(
                children: [
                  const Icon(AppIcons.videoLibrary, size: 18),
                  const SizedBox(width: AppSpacing.xs),
                  Text(l10n.libraryMediaAnime),
                ],
              ),
            ),
            PopupMenuItem(
              value: MediaLibraryMode.manga,
              child: Row(
                children: [
                  const Icon(AppIcons.image, size: 18),
                  const SizedBox(width: AppSpacing.xs),
                  Text(l10n.libraryMediaManga),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget button({
      required Key key,
      required String label,
      required double width,
      required IconData icon,
      required IconData selectedIcon,
      required bool selected,
      required VoidCallback onTap,
    }) {
      final duration = AppMotion.resolveDuration(context, AppMotion.normal);
      final scheme = theme.colorScheme;
      final tokens = context.appTheme;
      return SizedBox(
        key: key,
        width: width,
        height: 48,
        child: Semantics(
          button: true,
          enabled: true,
          selected: selected,
          label: label,
          onTap: onTap,
          child: ExcludeSemantics(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadii.pill),
                onTap: onTap,
                child: Center(
                  child: AnimatedContainer(
                    duration: duration,
                    curve: AppMotion.enter,
                    height: 36,
                    width: width,
                    padding: EdgeInsets.symmetric(
                      horizontal: showLabels ? AppSpacing.xs : 0,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? scheme.primaryContainer
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      border: Border.all(
                        color: selected
                            ? scheme.primary.withValues(alpha: .7)
                            : Colors.transparent,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          selected ? selectedIcon : icon,
                          size: 18,
                          color: selected
                              ? selectedIconColor
                              : unselectedIconColor,
                        ),
                        if (showLabels) ...[
                          const SizedBox(width: AppSpacing.xxs),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: labelStyle.copyWith(
                                color: selected
                                    ? tokens.textPrimary
                                    : tokens.textSecondary,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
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

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(
          key: const ValueKey('media-mode-anime'),
          label: animeLabel,
          width: showLabels ? animeSegmentWidth : 48.0,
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
        const SizedBox(width: segmentGap),
        button(
          key: const ValueKey('media-mode-manga'),
          label: mangaLabel,
          width: showLabels ? mangaSegmentWidth : 48.0,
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
      ],
    );
  }
}
