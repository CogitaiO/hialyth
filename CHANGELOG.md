# Changelog

All notable changes to Hialyth are documented in this file.

## [0.7.4] - 2026-12-30

Stable release consolidating the 0.7.4 reliability, external track matching, and unified Anime/Manga metadata work.

- **Unified Anime and Manga details & collections:** Shared automatic/manual metadata actions and source selection directly from both Anime and Manga details, added thumbnail previews in metadata search results, refreshed linked metadata entries by bound source and ID without auto-rebind, prioritized manga covers (`manual > metadata > scanned` with decode-failure fallback), and added personal reading statuses, statistics, and cross-media collections for manga.
- **External audio/subtitle parser & track selector:** Added release media indexing, anime filename parsing with confidence rules, external audio/subtitle matching and attachment, persisted per-title track choices, localized track labels/details, missing-file checks, and voluntary JSON parser-feedback previews (Copy/Share only on explicit user action).
- **Reliability, recovery & diagnostics:** Added bounded structured session logging and filtered Android diagnostic report previews, startup migration recovery, SAF document access/deletion confirmation, scan/playback/reader failure recovery, and preservation of library progress, covers, and manual overrides across reloads and resets.
- **UI & themes (0.7.4-beta.1–0.7.4-beta.6):** Bottom Anime/Manga navigation, rounded poster hero transitions, `Namida dark` / `Linen dark` / `Linen light` presets, shared genre filters, AniList/Jikan metadata sources, and bulk metadata refresh.

## [0.7.4-beta.6] - 2026-12-27

- Metadata: Anime and Manga can each use Shikimori, AniList, or Jikan as their metadata source in Integrations, with a mixed-source warning, persisted per-title source bindings and genres, and manual per-title search from the action menu.
- Metadata refresh: added explicit bulk refresh for missing metadata, missing genres, or all titles of the active source, with cancellation and a per-run report; descriptions now strip inline HTML tags and preserve line breaks.
- Libraries: added a shared genre filter sheet to the Anime and Manga toolbars with genre counts, an active-filter badge, and reset; unified anime and manga grid/list cards, confirmation dialogs, menus, and bottom sheets while preserving existing routes, keys, performance caches, and `Classic dark` visuals.
- Details: refined Anime and Manga details with genre chips, progress summaries, metadata source/update info, alternative titles, and separated secondary and dangerous actions.
- Themes: added `Namida dark`, `Linen dark`, and `Linen light` presets alongside `Classic dark` in Settings > Appearance, with flat surfaces, contrast-safe accents, ink action buttons, outlined cards, and dark player chrome under light presets.
- Player: reopening the player in the same app session now creates a fresh playback backend instead of reusing a disposed engine.

## [0.7.4-beta.5] - 2026-12-27

- Manga: clearing the cache preserves manually selected covers and reports cleanup failures. Rescanning restores generated covers without restarting the app and skips redundant generation for titles with manual covers.
- Anime and manga: the description toggle now appears only when the text exceeds the collapsed line limit, accounting for available width and text scale.
- Dialogs: aligned corner radii with the shared theme and improved Cancel contrast in the collection dialog.

## [0.7.4-beta.4] - 2026-12-27

- Theme: centralized visual theme resolution into replaceable presets and palette/surface tokens; app accent, neutral title, and artwork-tinted contexts now resolve through one theme architecture, with legacy screen-level theme branching and the unused alternate theme path removed.
- Theme: preserved the existing dark styling, accent presets, dialog/menu/glass surfaces, and all existing golden screenshots; added a validated appearance preference for future visual presets with safe fallback and Appearance reset.
- Theme: artwork-tinted details, reader, and dialog themes now inherit the active preset and platform through shared scopes instead of screen-level theme overrides.

## [0.7.4-beta.3] - 2026-12-26

- Settings: replaced the single Clear Database action with explicit scoped operations — clear caches, remove anime library, remove manga library, reset settings by category or all settings, and reset all app data — each confirmed explicitly and never deleting user media files.
- Settings: centralized preferences in a typed store that preserves existing key names and defaults, validates or clamps stored values and safely falls back on corrupt data; added cache cleanup through the shared Android document channel.
- Large libraries: cached manga grid text measurements, moved cover dimension probing off the UI thread with a bounded cache, paused and canceled library watchers while the library is hidden or behind reader/details, skipped unchanged manga writes during duplicate resolution, and indexed duplicate-title candidates instead of all-pairs scans.
- Playback: isolated the MediaKit backend behind Hialyth playback contracts, separated overlay/window/session responsibilities, hardened progress finalization on close and background, and isolated Android anime filename grouping off the UI isolate.
- Manga and desktop: shared desktop title bar for the manga library, disposed shared edit-dialog controllers, and kept manga scans/reader behavior covered by the extended regression suite.

## [0.7.4-beta.2] - 2026-12-26

- Guarded the newly opened episode from delayed playback events of the previous episode, preventing stale position, pause and completion signals from overwriting progress or triggering auto-next; completion now requires reaching the end of the current episode.
- Serialized playback progress finalization and engine disposal across rapid close and reopen, and flush unsaved position when Android backgrounds the player.
- Preserved both titles when a manually renamed anime collides with a newly scanned title; repeated rescans keep the same records without duplicates.
- Restored ignored entries and saved progress when removing a manga from the library fails; cached cover deletion now happens after successful removal.

## [0.7.4-beta.1] - 2026-12-26

- Moved the Anime/Manga switcher from the shared top toolbar into a persistent bottom bar of two equal rounded tiles with an accent-tinted selected state, 48+ dp targets, centered 480 dp layout on wide screens, bottom safe-area handling, and hiding while the on-screen keyboard is open.
- Fixed the anime poster briefly losing its rounded corners when returning from Details by keeping a 16 dp rounded clip in the shared Hero flight shuttle on both library and details posters; aligned the compact details poster radius to 16 dp.

## [0.7.3] - 2026-12-26

Hialyth 0.7.3 — Anime Library Polish: resume-first phone layout and tighter anime library hierarchy.

- Moved Continue Watching above the quick-filter strip on compact screens, stretched single-item Continue Watching cards to full width while preserving horizontal peeks for multiple titles, and gave the resume action button higher-contrast accent styling.
- Slimmed the Anime/Manga mode switch pill (36 dp inside 48 dp touch targets) with tighter spacing and overflow-safe label sizing, and compacted filter chip pills (36 dp visual height, 48 dp touch targets) directly above the anime grid/list.
- Refined anime grid cards with 16 dp corners, 12 dp row spacing, and tight placement of the episode counter directly beneath single-line titles.

## [0.7.2] - 2026-12-26

Stable release consolidating the 0.7.2 UI/UX pass, including the player secondary surfaces, Settings tabs, and poster/neutral title themes.

- Unified the Anime/Manga library toolbar, refreshed the anime grid and filter strip, readable file/folder/episode labels, shared visual foundation, manga cover states and crop focus, chapter sheet/reader header context, and unified details screens with long-press cover action sheets.
- Collection dialog separates Create and Select with explicit markers and compact-landscape IME scrolling; Planned titles auto-promote to Watching on saved progress without overriding Completed/Dropped, counts stay aligned, and Continue Watching shows `Ep. N · M:SS`.
- Track selector now shows language and release metadata, keeps the selected track visible, uses dense 48 dp rows with a non-color marker, and preserves saved preferences.
- Compact player sidebar header fits at least five episodes at 800×360; episode notes clarify episode scope, show a live `Note at MM:SS` timecode, and scroll with the landscape keyboard; the Next Episode countdown uses PlayerTokens.
- Title surfaces, dropdown menus, dialogs, bottom sheets, manga chapter lists, and collection menus follow the poster/cover color when available; global chrome follows the selected accent; titles without a usable poster use the neutral theme. Menu, dialog, sheet, drawer, and title-bar surfaces carry stronger theme-tinted tones.
- Settings compact tabs scroll with edge fade cues, auto-reveal the active tab, keep 48 dp targets and large-text fit; section headers use the shared label tracking token.

## [0.7.2-beta.6] - 2026-12-25

- Unified the Anime and Manga details screens: Manga Details now uses a cover-derived backdrop, exact 2:3 cover, one full-width Read/Continue CTA, an equal-width secondary action grid, distinct automatic fetch vs manual search actions, a single empty metadata message, shared expandable descriptions, flat metadata tags, and a separated danger-styled remove action.
- Anime Details adds a primary Start/Continue CTA near the title and episode list with responsive 320 dp / 200% text layout, plus flat episode rows with thin dividers and a high-contrast tonal side-bar marker for the current episode.
- Long-press or `…` on anime cards and manga grid/list cards opens a shared bottom action sheet with the cover and title, platform actions, duplicate actions for manga, and danger-styled removal with named confirmation text.
- Collection dialog visually separates creating a new collection from selecting an existing one with an explicit checkmark and selected surface, clear Create/Add button labels and disabled states, and keyboard-aware scrolling in compact landscape.
- Planned titles now auto-promote to Watching when the first playback progress or watched episode is saved without overriding manual Completed or Dropped; legacy Planned records with existing progress are normalized on startup, filter counts share one source, and Continue Watching shows the exact resume point (`Ep. N · M:SS`).

## [0.7.2-beta.5] - 2026-12-25

- Chapter sheet header now shows the manga title, and empty chapter titles fall back to a numbered chapter label instead of a generic heading.
- Removal is styled consistently as a dangerous action with a delete icon and danger-tinted confirm button in manga card menus and chapter sheets; confirmations name the title/chapter and explain that files on disk are not deleted.
- Current chapter rows use high-contrast primary text on the selected surface alongside the tonal fill, side bar and check marker; `Merged · N sources` is demoted to quiet secondary text.
- Manga reader header shows a single chapter label (`Chapter N of M`, combined with a meaningful custom chapter name) instead of repeating the chapter number.

## [0.7.2-beta.4] - 2026-12-25

- Manga library covers now have explicit missing, loading, error, and ready states: monogram placeholders, static loading indicator, distinct error icon, cache/source metadata, and aspect-aware decode resolution.
- Landscape manga spreads default to a left/front-half crop with a persisted Left/Center/Right selector in the Set Cover dialog; portrait covers stay centered.
- Manga list rows moved chapter and menu actions inside the card surface; empty state reduced to short text and one button; cards use the shared card radius.
- Chapter sheet rows use the book/chapters icon instead of the CPU chip, and Previous/Next chapter buttons are aligned as equal halves with 48 dp targets.

## [0.7.2-beta.3] - 2026-12-25

- Mapped design radii (card 14, chips 10, inputs 14, dialogs 24, bottom sheets 28) and a single subtle shadow token into the shared theme; PlayerTokens are unchanged.
- Replaced the chapter music-note glyph with a book/chapters Iconsax glyph across the manga library, details, reader button, and manga indexing settings.
- Added shared foundation components: 48 dp `AppBackButton` across reader, details, and settings; tonal + 3 dp side-bar `CurrentRowHighlight` for the current episode/chapter; and `ExpandableDescription` with a 48 dp Read more/Show less control.
- Added `MetadataSanitizer` to strip `[[...]]`, paired/nested BBCode and link wrappers while preserving paragraphs, punctuation, Cyrillic, Japanese, and emoji; applied it in Shikimori and manga metadata imports and in details display, with UTF-8 decoding for Shikimori responses.

## [0.7.2-beta.2] - 2026-12-25

- Added a shared media label formatter that safely decodes percent escapes and SAF paths, strips `content://` route prefixes, keeps full decoded paths in tooltips, and disambiguates duplicate file and folder names.
- Reworked anime episode rows so the episode number and `Resume at` lead while the formatted filename is secondary; player sidebar and overlay filenames, Manga folders, and Library folders in Settings now show readable labels instead of raw paths.

## [0.7.2-beta.1] - 2026-12-25

- Added a shared 56 dp library toolbar with a fixed-position Anime/Manga switch, menu button in both libraries, mode-aware drawer actions, Sort/View/Search for anime, and View/Folders for manga.
- Refreshed the anime library: full-bleed 2:3 posters in a two-column phone grid, expandable search with Back-to-close and a clearable active-query chip, scrollable quick filters inside the content, proportional Continue Watching next-card peek, and simplified empty states.
- Moved manga folder management (Add folder/Rescan) into the Manga folders sheet and drawer; added Browse/Status grouping for anime and Add/Rescan/Folders/Settings in the Manga drawer.

## [0.7.1-beta.3] - 2026-12-25

- Redesigned the mobile landscape video player overlay in YouTube style: centered `64 dp` semi-transparent black play/pause and `48 dp` previous/next episode circle controls (dimmed at `35%` opacity when unavailable), removed the bottom dock panel in favor of a `3 dp` progress bar with `12 dp`/`18 dp` thumb and inline `2 dp`-gapped skip segments, soft top/bottom gradients, and `200 ms` control fade.

## [0.7.1-beta.2] - 2026-12-25

- Restored the Hialyth Android `applicationId` and namespace (`com.cogitaio.hialyth`; debug builds use `com.cogitaio.hialyth.debug`) from `develop`, aligning beta packaging with the Hialyth app identity.

## [0.7.1-beta.1] - 2026-12-25

- Added Screening Room player foundations: player tokens, dock, identity, control tiles, restyled play/pause button, timeline and cue rail, status overlay, and accent-aware track/speed controls.
- Added a dedicated non-interactive subtitle layer that reserves space for player chrome and the sidebar, and isolated overlay controls while the sidebar is open (P0-1).
- Fixed manga grid cards so the chapter action has its own layout area and saved progress remains fully visible at large text scales (P0-2).

## [0.7.0] - 2026-12-24

- Completed the modernization pass on Flutter 3.50.4 / Dart 3.14 / AGP 9.1.1, Riverpod 3 `Notifier`, and `material_ui` with compatibility wrappers for unmigrated packages.
- Hardened the startup error screen across landscape and large text scales.
- Added viewport/DPR-sized cover decoding and upgraded `cached_network_image` to 4.1.2.
- Unified Android SAF access through `hialyth/android_documents`, preserving persisted grants and saving manga reading progress; RAR support requires the `arm64-v8a` build.
- Introduced stable `MAJOR.MINOR.PATCH` releases and build-number automation in `tool/android_release.py`.

## [0.7.0-beta.2] - 2026-12-24

- Fixed manga retry scan settling in automated tests.
- Aligned beta release metadata and master/develop sync.

## [0.7.0-beta.1] - 2026-12-24

- Updated baseline to Flutter 3.50.4, Dart 3.14, AGP 9.1.1, `material_ui`, and `flutter_riverpod` 3.5.0 (`Notifier` API migration).
- Added cooperative manga scan cancellation, volume/series grouping (`ComicInfo.xml`, cover selection, copy grouping, manual cover controls), and duplicate snapshot revalidation while preserving reading progress.
- Upgraded file pickers and shared persisted SAF directory selection across libraries.

## [0.6.0] - 2026-12-23

- Added local-first manga library and reader MVP with a dedicated Isar database (`manga.isar`), Android SAF support, CBZ/CBR/RAR archive support, content-hash duplicate detection, and optional Shikimori metadata.
- Completed Android M1–M10 reliability and UX pass: single-tap player entry, immediate resume when duration is known, safe collection dialog saves, scan progress/cancel/retry feedback, persistent search across layout changes, platform-appropriate folder actions, library drawer gesture priority and predictive Back, neutral low-saturation artwork handling and contrast fixes, and player scrub preview/cancel-restore/focus isolation.

## [0.5.0] - 2026-11-24

- Introduced pure-black artwork-led dark theme, collapsing mobile library header, left-half swipe navigation drawer, and draggable poster gesture on mobile details.
- Switched library folder scanning to manual-only refreshes.

## [0.4.0] - 2026-11-16

- Added signed Android split-APK release pipeline, SAF document access, mobile player controls, and reduced-motion support.

## [0.1.0] - 2026-11-10

- Initial desktop release (Windows and Linux) with local media scanning, Shikimori metadata, MediaKit playback, AniSkip OP/ED skipping, and collections.
