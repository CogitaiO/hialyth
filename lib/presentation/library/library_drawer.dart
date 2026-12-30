import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/l10n.dart';
import '../../domain/anime.dart';
import '../../domain/media_status.dart';
import '../../providers/library_provider.dart';
import '../../providers/manga_provider.dart';
import '../../providers/media_collections.dart';
import '../../providers/media_library_mode.dart';
import '../../providers/scan_provider.dart';
import '../../providers/settings_provider.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_theme_extension.dart';
import '../manga/manga_folder_actions.dart';
import '../manga/reading_status.dart';
import '../settings/settings_screen.dart';
import '../debug/showcase_console_screen.dart';
import 'library_drawer_host.dart';
import 'library_folder_actions.dart';
import 'scan_status_banner.dart';

class LibraryDrawer extends ConsumerWidget {
  const LibraryDrawer({super.key, this.showcaseMode = false});

  final bool showcaseMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final mode = ref.watch(mediaLibraryModeProvider);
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
                    ? context.l10n.libraryTitle
                    : context.l10n.libraryMediaManga,
              ),
              Expanded(
                child: mode == MediaLibraryMode.anime
                    ? _AnimeDrawerBody(showcaseMode: showcaseMode)
                    : _MangaDrawerBody(showcaseMode: showcaseMode),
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

class _AnimeDrawerBody extends ConsumerWidget {
  const _AnimeDrawerBody({required this.showcaseMode});

  final bool showcaseMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedSidebarIndexProvider);
    final statusCounts = ref.watch(libraryStatusCountsProvider);
    final collections = ref.watch(mediaCollectionNamesProvider);
    final folders = ref.watch(savedFoldersProvider);
    final running = ref.watch(scanProvider).running;

    final destinations = [
      (context.l10n.libraryAllTitles, AppIcons.all),
      (context.l10n.libraryWatching, AppIcons.watching),
      (context.l10n.libraryPlanned, AppIcons.planned),
      (context.l10n.libraryCompleted, AppIcons.completed),
      (context.l10n.libraryDropped, AppIcons.dropped),
      (context.l10n.libraryCollections, AppIcons.collections),
    ];
    final counts = [
      statusCounts.total,
      statusCounts.countFor(AnimeStatus.watching),
      statusCounts.countFor(AnimeStatus.planned),
      statusCounts.countFor(AnimeStatus.completed),
      statusCounts.countFor(AnimeStatus.dropped),
      collections.length,
    ];

    void select(int index) {
      ref.read(selectedSidebarIndexProvider.notifier).select(index);
      if (index == 5 && ref.read(selectedCollectionProvider) == null) {
        if (collections.isNotEmpty) {
          ref
              .read(selectedCollectionProvider.notifier)
              .select(collections.first);
        }
      }
      LibraryDrawerHost.close(context);
    }

    Widget destination(int index) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _DrawerDestination(
        label: destinations[index].$1,
        icon: destinations[index].$2,
        count: counts[index],
        selected: selected == index,
        onTap: () => select(index),
      ),
    );

    final scanState = ref.watch(scanProvider);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            children: [
              _DrawerSectionHeader(context.l10n.libraryDrawerBrowse),
              destination(0),
              destination(5),
              if (selected == 5 && collections.isNotEmpty)
                for (final collection in collections)
                  _CollectionDestination(
                    name: collection,
                    selected:
                        ref.watch(selectedCollectionProvider) == collection,
                    onTap: () {
                      ref
                          .read(selectedCollectionProvider.notifier)
                          .select(collection);
                      LibraryDrawerHost.close(context);
                    },
                  ),
              const SizedBox(height: 4),
              _DrawerSectionHeader(context.l10n.libraryDrawerStatus),
              destination(1),
              destination(2),
              destination(3),
              destination(4),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Column(
            children: [
              const ScanStatusBanner(margin: EdgeInsets.only(bottom: 8)),
              _DrawerDestination(
                key: const ValueKey('drawer-add-folder'),
                label: context.l10n.libraryAddFolder,
                icon: AppIcons.addFolder,
                selected: false,
                onTap: scanState.running
                    ? null
                    : () {
                        LibraryDrawerHost.close(context);
                        unawaited(addLibraryFolder(context, ref));
                      },
              ),
              const SizedBox(height: 8),
              _DrawerDestination(
                label: context.l10n.settingsRescanLibrary,
                icon: AppIcons.rescan,
                selected: false,
                busy: running,
                onTap: running || folders.isEmpty
                    ? null
                    : () => ref.read(scanProvider.notifier).scan(folders),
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
            ],
          ),
        ),
      ],
    );
  }
}

class _MangaDrawerBody extends ConsumerWidget {
  const _MangaDrawerBody({required this.showcaseMode});

  final bool showcaseMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(mangaFoldersProvider);
    final scan = ref.watch(mangaScanProvider);
    final shelf = ref.watch(mangaShelfProvider);
    final collections = ref.watch(mediaCollectionNamesProvider);
    void select({MediaStatus? status, String? collection}) {
      ref
          .read(mangaShelfProvider.notifier)
          .select(status: status, collection: collection);
      LibraryDrawerHost.close(context);
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            children: [
              _DrawerSectionHeader(context.l10n.libraryDrawerBrowse),
              _DrawerDestination(
                label: context.l10n.libraryAllTitles,
                icon: AppIcons.all,
                selected: shelf.collection == null && shelf.status == null,
                onTap: () => select(),
              ),
              for (final status in MediaStatus.values) ...[
                const SizedBox(height: AppSpacing.xs),
                _DrawerDestination(
                  key: ValueKey('manga-filter-${status.name}'),
                  label: status.readingLabel(context),
                  icon: status.readingIcon,
                  selected: shelf.status == status,
                  onTap: () => select(status: status),
                ),
              ],
              if (collections.isNotEmpty)
                _DrawerSectionHeader(context.l10n.libraryCollections),
              for (final name in collections)
                _CollectionDestination(
                  name: name,
                  selected: shelf.collection == name,
                  onTap: () => select(collection: name),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: Column(
            children: [
              _DrawerDestination(
                key: const ValueKey('manga-drawer-add-folder'),
                label: context.l10n.mangaAddFolder,
                icon: AppIcons.addFolder,
                selected: false,
                onTap: scan.running
                    ? null
                    : () {
                        LibraryDrawerHost.close(context);
                        unawaited(addMangaFolder(context, ref));
                      },
              ),
              const SizedBox(height: 8),
              _DrawerDestination(
                key: const ValueKey('manga-drawer-rescan'),
                label: context.l10n.mangaRescan,
                icon: AppIcons.rescan,
                selected: false,
                busy: scan.running,
                onTap: folders.isEmpty || scan.running
                    ? null
                    : () {
                        final notifier = ref.read(mangaScanProvider.notifier);
                        LibraryDrawerHost.close(context);
                        notifier.rescanAll();
                      },
              ),
              const SizedBox(height: 8),
              _DrawerDestination(
                key: const ValueKey('manga-drawer-folders'),
                label: context.l10n.mangaFolders,
                icon: AppIcons.folder,
                selected: false,
                onTap: () {
                  unawaited(openMangaFoldersSheet(context, closeDrawer: true));
                },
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
            ],
          ),
        ),
      ],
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
