# Hialyth UI/UX Implementation Plan

## Process Rules

- Work **one stage at a time**, each in its own git branch.
- **Before coding** a stage: show the exact changes planned for that stage and wait for approval.
- **After coding** a stage: run `flutter analyze` and relevant `flutter test` targets, then **wait for your check on the phone** before merging.
- **Never push** without explicit approval.

All decisions below are resolved as **Option A**.

---

## Verification Summary (Codebase vs. Sources)

- `docs/DESIGN.md` (identical to `docs/design/DESIGN.md`), `docs/UI_UX_PLAN.md`, `docs/UI_UX_AUDIT.md`, and `ROADMAP.md` are the active sources; root `DESIGN.md` and `UI_TASKS.md` do not exist in the repository.
- `docs/design/screening-room-spec.md`, `docs/design/design-system.md`, and `docs/design/reference-audit.md` are no longer present in the tree.
- **Already done:** P0-1 (player subtitle layer + sidebar overlay ownership), P0-2 (manga card chapter button separated from progress), Screening Room Stage 1 and the mobile YouTube-style landscape overlay.
- **Open/conflicting:** anime library double header vs `docs/DESIGN.md`; raw `content://` and `%3A` filenames; playlist icon for manga chapters (`VS-1`); shared selection/back/danger/tokens (`VS-2`–`VS-5`); `[[...]]` markup (`D-2`); manga cover states/cropping (`D-3`/`D-4`/`P1-3`/`P1-4`); chapter sheet & reader header (`P1-5`/`P1-6`/`P2-2`); details screens (`P1-7`–`P1-9`, `P2-3`, `P2-4`); collection dialog & status consistency (`P1-11`, `D-5`/`P1-10`); player secondary surfaces & real-video check (`P1-12`, `P1-13`, `P2-7`, `Stage 2/3`); settings tabs & typography (`P1-14`, `VS-4`); drawer/filters/Continue Watching (`P2-5`, `P2-6`).

---

## Stages

### Stage 1 — Anime Library Screen & Shared Anime/Manga Toolbar
- **Goal:** Replace the double top chrome and the 250/130 dp collapsing anime header with one shared 56 dp toolbar (including a fixed-position Anime/Manga switch and a menu button on the left in both modes) used by both libraries, and align the anime grid, spacing, empty state, drawer grouping, search/Back behavior, filter strip, and Continue Watching peek with `docs/DESIGN.md`.
- **Task IDs:** `TODO 1`, `P1-1` (Anime + shared header), `P2-5`, `P2-6` (№6, №7, №37, №38).
- **Files:** `lib/presentation/library/media_library_shell.dart`, `lib/presentation/library/library_toolbar.dart` *(new; replaces `phone_library_header.dart`)*, `lib/presentation/library_screen.dart`, `lib/presentation/manga/manga_library_screen.dart` (header + drawer actions), `lib/presentation/manga/manga_folder_actions.dart` *(new helper extracted for drawer reuse)*, `lib/presentation/library/library_drawer.dart`, `lib/presentation/library/library_folder_actions.dart`, `lib/presentation/library/library_components.dart`, `lib/widgets/media_card.dart`, `lib/providers/library_provider.dart`, `lib/l10n/app_en.arb` (+ generated).
- **Shared components affected:** `LibraryToolbar` + `MediaModeSwitch` (new shared header), `LibraryDrawer`, `AnimeCard`, `ContinueWatchingSection`.
- **Steps:**
  1. Remove `_MediaModeBar` from `MediaLibraryShell`; keep `IndexedStack` and `mediaLibraryModeProvider` persistence. Raise `LibraryDrawerHost` into `MediaLibraryShell` so the left menu button works in both Anime and Manga modes (Manga drawer exposes Add folder, Rescan, Folders, Settings, and Showcase when enabled).
  2. Toolbar height `56 dp` with 48×48 targets and comfortable breathing room: left — menu button (always on phone/compact, both modes) + fixed-position two-option Anime/Manga switch (responsive via `LayoutBuilder`: labels when they fit, icon-only segments with tooltips/Semantics on narrow widths or large text, non-color selected state); no `· N` counter in the toolbar. Right — Anime: Sort, View, Search; Manga: View, Folders.
  3. Search expands under the toolbar (250–300 ms, reduced-motion aware) and requests focus. Back chain: close Drawer first; otherwise Back unfocuses/closes search (keeping the typed query); otherwise normal route Back. When search is collapsed with a non-empty query: active indicator on the search icon plus a clearable query chip in the library content. Count shown via the Anime filter strip / section header and a compact Manga count line above the grid.
  4. Move Anime `Add folder` and `Rescan` out of the toolbar: into the drawer, wide `LibraryNavigation` sidebar, empty-state CTA, and Manga Folders sheet (which gets a `Rescan` action). Regroup Anime drawer visually into standalone sections (`All titles`, `Collections`) and a secondary `Status` group while keeping provider indices intact. Showcase console moves from the header into the drawer (and wide sidebar).
  5. Anime grid: 16 dp margins, 2 columns on phone, 8 dp column gap, 16 dp row gap, full-bleed 2:3 cover (text block gets 12 dp inner padding), 2-line title, one info line, thin 3 dp progress; simplify empty state to short text + one button.
  6. Keep Anime quick-filter chips strip inside `CustomScrollView` (scrolls with content, not pinned). Active search query chip appears at the front of the strip when search is collapsed.
  7. `ContinueWatchingSection`: compute phone card width proportionally from screen width (clamped, e.g. `(width * 0.80).clamp(240, 340)`) so the next card's edge peeks proportionally on narrow and large phones.
- **Dependencies:** Decision **Q1 = A** applied.
- **Risks:** Updating many geometry-oriented tests; fitting the toolbar at 320 dp / `textScale` 2.0 without overflow; preserving M8 drawer gestures, M5 search state across rotation, Back/predictive-back ownership, and pinned scan banner behavior; updating library golden screenshots.
- **Automated checks:** `flutter analyze`; updated `test/media_library_shell_test.dart`, `test/library_drawer_test.dart`, `test/library_refresh_test.dart`, `test/mobile_layout_test.dart`, `test/desktop_screens_test.dart` (+ golden refresh); new paired header/golden + grid aspect + Continue Watching peek + Back/search tests.
- **Check on phone:** Single 56 dp toolbar without double bars; menu button and switch stay in the same place in both Anime and Manga; Search opens under the bar with keyboard, Back closes it first and keeps the query with a visible clear chip/dot; 2:3 full-bleed grid; proportional next-card peek in Continue Watching; filter strip scrolls away with content; drawer sections + Add folder/Rescan/Settings; empty and no-results states; 320–390 dp widths and large text.

### Stage 2 — Readable File, Folder, and Episode Names
- **Goal:** Replace raw SAF URIs, `%3A` escapes, and truncated technical filenames with readable labels everywhere.
- **Task IDs:** `D-1`, `P1-2` (№4, №5, №21).
- **Files:** `lib/utils/media_label_formatter.dart` *(new)*, `lib/presentation/player/widgets/player_sidebar.dart`, `lib/presentation/anime_details/widgets/right_info_panel.dart`, `lib/presentation/manga/manga_library_screen.dart`, `lib/presentation/settings/settings_screen.dart`.
- **Shared components affected:** `MediaLabelFormatter`.
- **Steps:** create deterministic formatter (decode `%XX`, strip `content://`/SAF prefixes, keep trailing meaningful folder segments, disambiguate identical basenames, keep full path for details); apply to player episodes, manga folders, settings folders; reorder Anime `EpisodeRow` so episode number + `Resume at` lead and formatted filename is secondary.
- **Dependencies:** None.
- **Risks:** Over-stripping names or malformed `%` sequences.
- **Automated checks:** `flutter analyze`; new `test/media_label_formatter_test.dart`; `test/player_overlay_test.dart`, `test/episode_navigation_test.dart`, `test/manga_library_test.dart`.
- **Check on phone:** Sidebar episodes, anime episode rows, manga folders sheet, settings folders with Cyrillic/Japanese/duplicate names.

### Stage 3 — Shared Visual Foundation, Icons, Surfaces & Sanitizer
- **Goal:** Align tokens/radii/shadow with `docs/DESIGN.md`, replace the chapter music-note icon, unify back button and current-row highlight, and strip `[[...]]` markup.
- **Task IDs:** `VS-1`, `VS-2`, `VS-3`, `VS-5`, `D-2` (№8, №11, №30 outside player, №34, №39, №43).
- **Files:** `lib/theme/app_theme_extension.dart`, `lib/theme/app_surfaces.dart`, `lib/theme/app_icons.dart`, shared widgets under `lib/widgets/`, `lib/data/services/shikimori_service.dart`, `lib/data/services/manga_metadata_service.dart`, `lib/presentation/debug/design_system_gallery.dart`.
- **Shared components affected:** `AppRadii`/shadow tokens, `AppIcons.chapters`, shared back button, current-row side-bar highlight, description collapse widget, metadata sanitizer.
- **Steps:** add/map `docs/DESIGN.md` radii (`14`, `8–10`, `24`, `28`) and single subtle shadow without breaking `PlayerTokens`; replace `AppIcons.playlist` in manga/chapter points with an existing Iconsax book/chapters glyph; unify back button optical size/48 dp; shared tonal + side-bar current row; sanitize `[[...]]` in both metadata services.
- **Dependencies:** None.
- **Risks:** Global token shifts touching unrelated layouts.
- **Automated checks:** `flutter analyze`; `test/app_theme_extension_test.dart`, `test/app_palette_test.dart`, `test/manga_metadata_test.dart`, `test/animated_state_icon_test.dart`.
- **Check on phone:** Chapter icon reads as book/list; consistent back arrows; no `[[...]]` in descriptions.

### Stage 4 — Manga Library: Shared Header Body, Covers, Placeholders & List Actions
- **Goal:** Finish Manga Library alignment: cover states with monograms, spread cropping, clean list-view actions, simplified empty state.
- **Task IDs:** `P1-1` (manga body), `D-3` → `P1-3`, `D-4` → `P1-4`, `P2-1` (№6, №7, №9, №10, №33).
- **Files:** `lib/presentation/manga/manga_library_screen.dart`, `lib/presentation/manga/manga_details_screen.dart`, `lib/data/services/manga_cover_cache.dart`, `lib/data/services/manga_cover_selector.dart`, `lib/data/services/manga_image_dimensions.dart`, `lib/widgets/cover_image.dart`, `lib/l10n/app_en.arb`.
- **Shared components affected:** Shared toolbar (from Stage 1, already on Manga), `CoverImage`/manga cover widget.
- **Steps:** distinct missing (monogram), loading, and error cover states with stable 2:3 layout; default front-half crop for landscape spreads + left/center/right selector in Set Cover dialog (`Q4 = A`); move list actions into tile surface; shorten empty state to text + one button.
- **Dependencies:** Stages 1 and 3.
- **Risks:** Cover flicker/memory use on spreads.
- **Automated checks:** `flutter analyze`; `test/manga_library_test.dart`, `test/manga_card_layout_test.dart`, `test/manga_prefetch_test.dart`, `test/manga_image_dimensions_test.dart`.
- **Check on phone:** Header consistency, monogram/loading/error covers, spread framing, list rows.

### Stage 5 — Manga Chapter Sheet & Reader Header
- **Goal:** Clarify chapter sheet context, contrast/current marker, destructive deletion wording, and deduplicate reader header label.
- **Task IDs:** `P1-5`, `P1-6`, `P2-2` (№11–14, №32).
- **Files:** `lib/presentation/manga/manga_chapter_sheet.dart`, `lib/presentation/manga/manga_library_screen.dart` (`_MangaCardMenu`), `lib/presentation/manga_reader/manga_reader_screen.dart`, `lib/l10n/app_en.arb`.
- **Shared components affected:** Destructive menu/dialog style, current-row highlight from Stage 3.
- **Steps:** show manga title in sheet header; replace bare `Chapter` fallback with chapter number/source; unify remove action in danger style with explicit target wording; high-contrast current chapter + side bar, demote `Merged · N sources`; single chapter label in reader header.
- **Dependencies:** Stage 3.
- **Risks:** 320 dp wrapping with long titles/badges.
- **Automated checks:** `flutter analyze`; `test/manga_library_test.dart`, `test/manga_duplicate_index_test.dart`, `test/manga_reader_test.dart`, `test/reader_behavior_test.dart`, new `test/manga_chapter_sheet_test.dart`.
- **Check on phone:** Chapter sheet on single/merged manga, current chapter readability, delete confirmation wording, reader header.

### Stage 6 — Details Screens Unification & Long-Press Menu
- **Goal:** Bring Anime and Manga details to the same `docs/DESIGN.md` composition, clean up metadata/description/chips/episode seams, and add cover+title simultaneous action sheets on long press.
- **Task IDs:** `P1-7`, `P1-8`, `P1-9`, `P2-3`, `P2-4`, `D2` (№15–18, №20, №35, №36).
- **Files:** `lib/presentation/manga/manga_details_screen.dart`, `lib/presentation/anime_details/anime_details_screen.dart`, `lib/presentation/anime_details/widgets/left_control_panel.dart`, `lib/presentation/anime_details/widgets/right_info_panel.dart`, `lib/widgets/media_card.dart`, `lib/presentation/manga/manga_library_screen.dart`, `lib/l10n/app_en.arb`.
- **Shared components affected:** Description collapse widget, shared cover+title action sheet, `EpisodeRow` style.
- **Steps:** Manga Details — cover-derived backdrop, exact 2:3 cover, one primary Continue CTA, grouped icon/secondary actions, distinct Fetch vs Search icons/labels, single empty metadata prompt, flat chips, shared Read more; Anime Details — primary Continue CTA near title/controls (`Q3 = A`), flat dense episode list with divider + tonal/side-bar current row (`Q5 = A`); long press on Anime/Manga cards opens bottom action sheet with cover + title at top.
- **Dependencies:** Stage 3; `Q3 = A`, `Q5 = A`.
- **Risks:** Desktop two-column Anime Details regression.
- **Automated checks:** `flutter analyze`; `test/manga_metadata_test.dart`, `test/episode_navigation_test.dart`, `test/mobile_layout_test.dart`, new details/long-press widget tests.
- **Check on phone:** Details visual parity, Read more/less, episode dividers/current marker, long-press sheet.

### Stage 7 — Collection Dialog & Status/Progress Consistency
- **Goal:** Separate create-vs-select in Collection dialog (with landscape IME scroll) and resolve `Planned` vs progress contradictions.
- **Task IDs:** `P1-11`, `D-5` → `P1-10` (№19, №22), ROADMAP landscape IME item.
- **Files:** `lib/presentation/anime_details/dialogs/collection_dialog.dart`, `lib/domain/anime.dart`, `lib/providers/library_provider.dart`, `lib/data/repositories/anime_repository.dart`, `lib/presentation/library/library_components.dart`, `lib/l10n/app_en.arb`.
- **Shared components affected:** `CollectionDialog` (M3 contract preserved), `continueWatchingProvider`.
- **Steps:** visually separate existing collection choice (explicit checkmark/selected surface) from new-name creation, clear disabled/confirm button state, keep input on save error, scroll with IME on compact landscape; auto-promote `Planned` → `Watching` when first progress/watched episode is saved (`Q2 = A`, never overriding manual `Completed`/`Dropped`), align filter counts, show exact resume point (`Ep. N · MM:SS`) on Continue Watching card.
- **Dependencies:** `Q2 = A`; Stage 1 for Continue Watching component.
- **Risks:** M3 async save ownership; existing Isar progress/status data.
- **Automated checks:** `flutter analyze`; `test/collection_dialog_test.dart`, `test/library_provider_test.dart`, new status/progress cases.
- **Check on phone:** Portrait + landscape keyboard in Collection dialog; playing a `Planned` title updates status/counters/Continue Watching.

### Stage 8 — Player Secondary Surfaces & Real-Video Validation
- **Goal:** Finish Track Selector, compact Player Sidebar header, note-tab clarity, Next Episode tokens, and Screening Room Stage 2/3 device validation.
- **Task IDs:** `D-6` → `P1-12`, `P1-13`, `P2-7`, `Screening Room Stage 2 & 3`, `V-1`, `V-2` (№25–28, №41).
- **Files:** `lib/providers/player/player_state.dart`, `lib/presentation/player/widgets/track_selector_dialog.dart`, `lib/presentation/player/widgets/player_sidebar.dart`, `lib/presentation/player/widgets/mobile_player_overlay.dart`, `lib/presentation/player/player_screen.dart`, `lib/l10n/app_en.arb`.
- **Shared components affected:** `TrackSelectorDialog`, `PlayerSidebar`, `PlayerTokens`.
- **Steps:** expose language + release metadata for tracks; selected track visible on open/scroll, language labels, tighter density with 48 dp targets, non-color selection marker; compact sidebar header to fit ≥5 episodes at 800×360; note tab empty state clarifies episode-scoped notes + live timecode + landscape IME scroll; theme tokens for Next Episode screen; unified chapter icon.
- **Dependencies:** Stage 2.
- **Risks:** Landscape text scale clipping in dialogs/sidebar.
- **Automated checks:** `flutter analyze`; `test/player_overlay_test.dart`, `test/player_track_preferences_test.dart`, `test/mobile_layout_test.dart`, `test/mobile_player_redesign_test.dart`, `test/player_golden_test.dart`, new `test/track_selector_test.dart`.
- **Check on phone:** Real MKV/ASS/SRT playback (1–3 subtitle lines, sidebar, loading/error/next episode, bright/dark, Reduce Transparency, track selector language/selected row, landscape notes).

### Stage 9 — Settings Tabs, Typography & Final Device Audit
- **Goal:** Fix clipped Settings tabs, tighten section header tracking, and complete contrast/TalkBack/scale/perf audit.
- **Task IDs:** `P1-14`, `VS-4`, `V-3`, `V-4`, `V-5` (№31, №42).
- **Files:** `lib/presentation/settings/settings_screen.dart`, `lib/theme/app_typography.dart` (if header role added).
- **Shared components affected:** `_SectionHeader`, compact Settings tab strip.
- **Steps:** make compact settings tabs fit/scroll with fade cue and auto-reveal active tab; reduce `_SectionHeader` letterSpacing to token value; update Manga Indexing icon; run final device checks and full test suite.
- **Dependencies:** Stages 1–8.
- **Risks:** Desktop Settings rail regression.
- **Automated checks:** `flutter analyze`; `test/desktop_screens_test.dart`, new `test/settings_tabs_test.dart`, full `tool/mem_run.sh flutter test --no-pub -j 2`.
- **Check on phone:** Narrow Settings tabs, header readability, TalkBack, 150–200% text scale.

---

## Resolved Decisions (All Option A)

1. **Q1 — Toolbar actions:** 48 dp toolbar keeps only switch/count on left and Sort/View/Search on right (Manga: View/Folders); Add folder + Rescan live in drawer, wide sidebar, empty state, and Manga Folders sheet.
2. **Q2 — Status/progress:** Auto-promote `Planned` → `Watching` on first saved progress/watched episode; never override `Completed`/`Dropped`.
3. **Q3 — Anime Details primary CTA:** Add one primary top Continue/Watch button matching Manga Details.
4. **Q4 — Spread manga covers:** Default front-half crop + Left/Center/Right selector in Set Cover dialog.
5. **Q5 — Episode/chapter rows:** Flat dense list with thin dividers and tonal fill + side bar for current row.

---

## Later (Not Worth Doing Now)

- **Russian UI localization (`ROADMAP D6`):** dedicated milestone after layout stability.
- **Cover-derived dynamic UI accent (`docs/DESIGN.md` undecided):** deferred by design rules.
- **Bottom Continue bar / mini-player:** explicitly not adding.
- **Native Android PiP (`ROADMAP D4`):** leave desktop PiP; Android lifecycle complexity not justified now.
- **Full Manga Reader overlay/chapter rail redesign & multi-source metadata:** only specific defect fixes in Stages 3–5 now.
- **Drawer expansion to Details/Settings (`ROADMAP D1`):** keep drawer Library-only.
- **Manga library Sort/Search:** new feature/logic, not part of current UI cleanup.
