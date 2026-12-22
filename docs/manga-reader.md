# Local-first manga reader

Hialyth includes a local-first manga reader MVP alongside the anime library.
Manga files stay on the device; metadata, reading progress, and cached covers
are stored locally.

## Data and isolation

- **Separate database:** [`Manga`](../lib/domain/manga.dart) lives in a dedicated
  Isar database opened with `name: 'manga'` (`manga.isar` in the app documents
  directory). `AnimeSchema`, `anime.dart`, `anime_repository.dart`, and the
  existing anime database are unchanged.
- **Scan rules:** immediate subfolders of a selected root are manga titles;
  inside a title, immediate subfolders and `.cbz`/`.cbr`/`.rar` archives are
  chapters; images directly in a title folder form one chapter; a folder
  containing only archives is one title whose chapters are those archives.
  A folder whose immediate subfolders are volume names (`Volume 35`, `Vol 2`,
  `Том 3`, etc.) is one series, mixing archive volumes and extracted volume
  folders into one card in natural order. Images are
  `jpg/jpeg/png/webp/gif/bmp`; chapter/page/archive sorting uses natural
  ordering; hidden files and `__MACOSX` metadata are ignored.
- **Automatic archive chapters:** folder segments named like `Chapter 022`,
  `Ch. 22`, or `Глава 22` inside an archive (or volume folder) split it into
  chapters keyed by the full chapter path (e.g.
  `archive:Volume 03.rar#Volume 03/Chapter 022`). Wrapper folders such as
  `Volume 03` are skipped; flat or ambiguous archives remain one chapter.
  Images outside chapter folders are kept as a fallback chapter, never dropped.
  Numbered volumes and chapters sort numerically across the mixed series.
- **Covers:** `cover.*` in the title folder, or the first page of the first
  chapter. Cover bytes are cached in `<app documents>/manga_covers/` and reused
  by rescan when the cover source key is unchanged.
- **SharedPreferences keys:** `library_media_mode`, `manga_reader_mode`,
  `manga_folders`, `manga_library_list`, and `manga_progress_<mangaId>`.
  `settingsProvider`/`settings_provider.dart` is not touched.
- **UI isolation:** the main logic lives in new files
  (`lib/domain/manga.dart`, `lib/data/repositories/manga_repository.dart`,
  `lib/data/services/manga_*.dart`, `lib/providers/manga_provider.dart`,
  `lib/presentation/manga/*`, `lib/presentation/library/media_library_shell.dart`,
  `lib/presentation/manga_reader/*`). Existing `LibraryScreen`, headers,
  drawers, anime scanning/providers, and Settings screen are unchanged.

## Library shell and screens

- [`MediaLibraryShell`](../lib/presentation/library/media_library_shell.dart)
  hosts a compact `Anime | Manga` switch and an `IndexedStack` so both
  libraries preserve their state. The selected mode is persisted in
  `library_media_mode`.
- [`MangaLibraryScreen`](../lib/presentation/manga/manga_library_screen.dart)
  provides an empty state with **Add manga folder**, grid/list cards with cover,
  title, and `Continue: Ch. X · p. Y` progress, **Rescan**, folder management
  with removal confirmation, scan status/error/warning banners, and a chapter
  picker bottom sheet. Tapping a card opens the reader on the saved chapter and
  page.
- Adding a folder uses the Android SAF tree picker (`MangaDocuments.pickFolder`)
  or the desktop directory picker.

## Archives and libarchive

All archive access goes through
[`MangaArchiveReader`](../lib/data/services/manga_archive_types.dart) and
[`MangaArchiveRegistry`](../lib/data/services/manga_archive_reader.dart):

- **`.cbz`** uses a file-backed ZIP index
  ([`MangaZipArchive`](../lib/data/services/manga_zip_archive.dart)): only the
  end-of-central-directory record, central directory and requested entry are
  read; the full archive is never loaded into memory for every page. Stored and
  deflate entries and ZIP64 are supported. Invalid ZIP data raises a readable
  `MangaArchiveException` instead of crashing. Listing and extraction run in a
  worker isolate for local files.
- **`.cbr` and `.rar`** are decoded natively through FFI in
  [`LibArchive`](../lib/data/services/manga_libarchive.dart), using libarchive
  **3.8.9** (`archive_read_support_format_rar` and
  `archive_read_support_format_rar5`). RAR4 and RAR5 entries are supported
  directly without renaming to `.cbr`. Damaged, encrypted, unsupported, or
  missing-library cases return a readable `MangaArchiveException`; reading
  never crashes the reader. Listing and extraction run in a worker isolate so
  native decoding does not block the UI.
- **Android arm64-v8a:** a stripped minimal `libarchive.so` (about 773 KB,
  all optional compression/XML/crypto libraries disabled) is shipped in
  `android/app/src/main/jniLibs/arm64-v8a/libarchive.so`. Rebuild it with
  [`tool/build_libarchive_android.sh`](../tool/build_libarchive_android.sh).
- **Desktop:** Linux uses the system `libarchive.so.13`. No desktop library is
  bundled. Other platforms look for their local libarchive name and show the
  readable unavailable error if it is absent.
- **License:** libarchive is BSD-2-Clause, compatible with Hialyth's GPLv3
  distribution. The upstream license text is in
  [`third_party/libarchive/COPYING`](../third_party/libarchive/COPYING); see
  [`third_party/libarchive/README.md`](../third_party/libarchive/README.md).
- The reader extracts pages through a bounded per-chapter `MangaPageLoader`
  LRU cache (32 MiB of source bytes by default). Failed and stale in-flight
  loads are dropped so **Retry** works without leaving the screen. Page images
  are decoded at viewport resolution adjusted for device pixel ratio and the
  current paged-reader zoom; decoded providers are evicted when a page leaves
  the tree. Chapter changes clear old byte/in-flight entries and switch active
  SAF archive cache pins.

## Reader

The reader UI is adapted from Sunfire's reader core (`reading_mode.dart`,
`tap_zones.dart`, `smart_zoom.dart` and reader layout). The MPL-2.0 headers and
Sunfire attribution are preserved in the adapted files under
`lib/presentation/manga_reader/`. The preview calibration stand
(`MangaReaderPreview`) remains a test/dev stand only and is not linked from
Settings.

Supported behavior:

- `ReadingMode`: `pagedRtl`, `pagedLtr`, `pagedVertical`, `longStrip`,
  `longStripGaps`.
- Tap zones (left/center/right; mirrored for RTL), double-tap zoom, keyboard
  arrows, page counter and slider, Back/Escape, page tests/controls, and
  image **Retry**.
- Reading progress is saved with a ~300 ms debounce via
  [`MangaProgressSaver`](../lib/data/services/manga_progress_saver.dart),
  flushed on reader exit and app lifecycle pause/inactive/hidden/detached.
  Writes are serialized; a newer session for the same manga invalidates stale
  writes. Progress is keyed by a stable chapter identity (`folder:`, `archive:`,
  `root-images:` or legacy key), not only by chapter index. Legacy index
  progress is migrated through the saved chapter order; when a previously flat
  archive splits into detected chapters, the saved page is matched by exact
  archive entry path and moved to the containing chapter. If the chapter/page
  cannot be identified, the key/page record is preserved and the library shows
  “Position unavailable” with chapter selection instead of silently opening the
  wrong chapter. Adding or reordering chapters keeps the saved chapter; a
  removed/renamed chapter restores if it returns with the same key.
- Actual page dimensions are parsed from PNG/JPEG/GIF/BMP/WebP headers and
  reported by loaded pages. Strip layout uses them and preserves the visible
  page plus intra-page offset when geometry updates; paged double-tap zoom uses
  the current page geometry.
- At the last page the reader offers **Next chapter** (the next chapter opens
  at page 1 and becomes the saved continuation only after its first page loads
  successfully) or **Finish** on the last chapter, which persists a completed
  status.
- Safe layouts for `320×640`, `390×800`, and `800×360`, text scale `1.3` and
  `2.0`, and reduced motion. Local scanning runs in a background isolate;
  archive read failures keep the previous chapter/manga/progress and surface a
  retryable error while successful rescans publish the new index atomically.

## Android SAF channel

[`MangaDocuments.kt`](../android/app/src/main/kotlin/com/example/nekaido_pre/MangaDocuments.kt)
is registered in `MainActivity.kt` with one registration line on the separate
`hialyth/manga_documents` channel (the existing `hialyth/android_documents`
channel is untouched):

- `scanTree(uri)` returns the selected tree's display name and a flat list of
  relative paths, names, directory flags, document URIs, sizes, and modified
  times.
- `materialize(uri, cacheKey, overwrite)` copies archive documents into
  `cacheDir/manga_cache/` and returns the local file path used by libarchive.
  Partial copies are deleted on failure; `.tmp` files are swept on startup.
  The unpinned cache is LRU-trimmed to 512 MiB; active chapter archives are
  pinned via `setCachePins` and are never evicted while reading.
- `readBytes(uri)` streams loose page/cover images directly into memory so they
  do not accumulate in `manga_cache`; `trimCache` is called on chapter changes
  and reader disposal.

## Follow-up TODOs

1. **Integrate the Anime/Manga switch into the library header.** It currently
   lives in a separate compact top panel owned by `MediaLibraryShell`; later move
   it into the library header and revisit the shell so there is no double
   chrome, while keeping mode persistence and `IndexedStack` state.
2. **Unify document-access channels.** `hialyth/android_documents` (anime) and
   `hialyth/manga_documents` (manga) are temporarily separate channels; later
   consolidate them into one shared document/file access channel with shared
   permission and cache-materialization handling.

## Verification

- Unit tests: `test/manga_repository_test.dart`, `test/manga_scanner_test.dart`,
  `test/manga_archive_test.dart`, `test/reader_behavior_test.dart`,
  `test/manga_progress_saver_test.dart`, `test/manga_image_dimensions_test.dart`,
  `test/manga_preferences_test.dart`, `test/manga_page_loader_test.dart`.
- Widget tests: `test/manga_reader_test.dart`, `test/manga_library_test.dart`,
  `test/media_library_shell_test.dart`, plus the preserved preview stand test
  `test/manga_reader_preview_test.dart`.
- Static checks: `flutter analyze --no-pub`, `dart analyze` — clean.
- Full suite: `flutter test --no-pub --reporter compact` — 285 passed
  (including existing anime/player/design suites; no golden updates).
- Profile build after Review 1: `flutter build apk --profile
  --dart-define=profileFrames=true --target-platform android-arm64 --no-pub`
  succeeded (128.8 MB APK).
- Android device check (`2311DRK48G`, Android 16, profile APK installed over
  the previous build with `adb install -r` preserving data):
  - `/sdcard/Download/Vagabond` (34 RAR/CBR archives + extracted volume
    folders, ~2.7 GB) rescanned into one `Vagabond` series card with naturally
    ordered chapters and stable keys; RAR volumes opened directly.
  - `Volume 03.rar` (109 MB, 10 chapters `Chapter 022`–`031`, 21 pages in
    chapter 022) opened from the library; end-of-chapter **Next chapter**
    opened the following chapter at `1 / 20`; saved progress survived returning
    to the library and force-stop/relaunch (`Vagabond · Continue: Ch. 24 · p. 1`).
  - The existing saved progress for a previously flat archive migrated to the
    detected chapter/page by page path (`Chapter 011`, page 16 / 24).
  - Resource measurements with `run-as du -sk cache/manga_cache` and
    `dumpsys meminfo`: cache 201,856 KB before rescan → 518,356 KB after
    (~506 MiB; 512 MiB limit), 481,716–522,248 KB while reading/after closing;
    TOTAL PSS 259,935 KB in library → 279,679–297,918 KB while reading the
    109 MB volume → 308,107 KB after restart.
  - During a rescan the Anime tab was tapped immediately and the UI switched
    to the anime library while scanning continued in the background.
  - Note: the test folder contains both `Volume 03.rar` and an extracted
    `Volume 03` copy, so duplicate chapter names are indexed from both sources;
    a previously saved standalone `Vagabond/Volume 03/Volume 03` root still
    yields its own old cards until removed from saved manga folders.
