<h1 align="center">Hialyth</h1>

<p align="center">
  <b>A local-first anime and manga library, player, and reader for Android.</b><br>
  Flutter · MediaKit / libmpv · Isar · Riverpod
</p>

<p align="center">
  <a href="https://github.com/CogitaiO/hialyth/releases/latest">
    <img src="https://img.shields.io/github/v/release/CogitaiO/hialyth?display_name=tag&label=Android&color=8B7CF6" alt="Latest Android release">
  </a>
  <a href="https://github.com/CogitaiO/hialyth/actions/workflows/android-ci.yml">
    <img src="https://github.com/CogitaiO/hialyth/actions/workflows/android-ci.yml/badge.svg?branch=develop" alt="Android checks">
  </a>
  <a href="LICENSE">
    <img src="https://img.shields.io/github/license/CogitaiO/hialyth?color=8B7CF6" alt="License">
  </a>
  <img src="https://img.shields.io/badge/platform-Android-3DDC84?logo=android&logoColor=white" alt="Android">
</p>

<p align="center">
  <b>English</b> · <a href="README.ru.md">Русский</a>
</p>

Hialyth is a Flutter app for organizing and enjoying a local anime and manga collection. Point it at your folders, and it builds libraries with poster art, episode and chapter progress, collections, search, a video player, and a manga reader. Your media stays on your device; AniList, Shikimori, and Jikan are optional online metadata sources, and AniSkip supplies opening/ending timestamps.

## Highlights

- **Local-first.** Hialyth indexes the anime and manga folders you choose and never uploads or deletes your media. Libraries, metadata, progress, collections, and settings live in local Isar databases.
- **Made for a phone.** True-black surfaces, a compact shared library toolbar, thumb-sized controls, and a navigation drawer you can pull from anywhere in the left half of the screen.
- **Artwork-led.** Accent colors are drawn from the current poster. When a poster is missing, Hialyth creates a deterministic tinted placeholder from the title.
- **A player, not a launcher.** MediaKit / libmpv playback with audio and subtitle tracks, resumable progress, next-episode flow, picture-in-picture, and automatic OP/ED skipping through AniSkip.
- **A poster you can pick up.** On mobile, drag a corner of the title poster to lift, rotate, and settle it back into place. The gesture is disabled on desktop and when Reduce motion is on.
- **Anime and manga together.** Switch between the anime and manga libraries; read CBZ/CBR/RAR archives or image folders with saved chapter and page progress.
- **Your library, your shape.** Search, status and genre filters, collections, sorting, and a remembered grid/list preference.

## Features

### Anime library

- Add folders with the system folder picker; scan `.mkv`, `.mp4`, and `.avi` files.
- Match titles against AniList, Shikimori, or Jikan for descriptions, genres, and poster URLs when a connection is available; manual search and explicit bulk refresh stay under your control.
- Track watching, planned, completed, and dropped titles; create collections.
- Continue watching with saved positions and per-episode progress.
- Rescan saved folders on demand. Opening the app does not start a scan automatically.

### Playback

- Local playback through MediaKit / libmpv.
- Audio and subtitle track selection with language and release metadata, selected-track visibility, and persisted per-title choices.
- Episode notes and progress saved back to Isar; the player sidebar shows a compact header, and notes show a live timecode with keyboard-aware scrolling.
- Automatic opening/ending skip when AniSkip returns timestamps.
- Next-episode prompt and picture-in-picture.

### Manga library

- Add local manga folders; chapters can be image folders, `.cbz`, `.cbr`, or `.rar` archives.
- Detect archive chapters such as `Chapter 22` or `Глава 22`, and volume-based series with natural numeric sorting.
- Cached covers, saved chapter/page reading progress, and page prefetching.
- Content-hash duplicate detection with merge, permanent ignore, and restore.
- Optional AniList, Shikimori, or Jikan metadata with manual source selection for ambiguous matches.
- Switch between Anime and Manga libraries while keeping each library's state.

### Interface

- AMOLED-friendly black surfaces with artwork-derived accents.
- Compact shared library toolbar with expandable search, genre filter, fixed Anime/Manga switch, and scrollable quick filters.
- Readable file, folder, and episode labels with full paths available in tooltips.
- Shared 48 dp back controls, book-style chapter icons, tonal current-row markers, and sanitized descriptions.
- Manga covers with distinct loading/error/monogram states, 2:3 spread cropping with Left/Center/Right focus, and list actions inside the card surface.
- Chapter sheet header with manga title and numbered fallbacks, danger-styled removal with named targets, high-contrast current chapter rows, and a single chapter label in the reader header.
- Unified anime and manga details with cover-derived backdrop, exact 2:3 covers, one primary Read/Continue action, flat metadata tags and episode rows, shared expandable descriptions, and long-press cover/title action sheets with danger-styled removal.
- Collection dialog separates creating a new collection from selecting an existing one with checkmarks, Create/Add labels, and compact-landscape keyboard scrolling; Planned titles auto-promote to Watching on saved progress without overriding manual Completed/Dropped, filter counts stay aligned, and Continue Watching shows the exact resume point (`Ep. N · M:SS`).
- Title surfaces, dropdown menus, dialogs, sheets, manga chapter lists, and collection menus use the poster/cover color when available; global chrome uses the selected accent, and titles without a usable poster switch to the neutral theme.
- Compact Settings tabs scroll with fade cues and auto-reveal the active tab, with accessible 48 dp targets and large-text fit.
- Left navigation drawer with a wide swipe zone; Android's system Back edge stays free.
- Grid and list layouts, search, sorting, and reduced-motion support.

## Download

Download the [latest stable Android release](https://github.com/CogitaiO/hialyth/releases/latest). Preview builds are listed separately under [all releases](https://github.com/CogitaiO/hialyth/releases).

| ABI | Use it for |
|---|---|
| `arm64-v8a` | Most modern Android phones |
| `armeabi-v7a` | Older 32-bit devices |
| `x86_64` | Compatible emulators and x86 devices |

CBZ archives and image folders work on all three Android builds. CBR/RAR reading requires the `arm64-v8a` build, which includes `libarchive`.

Current development builds use `com.cogitaio.hialyth`; debug builds use `com.cogitaio.hialyth.debug` and keep separate data. Released builds through `0.7.0` used `com.example.nekaido_pre` and install side-by-side as a separate app — back up app data and re-add folders when migrating. Installing a release build will not pick up the debug library.

## Project status

Hialyth is in active development. Android is the primary target; Windows and Linux sources remain in the tree, but active desktop development is paused. The desktop **0.1.0** release is historical.

| Platform | Status |
|---|---|
| **Android** | Primary focus: mobile UI, local anime and manga libraries, playback, reading, and new releases |
| Windows | Desktop code remains, active development deferred |
| Linux | Desktop code remains, active development deferred |

See [ROADMAP.md](ROADMAP.md) for current work.

## Build from source

Use the Flutter SDK pinned in [`.fvmrc`](.fvmrc) to match CI. You also need the Android SDK and an Android device with USB debugging or an emulator. SDK constraints are in [`pubspec.yaml`](pubspec.yaml).

```bash
flutter pub get
flutter devices
flutter run -d DEVICE_ID
flutter analyze
flutter test
flutter build apk --debug
```

The debug APK is written to `build/app/outputs/flutter-apk/app-debug.apk`. Release builds require the project's persistent signing key; debug signing is not substituted for release signing.

### Versioning

Stable releases use `MAJOR.MINOR.PATCH`. From `0.7.0`, choose `patch` for a fix (`0.7.1`), `minor` for new features (`0.8.0`), or `major` for a breaking release (`1.0.0`). Use `stable` to promote an existing preview, e.g. `0.7.0-beta.2` → `0.7.0`. Use `beta` to start a preview from a stable version by advancing to the next patch (`0.7.3` → `0.7.4-beta.1`) or to continue the current preview (`0.7.4-beta.1` → `0.7.4-beta.2`).

```bash
git fetch --tags
python3 tool/android_release.py prepare beta --dry-run
python3 tool/android_release.py prepare beta
python3 tool/android_release.py prepare patch --dry-run
python3 tool/android_release.py prepare patch
python3 tool/android_release.py version
```

Run one increment per release. `prepare` updates only `pubspec.yaml` and leaves it untouched on error. The build number after `+` increases above both the current build and every build number in local `v*` tags. All local release tags are checked too, so a stale version, an older version, or a version whose number is already tagged is rejected safely instead of being reused. The command prints the matching tag (e.g. `v0.7.1`) without creating or pushing it.

After changing `lib/domain/anime.dart`, regenerate the Isar model:

```bash
dart run build_runner build --delete-conflicting-outputs
```

## Tech stack

- **Flutter / Dart** with Material 3 and a custom token/theme layer.
- **MediaKit / libmpv** for playback; ZIP and libarchive readers for CBZ/CBR/RAR manga archives.
- **Isar Community** for the local anime/manga libraries, playback progress, and reading positions.
- **Riverpod** for state management.
- **AniList, Shikimori, and Jikan** for optional anime/manga metadata and **AniSkip** for optional OP/ED timestamps.
- **Iconsax** icon set and locally bundled Inter / JetBrains Mono fonts.

## Documentation

- [Roadmap](ROADMAP.md)

Some documents are maintained in Russian; the code, commit history, and this README are the source of truth for the current implementation.

## License

Hialyth is released under the [GNU General Public License v3.0](LICENSE). Hialyth is not affiliated with AniList, Shikimori, Jikan, MyAnimeList, AniSkip, or any streaming service.
