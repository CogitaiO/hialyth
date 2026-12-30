import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../providers/library_provider.dart';
import '../../theme/app_icons.dart';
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
/// Left side: menu button (when a drawer or no sidebar is available).
/// Right side: per-library actions. The Anime/Manga switch lives in the
/// shared bottom [LibraryModeTiles] bar owned by the shell.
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
            const Spacer(),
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
