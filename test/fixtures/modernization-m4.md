# M4 — Riverpod 3.5 compatibility (2026-12-24)

Branched `chore/riverpod-3-compatibility` from `chore/flutter-3-50` (`2fe0d80`).

## Summary of changes

- **Dependency upgrade:** Raised `flutter_riverpod` to `^3.5.0` (resolving
  `flutter_riverpod 3.5.0` and `riverpod 3.5.0` in `pubspec.lock`).
- **Legacy API imports:** Added `package:flutter_riverpod/legacy.dart` in the
  five files declaring `StateNotifier` / `StateNotifierProvider` /
  `StateProvider` (`manga_provider.dart`, `settings_provider.dart`,
  `library_provider.dart`, `scan_provider.dart`, `player/player_provider.dart`),
  removing now-unused `flutter_riverpod.dart` imports in `scan_provider.dart`
  and `settings_provider.dart`. Note: actual count is 14 `StateNotifierProvider`
  and 4 `StateProvider` declarations (18 total, including
  `mangaCollapseDownloadCopiesProvider` added in M1.1).
- **`AsyncValue` migration:** Replaced all 8 `.valueOrNull` usages across 7
  presentation files with `.value`. Verified `library_screen.dart` and
  `manga_library_screen.dart` handle `AsyncError` explicitly via `.when(...)`
  before reading derived `.value` providers.
- **Retry policy:** Added `retry: (_, _) => null` on root `ProviderScope` in
  `lib/main.dart` to preserve pre-M4 explicit scan/load error semantics before
  the M5 `Notifier` migration.
- **Pause/resume & equality checks:** Verified `isar_community`'s `watch()`
  uses a single-subscription `StreamController` so updates written while
  paused (`TickerMode` off / opaque route) buffer and deliver on resume, and
  checked that `StateNotifier` / derived providers do not mutate state in place.
- **Tests:** Updated `test/library_provider_test.dart` to hold a `listen`
  subscription while awaiting `libraryProvider.future` (Riverpod 3 pauses
  unlistened `StreamProvider`s). Added widget tests in
  `test/media_library_shell_test.dart` (hidden Manga tab & pushed opaque route
  during scan, plus `retry: (_, _) => null` error surfacing) and a real-Isar
  pause/resume test in `test/manga_regroup_test.dart`.

## Verification (`chore/riverpod-3-compatibility`)

- `flutter pub get --enforce-lockfile` — passed.
- `tool/mem_run.sh flutter analyze --no-pub` — `No issues found!`.
- `tool/mem_run.sh flutter test --no-pub -j 2 --dart-define=MANGA_CBZ_FIXTURE_DIR=...`
  (before final formatting touch-ups) — **412 passed**, 0 skipped.
- After formatting touched files: `tool/mem_run.sh flutter analyze --no-pub` clean;
  `tool/mem_run.sh flutter test --no-pub -j 2 --exclude-tags slow` — **313 passed**,
  1 skipped (`MANGA_CBZ_FIXTURE_DIR`).
- `tool/mem_run.sh flutter build apk --debug --no-pub --target-platform android-arm64` — built `app-debug.apk`.
