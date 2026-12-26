import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/library_provider.dart';
import '../../providers/media_library_mode.dart';
import '../../theme/app_breakpoints.dart';
import '../../theme/app_theme_extension.dart';
import '../library_screen.dart';
import '../manga/manga_library_screen.dart';
import 'library_drawer.dart';
import 'library_drawer_host.dart';
import 'library_mode_tiles.dart';

/// Top-level library host with an IndexedStack so both libraries keep their
/// scroll/filter state. One shared bottom Anime/Manga switcher and one drawer
/// host serve both modes.
class MediaLibraryShell extends ConsumerWidget {
  const MediaLibraryShell({super.key, this.showcaseMode = false});

  final bool showcaseMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.appTheme;
    final mode = ref.watch(mediaLibraryModeProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < AppBreakpoints.compact;
        final showDrawer = compact || mode == MediaLibraryMode.manga;
        return LibraryDrawerHost(
          drawer: showDrawer ? LibraryDrawer(showcaseMode: showcaseMode) : null,
          edgeDragWidth: compact ? constraints.maxWidth * .5 : null,
          scrimColor: Colors.black.withValues(alpha: .62),
          onDrawerChanged: (open) =>
              ref.read(libraryDrawerOpenProvider.notifier).setOpen(open),
          child: Scaffold(
            backgroundColor: tokens.pageSurface,
            body: SafeArea(
              bottom: false,
              child: IndexedStack(
                index: mode == MediaLibraryMode.anime ? 0 : 1,
                children: [
                  LibraryScreen(showcaseMode: showcaseMode),
                  const MangaLibraryScreen(),
                ],
              ),
            ),
            bottomNavigationBar: const LibraryModeTiles(),
          ),
        );
      },
    );
  }
}
