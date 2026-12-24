# M5 — Full Riverpod Notifier migration (2026-12-24)

Branched `refactor/riverpod-notifier` from `chore/riverpod-3-compatibility`
(`60f6a9a`).

## Summary of changes

- **Removed all legacy Riverpod providers:** No `StateNotifier`,
  `StateNotifierProvider`, `StateProvider`, or `package:flutter_riverpod/legacy.dart`
  imports remain in `lib/` or `test/` (18 legacy declarations migrated:
  14 `StateNotifierProvider` + 4 `StateProvider`).
- **UI state providers (`lib/providers/library_provider.dart`):**
  - `searchQueryProvider`, `libraryDrawerOpenProvider` (autoDispose),
    `selectedSidebarIndexProvider`, `selectedCollectionProvider` now use
    `NotifierProvider` with explicit mutators (`setQuery`, `setOpen`, `select`).
  - `libraryViewProvider` migrated from `StateNotifierProvider` to
    `NotifierProvider<LibraryViewController, LibraryView>` with injected-provider
    constructor `LibraryViewController.fromProvider`; `sortBy`/`showList`
    preserved.
  - Updated all UI call sites (`library_screen.dart`, `library_drawer.dart`,
    `phone_library_header.dart`) and tests to use the new mutators instead of
    writing `.notifier.state` externally.
- **Settings and folders (`lib/providers/settings_provider.dart`, `manga_provider.dart`):**
  - `savedFoldersProvider`, `settingsProvider`, `mangaFoldersProvider`,
    `mangaAutoMergeProvider`, `mangaCollapseDownloadCopiesProvider`,
    `mangaIgnoredEntriesProvider`, `mangaDuplicateHintDismissedProvider`,
    `mediaLibraryModeProvider`, `mangaReaderModeProvider`,
    `mangaLibraryListProvider` migrated to `NotifierProvider` with `.fromProvider`
    constructors reading dependencies inside `build()`.
  - Direct constructors accepting `SharedPreferences` / `MangaPreferences`
    preserved for existing unit tests through `StandaloneNotifier`.
- **`lib/providers/standalone_notifier.dart`:** Small base for controllers
  instantiated directly in tests: delegates `state`/`mounted` to Riverpod when
  attached (`build()` calls `attach`), or to local state/flags when constructed
  directly. Exposes `latestState` for safe disposal finalization.
- **Long-lived controllers (`manga_provider.dart`, `scan_provider.dart`, `player/player_provider.dart`):**
  - `mangaScanProvider` → `NotifierProvider<MangaScanController, MangaScanState>`;
    `build()` reads dependencies and never launches a scan; `ref.onDispose`
    cancels/abandons active operations; `dispose()` retained for direct tests.
  - `scanProvider` → `NotifierProvider<ScanController, ScanState>`; `ref.onDispose`
    completes cancellation and aborts active scans.
  - `playerProvider` → `NotifierProvider.autoDispose<PlayerNotifier, AppPlayerState>`;
    `build()` initializes engine/progress/Discord/lifecycle only on first build,
    watches repository/prefs (supports rebuild after provider disposal cleanup
    by resetting transient counters/timers/queue), registers settings listener
    only for provider-created instances, and uses `latestState` in cleanup.
    Standalone test instances retain the existing constructor signature and
    subclasses; provider overrides now pass `() => notifier` (NotifierProvider
    override signature).
  - Added provider-lifecycle regression tests: `test/player_loading_test.dart`
    (autoDispose cleanup disposes once, manual late dispose is a no-op) and
    `test/manga_scan_operations_test.dart` (disposing the provider during a
    blocked scan cancels before reconciliation).

## Verification (2026-12-24)

- `tool/mem_run.sh ~/flutter-sdk-3.50.4/bin/flutter analyze --no-pub` — clean.
- `tool/mem_run.sh ~/flutter-sdk-3.50.4/bin/flutter test --no-pub -j 2
  --dart-define=MANGA_CBZ_FIXTURE_DIR=...` — **414 passed** (including all
  pre-existing concurrency, golden, widget, and real-CBZ fixture tests plus the
  two new lifecycle tests).
- `tool/mem_run.sh ~/flutter-sdk-3.50.4/bin/flutter test --no-pub -j 2
  --exclude-tags slow` — **315 passed**, 1 skipped (`MANGA_CBZ_FIXTURE_DIR`).
- `tool/mem_run.sh ~/flutter-sdk-3.50.4/bin/flutter build apk --debug --no-pub
  --target-platform android-arm64` — passed.
- `grep` confirms zero occurrences of `StateNotifier`, `StateProvider`, or
  `package:flutter_riverpod/legacy.dart` in `lib/` and `test/` (outside
  historical M4 report).
