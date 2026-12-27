# AGENTS.md

## Overview

Flutter media player and manga reader for managing and watching local anime and reading local manga. Android is the current development target; desktop sources are retained. Built with Flutter (`.fvmrc` pins `3.50.4`), Isar (embedded database), MediaKit (libmpv playback), and Riverpod 3 (state management).

**Project name:** Hialyth (formerly Nekaido). Legacy identifiers such as `nekaido_pre`, `NekaidoLogs`, and the current in-app title may remain until a dedicated rename; do not rename them opportunistically.

## Development Plan

[`ROADMAP.md`](ROADMAP.md) governs the Android-first work queue. Before implementation, start with its first ready milestone unless the user assigns another. Make routine choices within that milestone; get approval before changing agreed behavior, scope, or order. Record code/plan discrepancies and continue independent work within scope while the affected decision is pending. Mark a milestone complete only after its acceptance checks pass, and record how they were verified.

For UI work:
- Read the local design brief before UI work when available. Owner worktrees share `../hialyth-internal/DESIGN.md`; otherwise use `docs/DESIGN.md` if provided. If neither is available, follow the public roadmap and existing theme and ask before changing the visual direction.
- Use the visual tokens and conventions in `lib/theme/`. The roadmap determines which changes are in scope.
- Ignore `docs/archive/` (outdated historical documents).

## Git Workflow

- Start task branches from an up-to-date `develop`. Integrate accepted work into `develop` after tests. Keep `master` for stable releases. Use separate worktrees for parallel tasks and run heavy checks one at a time across all worktrees.
- Before every public beta, open a pull request targeting `develop` with the release changes, version and changelog. Wait for required checks and review, then verify the PR has merged into `origin/develop`. Only then create and push the beta tag on the reviewed integration commit. If integration is blocked, report the PR link and blocker and leave the beta untagged.
- Stable tags belong on `master`. Keep experimental builds untagged. Never reuse a published tag or build number.
- Internal plans and audit reports belong in the separate local `../hialyth-internal` repository when available. Never include these documents in public commits. Check the entire outgoing history before publishing: ignoring a file does not remove earlier commits. Transfer only reviewed changes from branches containing internal documents.

- Create a new branch for each reasonably significant, distinct task; use judgment for minor work.
- Before switching branches, ensure all existing changes are committed so they cannot carry over into another branch. Never commit, stash, discard, or otherwise move existing changes without the user's explicit authorization. If the working tree is not clean, ask the user how to proceed before switching.
- The user authorizes the agent to create commits in this project without asking for separate confirmation for each commit. This standing authorization does not authorize pushing; push only when the user explicitly requests it.

## Essential Commands

- **Dependencies**: `flutter pub get`
- **Code Generation**: `dart run build_runner build --delete-conflicting-outputs`
  - Required after changing `lib/domain/anime.dart` or `lib/domain/manga.dart`. Generates `lib/domain/anime.g.dart` and `lib/domain/manga.g.dart`.
  - Run `flutter gen-l10n` (configured in `l10n.yaml`) after changing `lib/l10n/app_en.arb`.
- **Analyze**: `flutter analyze`
  - Configured in `analysis_options.yaml` (`**/*.g.dart` and platform/build directories are excluded).
- **Format**: `dart format lib/`
- **Launcher Icons**: `dart run flutter_launcher_icons`
- **Run**: `flutter run -d <platform>` (`windows`, `linux`)
- **Tests**: See [Testing](#testing) below; unit, parser, model, and widget/golden tests live in `test/`.

## Testing

Run targeted tests by default instead of the full suite after every edit:

- **Affected file / test**: `flutter test --no-pub test/manga_scanner_test.dart`
  or filter by name: `flutter test --no-pub test/manga_reader_test.dart --plain-name "LTR taps"`.
  Pass several paths for related files; add `--fail-fast` while debugging.
- **Fast contour** (excludes `slow`-tagged widget/golden suites):
  `flutter test --no-pub --exclude-tags slow`
- **Full suite** (before merge / in CI): `flutter test --no-pub -j 4`
  (use `-j 2` when an IDE, browser or other agents are open). Do not let
  Flutter use all cores on a 16 GB laptop.
- **Resource limits**: do not run builds, tests and analyze in parallel.
  Wrap heavy commands (`flutter build`, full `flutter test`, `flutter analyze`)
  in `tool/mem_run.sh`, for example
  `tool/mem_run.sh flutter build apk --debug --no-pub --target-platform android-arm64`.
  It runs the command in a systemd cgroup (`MemoryHigh=6G`, `MemoryMax=8G`,
  `MemorySwapMax=2G` by default) and falls back to a normal command when
  systemd-run is unavailable. Gradle heap/worker limits live in
  `android/gradle.properties`; after Android builds stop the daemon with
  `(cd android && ./gradlew --stop)`.
- Tag a test file with `@Tags(['slow'])` (declared in `dart_test.yaml`) only
  for heavy widget/golden suites; new tests default to the fast contour.

## Architecture & Key Components

- **Entrypoint**: `lib/main.dart`
  - Initializes `WidgetsFlutterBinding`, `MediaKit`, `windowManager` (on desktop; frameless/hidden title bar), `initLogger()`, `startFrameMetrics()`, `DiscordRPC` (on desktop when not in showcase mode), `SharedPreferences`, and Isar (anime + `manga` databases).
  - Root `ProviderScope` **must** override `animeRepoProvider`, `mangaRepoProvider`, `mangaCoverDirectoryProvider`, and `sharedPrefsProvider` (all throw `UnimplementedError` if uninitialized).
- **Domain & Database** (`lib/domain/`, `lib/data/repositories/`):
  - Isar entities: `Anime` (with `EpisodeNote`, `PlaybackEntry`, `EpisodeSkipData`, `SkipIntervalDb`) and `Manga` (with `MangaChapter`, `MangaPage`, `MangaPageSource`).
  - `AnimeRepository` and `MangaRepository` wrap Isar transactions and expose reactive streams (`watchLibrary()`, `watchAnimeById()` / `watchMangaById()`).
- **Services** (`lib/data/services/`):
  - `file_discovery_service.dart`: Scans media folders (`.mp4`, `.mkv`, `.avi`) in a background isolate (`Isolate.run`), regex-parses titles, and queries Shikimori for metadata.
  - `shikimori_service.dart`: Queries Shikimori API for titles, descriptions (cleans BBCode), and poster URLs.
  - `aniskip_service.dart`: Queries AniSkip API for opening/ending timestamps (`types=op&types=ed&episodeLength=0`).
  - `discord_service.dart`: Discord RPC integration for Rich Presence during playback.
  - `manga_scanner.dart`, `manga_metadata_service.dart`, `manga_archive_reader.dart`, `android_documents.dart`, `document_access.dart`: Manga scanning, CBZ/CBR/RAR archive decoding, SAF document access, and metadata lookup.
- **State Management** (`lib/providers/`):
  - Written with Riverpod v3 (`NotifierProvider`, `Notifier`, `StandaloneNotifier`, `StreamProvider`, `Provider`) without `@riverpod` annotations.
  - `library_provider.dart`: Manages search queries, sidebar category filters, and user collection filtering.
  - `manga_provider.dart`: Manages manga library state, scan operations, reader mode, and manga folder preferences.
  - `player/player_provider.dart`: Coordinates `media_kit` `Player`, throttles position updates to Isar, controls OP/ED auto-skipping, and updates Discord presence.
  - `settings_provider.dart`: Manages and persists user settings and saved library paths to `SharedPreferences`.
- **UI & Presentation** (`lib/presentation/`, `lib/widgets/`):
  - Custom desktop frameless title bar with drag region via `CustomTitleBar` and `window_manager`.
  - Screens: `MediaLibraryShell` (`LibraryScreen`, `MangaLibraryScreen`), `AnimeDetailsScreen`, `MangaDetailsScreen`, `PlayerScreen`, `MangaReaderScreen`, `SettingsScreen`.
- **Logging** (`lib/core/logger.dart`):
  - Powered by `talker_flutter` (`talker` singleton).
  - Rotates log files in `<Documents>/NekaidoLogs/log_<timestamp>.txt`, retaining the 10 most recent logs.

## Gotchas & Quirks

- **Isar Codegen**: Always regenerate models via `dart run build_runner build --delete-conflicting-outputs` after editing `lib/domain/anime.dart` or `lib/domain/manga.dart`. Do not modify `*.g.dart` directly.
- **MediaKit Native Platform Libraries**: Video decoding relies on platform packages (`media_kit_libs_android_video` for Android, `media_kit_libs_windows_video` for Windows, `media_kit_libs_linux` for Linux). When targeting a specific platform, ensure the matching dependency is configured in `pubspec.yaml`.
- **Provider Injection**: `animeRepoProvider`, `mangaRepoProvider`, `mangaCoverDirectoryProvider`, and `sharedPrefsProvider` are declared as throwing placeholders; tests or preview scopes must provide explicit overrides for the providers they read.
- **Analysis Config**: `analysis_options.yaml` includes `package:flutter_lints/flutter.yaml` and excludes generated `*.g.dart` files plus Flutter platform/build output directories.
