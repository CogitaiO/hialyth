# Hialyth Roadmap

Android-first, local-first anime and manga library, video player, and reader built with Flutter, MediaKit / libmpv, Isar, and Riverpod.

## Current state

- **0.6.0 (historical stable):** Completed the Android M1–M10 reliability and UX pass, and shipped the local-first manga library and reader MVP (`manga.isar`, CBZ/CBR/RAR archives, Android SAF support, duplicate detection, and optional Shikimori metadata).
- **0.7.0 (stable):** Finalized the modernization pass: Flutter 3.50.4 / Dart 3.14 / AGP 9.1.1, Riverpod 3 `Notifier`, `material_ui` with verified compatibility wrappers, cooperative scan cancellation, viewport/DPR-sized cover decodes, manga volume/series grouping (`ComicInfo.xml`), copy grouping with manual covers, shared persisted SAF selection and one unified Android document channel. Releases use `MAJOR.MINOR.PATCH` via `tool/android_release.py`; see [M9 checks](test/fixtures/modernization-m9.md) and [M8 upgrade checks](test/fixtures/modernization-m8.md).
- **0.7.1-beta (consolidated in 0.7.2):** Added Screening Room player foundations (`PlayerTokens`, dock, identity, cue rail, status overlay), the non-interactive subtitle layer (`P0-1`), separated manga card chapter action from progress (`P0-2`), restored Hialyth Android `applicationId` (`com.cogitaio.hialyth`), and redesigned the mobile landscape player overlay in YouTube style (`0.7.1-beta.3`).
- **0.7.2 (stable):** Unified the Anime/Manga library toolbar with a fixed switch and mode-aware drawer, refreshed the anime grid and filter strip, added readable file/folder/episode labels via `MediaLabelFormatter`, shared visual foundation tokens/components (`ExpandableDescription`, `CurrentRowHighlight`, `AppBackButton`, `MetadataSanitizer`), manga cover states and spread crop focus, chapter sheet/reader header context, unified details screens with long-press cover action sheets, separated Create/Select `CollectionDialog` with compact-landscape IME scrolling, auto-promoted `Planned` to `Watching` on saved progress/watched episodes without overriding manual `Completed`/`Dropped`, aligned Track Selector metadata/density and compact Player Sidebar, applied poster/neutral title themes, and fixed compact Settings tab scrolling.
- **0.7.3 (stable):** Refined the Anime library for a resume-first phone layout: moved Continue Watching above the quick-filter strip on compact screens, stretched single-item Continue Watching cards while keeping multi-card horizontal peeks, slimmed the mode switch and quick-filter pills, and tightened anime grid card corners, spacing, and episode counter placement.
- **0.7.4 (stable):** Consolidated bottom Anime/Manga navigation, theme presets, AniList/Jikan sources and bulk refresh, reliability/recovery/diagnostics hardening, external audio/subtitle track indexing/matching/attachment with voluntary parser feedback, and unified Anime/Manga metadata actions, previews, manga cover precedence, reading statuses, and shared collections.

## Product principles

- **Android first, local first.** Open the saved library immediately without auto-scanning on launch; adding folders and rescanning are explicit actions. Local playback, reading, positions, notes, and collections work offline, while Shikimori and AniSkip are optional online extras. Windows and Linux sources remain regression targets while active desktop development is deferred.
- **Clear gesture ownership.** On compact Library, a rightward drag in the left half opens the navigation drawer (alongside the menu button). Horizontal chip/carousel strips own horizontal drags over them, scrolling owns vertical drags, and Android's system Back gesture owns the screen edge.
- **Artwork leads details; video leads playback.** Pure-black surfaces (`lib/theme/`), app-level accents for global controls, poster-derived tints for title surfaces and progress, and neutral playback chrome/letterboxing. Reduce motion disables decorative gestures/animations while keeping all actions intact.
- **Browse and play stay separate.** Tapping a title opens its details; Continue watching and the episode/chapter list start playback or reading.

## Upcoming work

**Order of work:** Continue phone and real-video validation alongside reliability testing. Regression coverage is ready for review. The next engineering milestone, subject to owner approval, covers playback session changes, progress recovery, scan conflicts and failed removals. Check these flows before broad refactoring or design experiments.

### Screening Room player redesign

Dedicated UI overhaul preserving existing playback behavior, Riverpod state, and neutral player chrome:

| Stage | Focus | Status |
| --- | --- | --- |
| Stage 1 | **Core player UI.** Separate the series title from the episode label, consolidate playback controls into a single dock, give play/pause clear visual priority, separate OP/ED skip cues from playback progress, and show only relevant actions on loading/error states. | **Implemented (`0.7.1-beta.1`–`0.7.3`)** |
| Stage 2 | **Real-video validation.** Review the core UI on mobile and desktop across bright/dark scenes, narrow viewports, landscape orientation, large text scales, and user-selected accents. | **Pending device verification** |
| Stage 3 | **Secondary player surfaces.** Track selector, compact sidebar, note timecode, and next-episode tokens updated (`0.7.2`); PiP polish and full real-video validation remain queued on Stage 2. | **Partially implemented / Queued on Stage 2** |

### Manga reader follow-ups

The local-first manga reader MVP is shipped (and the shared Anime/Manga switch was integrated into `LibraryToolbar` in `0.7.2`); the following UX improvements remain planned:

- **Reader UI & metadata sources.** Evolve the reader overlay and chapter panel (dock, chapter rail with progress) and add selectable metadata sources.

### Additional backlog

- **Russian UI localization** with language switching and mixed-script/text-scale validation (see [D6](#open-decisions)).
- **Filename parser improvements** and broader regression coverage.

## Completed milestones (M1–M10)

| Milestone | Scope | Status |
| --- | --- | --- |
| M1 | Single player route per episode selection | **Complete** |
| M2 | Immediate playback resume when file duration is already known | **Complete** |
| M3 | Safe modal ownership while saving collections | **Complete** |
| M4 | Visible manual scan progress, cancellation, and failed-folder retry | **Complete** |
| M5 | Persistent search state across rotation and window resizes | **Complete** |
| M6 | Platform-appropriate folder actions on Android vs desktop | **Complete** |
| M7 | Android 120 Hz baseline and signed split-APK upgrade verification | **Complete** |
| M8 | Library scroll geometry, collapsing header, drawer gestures, and predictive Back | **Complete** |
| M9 | Neutral low-saturation artwork, cached frame-1 tints, and contrast fixes | **Complete** |
| M10 | Player scrub preview, cancel-restore, 48 dp targets, and focus isolation | **Complete** |

## Open decisions

| Decision | Options |
| --- | --- |
| **D1 — Drawer reach and motion** | Keep the left overlay drawer on Library only, or expand it to Details/Settings, add landscape swipe-to-open, and/or make the page slide with the drag. |
| **D2 — Resume prominence** | Keep the direct resume action in Continue watching plus the episode list in Details, or add a top `Resume episode N` CTA when saved progress exists. |
| **D3 — First-run network notice** | Keep the one-time notice, or move optional-service hints to Settings and contextual metadata errors so offline users reach Add folder directly. |
| **D4 — Android native PiP** | Keep PiP desktop-only alongside Android immersive playback, or add native Android PiP with lifecycle and Back handling. |
| **D5 — Third-party assets** | External code, fonts, icons, or motion assets require GPLv3-compatible licensing and explicit approval before adoption; current queue uses existing Hialyth assets (`Inter`, `JetBrains Mono`, `AppIcons`). |
| **D6 — UI language selection** | Decide whether first launch follows the system locale with manual override or defaults to English until changed by the user. |
