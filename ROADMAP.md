# Hialyth Roadmap

Android-first, local-first anime and manga library, video player, and reader built with Flutter, MediaKit / libmpv, Isar, and Riverpod.

## Current state

- **0.6.0 (historical stable):** Completed the Android M1–M10 reliability and UX pass, and shipped the local-first manga library and reader MVP (`manga.isar`, CBZ/CBR/RAR archives, Android SAF support, duplicate detection, and optional Shikimori metadata).
- **0.7.0 (stable):** Finalized the modernization pass: Flutter 3.50.4 / Dart 3.14 / AGP 9.1.1, Riverpod 3 `Notifier`, `material_ui` with verified compatibility wrappers, cooperative scan cancellation, viewport/DPR-sized cover decodes, manga volume/series grouping (`ComicInfo.xml`), copy grouping with manual covers, shared persisted SAF selection and one unified Android document channel. Releases use `MAJOR.MINOR.PATCH` via `tool/android_release.py`; see [M9 checks](test/fixtures/modernization-m9.md) and [M8 upgrade checks](test/fixtures/modernization-m8.md).
- **0.7.1-beta (in progress):** Added Screening Room player foundations (`PlayerTokens`, dock, identity, cue rail, status overlay), the non-interactive subtitle layer (`P0-1`), separated manga card chapter action from progress (`P0-2`), restored Hialyth Android `applicationId` (`com.cogitaio.hialyth`), and redesigned the mobile landscape player overlay in YouTube style (`0.7.1-beta.3`).
- **0.7.2-beta:** Unified the Anime/Manga library toolbar with a fixed switch and mode-aware drawer, refreshed the anime grid with full-bleed 2:3 covers, expandable search with Back handling and active-query indicator, scrollable quick filters, proportional Continue Watching peek, and simplified empty states. Added readable file/folder/episode labels via `MediaLabelFormatter` (SAF decoding, tooltip full paths, duplicate disambiguation, resume-first episode rows) in `0.7.2-beta.2`. Added the shared visual foundation in `0.7.2-beta.3`: design radii/shadow tokens, book glyph for chapters, 48 dp back buttons, tonal + side-bar current rows, `ExpandableDescription`, and the `MetadataSanitizer` for `[[...]]`/BBCode descriptions. Added manga cover states, spread crop focus, cleaner list rows, simplified empty state, and aligned chapter navigation in `0.7.2-beta.4`. Added chapter sheet context with the manga title and numbered fallback labels, danger-styled removal with explicit target wording, high-contrast current chapter hierarchy, and a single reader-header chapter label in `0.7.2-beta.5`. Unified anime and manga details screens in `0.7.2-beta.6` with cover-derived Manga backdrop, 2:3 covers, one primary CTA, equal action grids, flat descriptions/tags/episode rows, and shared cover+title long-press action sheets; added auto-promotion of `Planned` to `Watching` on saved progress/watched episodes without overriding manual `Completed`/`Dropped`, aligned filter counts, exact `Ep. N · M:SS` Continue Watching resume points, and a separated Create/Select Collection dialog with compact-landscape IME scrolling.

## Product principles

- **Android first, local first.** Open the saved library immediately without auto-scanning on launch; adding folders and rescanning are explicit actions. Local playback, reading, positions, notes, and collections work offline, while Shikimori and AniSkip are optional online extras. Windows and Linux sources remain regression targets while active desktop development is deferred.
- **Clear gesture ownership.** On compact Library, a rightward drag in the left half opens the navigation drawer (alongside the menu button). Horizontal chip/carousel strips own horizontal drags over them, scrolling owns vertical drags, and Android's system Back gesture owns the screen edge.
- **Artwork leads details; video leads playback.** Pure-black surfaces (`lib/theme/`), app-level accents for global controls, poster-derived tints for title surfaces and progress, and neutral playback chrome/letterboxing. Reduce motion disables decorative gestures/animations while keeping all actions intact.
- **Browse and play stay separate.** Tapping a title opens its details; Continue watching and the episode/chapter list start playback or reading.

## Upcoming work

**Order of work:** Finish the current [UI/UX pass](IMPLEMENTATION_PLAN.md) and its device checks first. After the owner accepts the pass, the next ready task is [CRITICAL.md — A0](CRITICAL.md#a0--verify-the-baseline). Follow its checkpoint for subsequent work. Product experiments there require separate approval.

### Screening Room player redesign

Dedicated UI overhaul preserving existing playback behavior, Riverpod state, and neutral player chrome:

| Stage | Focus | Status |
| --- | --- | --- |
| Stage 1 | **Core player UI.** Separate the series title from the episode label, consolidate playback controls into a single dock, give play/pause clear visual priority, separate OP/ED skip cues from playback progress, and show only relevant actions on loading/error states. Mobile landscape overlay follows `DESIGN.md` (overrides mobile player rules in `docs/design/screening-room-spec.md`). | **Core implemented (`0.7.1-beta.1` / `0.7.1-beta.3`)** |
| Stage 2 | **Real-video validation.** Review the core UI on mobile and desktop across bright/dark scenes, narrow viewports, landscape orientation, large text scales, and user-selected accents. | **Ready** |
| Stage 3 | **Secondary player surfaces.** Apply the validated design to the up-next panel, track selector, sidebar, and PiP while preserving all playback flows. | **Queued** (requires Stage 2) |

### Manga reader follow-ups

The local-first manga reader MVP is shipped; the following integration and UX improvements remain planned:

- **Integrate the Anime/Manga switch into the library header.** Move the switch out of `MediaLibraryShell` (`lib/presentation/library/media_library_shell.dart`) into the library header to eliminate double chrome while preserving `library_media_mode` persistence and `IndexedStack` state.
- **Reader UI & metadata sources.** Evolve the reader overlay and chapter panel (dock, chapter rail with progress) and add selectable metadata sources.

### Additional backlog

- **Russian UI localization** with language switching and mixed-script/text-scale validation (see [D6](#open-decisions)).
- **Filename parser improvements** and broader regression coverage.
- **Landscape Collection dialog + IME scrolling** fix for compact landscape viewports (~400 dp height with on-screen keyboard open).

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
