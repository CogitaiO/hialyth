import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../providers/library_provider.dart';
import '../../providers/manga_provider.dart';
import '../../providers/media_collections.dart';
import '../../providers/media_library_mode.dart';
import '../../providers/scan_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import '../debug/showcase_console_screen.dart';
import '../settings/settings_screen.dart';
import 'library_destinations.dart';
import 'library_drawer_host.dart';
import 'library_filters.dart';
import 'library_folder_actions.dart';
import 'media_folder_actions.dart';
import 'scan_status_banner.dart';

class LibraryDrawer extends ConsumerWidget {
  const LibraryDrawer({super.key, this.showcaseMode = false, this.mode});

  final bool showcaseMode;
  final MediaLibraryMode? mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final mode = this.mode ?? ref.watch(mediaLibraryModeProvider);
    final width = (MediaQuery.sizeOf(context).width * .86).clamp(264.0, 320.0);

    return Drawer(
      width: width,
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
      ),
      child: ColoredBox(
        color: tokens.container,
        child: SafeArea(
          child: Column(
            children: [
              _DrawerHeader(
                subtitle: mode == MediaLibraryMode.anime
                    ? context.l10n.libraryMediaAnime
                    : context.l10n.libraryMediaManga,
              ),
              Expanded(
                child: _DrawerBody(
                  manga: mode == MediaLibraryMode.manga,
                  showcaseMode: showcaseMode,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DrawerHeader extends StatelessWidget {
  const _DrawerHeader({required this.subtitle});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: tokens.brandSurface,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(AppIcons.appLogo, color: tokens.accentInk, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.appTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge!
                      .copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: tokens.textMuted),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: const Icon(AppIcons.close, size: 20),
            constraints: const BoxConstraints.tightFor(width: 48, height: 48),
            padding: EdgeInsets.zero,
            onPressed: () => LibraryDrawerHost.close(context),
          ),
        ],
      ),
    );
  }
}

class _DrawerSectionHeader extends StatelessWidget {
  const _DrawerSectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: tokens.textMuted, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _DrawerBody extends ConsumerWidget {
  const _DrawerBody({required this.manga, required this.showcaseMode});
  final bool manga;
  final bool showcaseMode;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collections = ref.watch(mediaCollectionNamesProvider);
    final destinations = manga
        ? LibraryDestinations.manga(
            context,
            ref,
            ref.watch(mangaLibraryProvider).value ?? const [],
            collections,
          )
        : LibraryDestinations.anime(context, ref, collections);
    final selected = destinations.selected;
    final folders = manga
        ? ref.watch(mangaFoldersProvider)
        : ref.watch(savedFoldersProvider);
    final running = manga
        ? ref.watch(mangaScanProvider).running
        : ref.watch(scanProvider).running;
    final selectedCollection = manga
        ? ref.watch(mangaShelfProvider).collection
        : ref.watch(selectedCollectionProvider);
    Widget destination(int index) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _DrawerDestination(
        key: manga && index > 0 && index < 5
            ? ValueKey(
                'manga-filter-${const ['', 'active', 'planned', 'completed', 'dropped'][index]}',
              )
            : null,
        label: destinations.items[index].$1,
        icon: destinations.items[index].$2,
        count: destinations.items[index].$3,
        selected: selected == index,
        onTap: () {
          destinations.select(index);
          LibraryDrawerHost.close(context);
        },
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final browse = <Widget>[
          Row(
            children: [
              Expanded(
                child: _DrawerSectionHeader(context.l10n.libraryDrawerBrowse),
              ),
              if (!manga) const LibrarySortMenu(),
            ],
          ),
          destination(0),
          destination(5),
          if (selected == 5 && collections.isNotEmpty)
            for (final collection in collections)
              _CollectionDestination(
                name: collection,
                selected: selectedCollection == collection,
                onTap: () {
                  if (manga) {
                    ref
                        .read(mangaShelfProvider.notifier)
                        .select(collection: collection);
                  } else {
                    ref
                        .read(selectedCollectionProvider.notifier)
                        .select(collection);
                  }
                  LibraryDrawerHost.close(context);
                },
              ),
          const SizedBox(height: 4),
          _DrawerSectionHeader(context.l10n.libraryDrawerStatus),
          destination(1),
          destination(2),
          destination(3),
          destination(4),
        ];
        final actions = <Widget>[
          if (!manga)
            const ScanStatusBanner(margin: EdgeInsets.only(bottom: 8)),
          _DrawerDestination(
            key: ValueKey(
              manga ? 'manga-drawer-add-folder' : 'drawer-add-folder',
            ),
            label: manga
                ? context.l10n.mangaAddFolder
                : context.l10n.libraryAddFolder,
            icon: AppIcons.addFolder,
            selected: false,
            onTap: running
                ? null
                : () {
                    LibraryDrawerHost.close(context);
                    unawaited(
                      manga
                          ? addMangaFolder(context, ref)
                          : addLibraryFolder(context, ref),
                    );
                  },
          ),
          const SizedBox(height: 8),
          _DrawerDestination(
            key: ValueKey(
              manga ? 'manga-drawer-rescan' : 'anime-drawer-rescan',
            ),
            label: manga ? context.l10n.mangaRescan : context.l10n.animeRescan,
            icon: AppIcons.rescan,
            selected: false,
            busy: running,
            onTap: running || folders.isEmpty
                ? null
                : () {
                    if (manga) {
                      ref.read(mangaScanProvider.notifier).rescanAll();
                      LibraryDrawerHost.close(context);
                    } else {
                      ref.read(scanProvider.notifier).scan(folders);
                    }
                  },
          ),
          const SizedBox(height: 8),
          _DrawerDestination(
            key: ValueKey(
              manga ? 'manga-drawer-folders' : 'anime-drawer-folders',
            ),
            label: manga
                ? context.l10n.mangaFolders
                : context.l10n.animeFolders,
            icon: AppIcons.folder,
            selected: false,
            onTap: () => manga
                ? openMangaFoldersSheet(context, closeDrawer: true)
                : openAnimeFoldersSheet(context, closeDrawer: true),
          ),
          const SizedBox(height: 8),
          _DrawerDestination(
            label: context.l10n.settingsTitle,
            icon: AppIcons.settings,
            selected: false,
            onTap: () {
              LibraryDrawerHost.close(context);
              Navigator.push(
                context,
                AppMotion.pageRoute(
                  context,
                  builder: (_) => const SettingsScreen(),
                ),
              );
            },
          ),
          if (showcaseMode) ...[
            const SizedBox(height: 8),
            _DrawerDestination(
              key: const ValueKey('drawer-showcase-console'),
              label: 'Showcase developer console',
              icon: AppIcons.fileFormat,
              selected: false,
              onTap: () {
                LibraryDrawerHost.close(context);
                Navigator.push(
                  context,
                  AppMotion.pageRoute(
                    context,
                    builder: (_) => const ShowcaseConsoleScreen(),
                  ),
                );
              },
            ),
          ],
        ];
        const padding = EdgeInsets.all(12);
        if (bounds.maxHeight <
            (showcaseMode ? 485 : 425) *
                MediaQuery.textScalerOf(context).scale(1)) {
          return SingleChildScrollView(
            padding: padding,
            child: Column(children: [...browse, ...actions]),
          );
        }
        return Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: browse,
                ),
              ),
            ),
            Padding(
              padding: padding,
              child: Column(children: actions),
            ),
          ],
        );
      },
    );
  }
}

class _DrawerDestination extends StatelessWidget {
  const _DrawerDestination({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.count,
    this.busy = false,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final int? count;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    final fill = selected ? tokens.drawerSelectedSurface : tokens.containerHigh;
    final ink = selected ? tokens.accentInk : tokens.textSecondary;

    return AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotion.normal),
      curve: AppMotion.enter,
      height: 52,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Semantics(
            selected: selected,
            button: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Icon(icon, size: 21, color: ink),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium!.copyWith(
                        color: selected
                            ? tokens.textPrimary
                            : tokens.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (busy)
                    SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.textMuted,
                      ),
                    )
                  else if (count != null)
                    Text(
                      '$count',
                      style: Theme.of(context).textTheme.labelSmall!.copyWith(
                        color: selected
                            ? tokens.textSecondary
                            : tokens.textMuted,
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

class _CollectionDestination extends StatelessWidget {
  const _CollectionDestination({
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.appTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? tokens.containerHigh : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
            child: Row(
              children: [
                Icon(
                  AppIcons.folder,
                  size: 18,
                  color: selected
                      ? Theme.of(context).colorScheme.primary
                      : tokens.textMuted,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                      color: selected
                          ? tokens.textPrimary
                          : tokens.textSecondary,
                    ),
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
