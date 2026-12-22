# Namida · Interface design guide for agents

**Goal.** Bring Namida’s compositional clarity, information density and interaction quality to a media app. Start with one working journey using real data. Preserve the product’s terminology, routes and playback state. Treat listening parties, maps and equalizers as layout examples wherever those features fall outside the product.

**Using this guide in Hialyth.** Follow the [roadmap](../../ROADMAP.md) for scope and sequence, the [design system](design-system.md) for visual decisions and [Dart tokens](../../lib/theme/) for implemented values. The [earlier audit](reference-audit.md) covers different builds and includes runtime evidence. Open the [illustrated edition](namida-spec.html) locally to inspect all six boards and the video frame. This guide adds reference material only.

| Reference pattern | Hialyth application |
|---|---|
| Home shelves and track list | Compare Continue Watching, the library grid and list using the same titles. Preserve the existing search, filters, resume eligibility and header behavior. |
| Collection details and queue | Compare the poster, title, episode list, progress and collection actions. Keep portrait posters and anime status semantics. |
| Mini-player, waveform and full player | Review the existing path from a title to an episode, timeline scrubbing, playback controls and return position. Keep MediaKit and the video timeline. Mini-player and audio features remain examples. |
| Type and motion | Use AppTypography with Inter and JetBrains Mono, AppIcons, AppSpacing, AppRadii, AppBreakpoints and AppMotion. The type trials and timings below describe the reference and possible experiments. |
| Dynamic color and glass | Keep the dark foundation, user accent and neutral video chrome. Limit poster color to title-specific elements. Reserve glass for video controls and respect reduced transparency and the layer budget. |

**Evidence.** [Namida 8.8.0-beta+261203171](https://github.com/namidaco/namida/tree/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5), commit dated 3 December 2026, six supplied screenshot boards and a 41-second player recording. The visuals may show different versions. This review used static source analysis. The reviewed revision was not built or run.

**Reading key.** “Source” identifies values from the pinned revision. “Frame” identifies observations or measurements inside the device viewport. Unmarked instructions and starting values are proposals for a new implementation. Flutter dimensions are logical pixels before system scaling. Timings are milliseconds. Exclude presentation gradients, device frames, system clocks and large captions outside the devices.

## 01 · First working journey

Build **library → play → mini-player → full player → return to the same row** in a reference prototype. This exposes type quality, artwork handling, layer depth, theming and motion in one pass. For Hialyth, use the equivalent episode journey above within the assigned milestone. Defer particles, extra screens and fine shadow tuning until this passes review.

1. Capture baseline screenshots and a reproducible dataset. Locate the root theme, router, owner of the current item, image cache and text scale settings. Identify reusable pieces.
2. Build a 412-wide comparison view with sorting, 12 rows of mixed-script titles, a current row, a pinned player and navigation. Check it in grayscale. Title, artist, metadata and primary action should remain distinguishable.
3. Exercise light and dark reference themes with cool, warm and nearly gray artwork in sequence. Dimensions, scroll offset and button positions should stay stable.
4. Implement expansion, seeking, pause and return. Cancel a drag halfway through. Then reuse the components in a grid and a modal menu.
5. Capture both themes. Review silhouette, spacing, type, tone, motion and effects in that order. Fix shared defects in the theme or common component.

**Visual principle.** Let artwork carry saturation. Surrounding surfaces pick up a quiet tint. Image edges and text baselines establish the list rhythm. In the player, lead the eye from the media to the title, waveform and single large action. Temporarily remove artwork and check that the structure still reads clearly.

## 02 · Typography and icons

**Source.** The [manifest](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/pubspec.yaml#L342-L358) bundles nine weights of Lexend Deca under `LexendDeca` and two icon families, `broken` and `broken_filled`. The [theme](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/core/themes.dart#L17-L108) falls back to sans-serif and Roboto. The [default scale](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/settings_controller.dart#L130-L134) is 0.85, [applied through MediaQuery](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/main.dart#L912-L914). Copying nominal sizes alone makes the layout look larger.

| Role | Source size / weight | At 0.85 | Prototype size / line height / weight |
|---|---|---|---|
| Home title | 32 / 700 | 27.2 | 28 / 34 / 700 |
| Section heading | 17 / 700 | 14.45 | 16 / 21 / 700 |
| Primary row | 15 / 600 | 12.75 | 14 / 18 / 600 |
| Artist in list | 13 / 500 | 11.05 | 13 / 17 / 500 |
| Album and year | 13 / 400 | 11.05 | 12 / 16 / 400 |
| Count and time | Component-specific | — | 12 / 16 / 500 |
| Player headline | Frame estimate | — | 18 / 23 / 700 |

**Cyrillic.** An fc-query check of the bundled LexendDeca-Regular character map found no Russian Cyrillic letters. To match the Latin samples, bundle Lexend Deca locally at explicit weights 400, 500, 600 and 700. For a Russian-first prototype, evaluate Manrope at the same weights across the whole line, including Latin. If artist names retain Lexend, specify Manrope as a fallback and inspect mixed-script joins. Keep appropriate system fallbacks for Japanese and emoji.

Compare “Ночные поезда • Ёлка”, “Моя музыка — Night Drive Ⅱ”, “東京の夜” and “04:59 → 05:00”. Check x-height, digits, ascenders, descenders, diacritics and truncation. Start with zero tracking. Right-align time in a dedicated slot and use tabular figures where available. Preserve system text scaling. The last column already accounts for density, so apply no additional 0.85 multiplier.

**Source.** The [track row](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/library/track_tile.dart#L377-L411) uses weight to distinguish three lines, omits empty fields and ellipsizes each line independently. Tracks typically lead in the library. Artists lead in the pictured player. Let the presentation choose the order.

**Icons.** [Broken](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/core/icon_fonts/broken_icons.dart) uses short gaps in the outline, rounded ends and open counters. Choose one family licensed for the intended use. For an independent alternative, try Lucide and match transport stroke weights. Start with a 24-unit grid, a 1.6–1.8 stroke, 20–22 primary glyphs and 16–18 secondary glyphs. Fill the favorite icon when active. Optically align the Play triangle with Pause. Provide accessible names and touch targets of at least 48×48. Check the [project license](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/LICENSE) and each asset’s terms before reusing files.

## 03 · Color, surfaces and depth

**Frame.** These frequent colors from broad flat regions of the PNGs are checkpoints for the rendered result. A sampled pixel alone cannot reveal the original accent and opacity.

| Screen | Base | Second layer |
|---|---|---|
| 1 · Home | #D9DBDD | #ECEEF0 |
| 1 · Genres | #CCE2E6 | #E8F1F5 |
| 4 · Statistics | #DDD1DE | #E6E0E9 |
| 6 · Queues | #141211 | #2D2928 |
| 6 · Search | #171214 | #2B2426 |

**Source.** The [themes](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/core/themes.dart#L151-L212) use Material 3, ColorScheme.fromSeed, fidelity and a contrastLevel of 0.05. The light scaffold blends 24% accent over white. The cardColor and CardTheme inputs are 14% and 18% with an extra tint multiplier. At 0.8 the effective values are 11.2% and 14.4%. Dark mode accounts for the pitch-black setting. The [palette controller](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/current_color.dart) manages artwork colors and caching. [NTheme](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/core/ntheme.dart#L40-L65) starts each new transition from the color currently on screen.

**Prototype recipe**

1. Define canvas, surface, raised, player, ink, muted, accent, onAccent, outline, scrim, danger and success in one theme object. Keep brightness, density and accent independent.
2. Extract a palette from a 64×64 thumbnail outside painting. Ignore transparent pixels. Select a frequent mid-lightness color. Keep low-saturation artwork neutral. Fall back to a fixed blue-gray on error. Cache by artwork ID and version.
3. Derive a quiet surface tint and a stronger action color. Start light mode with the ratios above. For dark mode try #141416 and #28282D with 4–8% tint. Compare with the warm pair in the table. Preserve error and success meanings across tracks.
4. Source text uses black at 0.63 / 0.59 / 0.47 or white at 0.82 / 0.71 / 0.67 opacity. Check composited contrast. Target 4.5:1 for normal text and 3:1 for large type and meaningful icons. Darken secondary text in light mode as needed. Check intermediate transition frames.
5. In a dynamic-theme prototype, change the global palette only on media changes or explicit selection. An item can tint its own menu. During A → B → C discard a late B result. Keep the previous palette while computing. Respect a manually locked theme. For Hialyth, apply this logic only to local poster accents.

**Depth.** Keep the library flat. Separate cards by tone. For a raised cover try y=3, blur=10, black at 16%. For Play try y=1, blur=10, accent at 32%. If using the reference dialog effect, start with one background blur at sigma 6 and a 38% scrim. Provide an opaque alternative. Turn shadows off and check that the primary action remains clear.

## 04 · Geometry and reusable components

**Source.** [Dimensions](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/core/dimensions.dart#L139-L173) and the [home page](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/pages/home_page.dart#L1149-L1156) establish independent anchors. The standard track extent is 70 + 4 + 4 + 4 = 82, playlist extent 98 and saved queue extent 90. A mix item is 240 wide. At a radius multiplier of 1, CardTheme uses 14 and [dialogs](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/core/themes.dart#L274-L283) use 24.

| Component | Starting geometry | Layout rule |
|---|---|---|
| Shell | Margins 16, dense list 12, grid 4–8 | Top bar 56 plus system inset. Separate sections by 24–32 and internal elements by 8–12. |
| Section heading | Icon 22, gap 8, minimum height 40 | Title and count at the leading edge, navigation at the trailing edge. Omit arrows without destinations. |
| Media row | Artwork 66–70, radius 6–8, gap 12 | Put text in Expanded. Reserve trailing time and menu. Drop tertiary metadata first. |
| Collection | Artwork 74, queue 64 | Clip a 2×2 collage once around the perimeter. Keep internal seams square. |
| Grid card | Radius 12–14, gap 8 | Square art over a caption with 8 padding and two lines of 18 + 16. |
| Mix and recent item | 16:9 around 230 wide and a square around 98 | Reveal the next card edge. Give the timestamp its own backing. |
| Filter | Visible height 28–34, radius 6–10 | Combine fill with a mark or weight. Scroll the selection into view. |
| Action panel | Radius 18–24, padding 14–24 | Pin critical actions and scroll long content separately. |

At width 412, side margins 4 and gutter 8 yield two columns of 198. For wider layouts use floor((available width + 8) / (184 + 8)), with at least one column. At width 360 two columns of 172 are acceptable at normal text scale. Recalculate caption height for larger type and fall back to one column when necessary.

**Artwork.** Fill the square with one image. Split two vertically. For three, give the first half the area and stack two squares beside it. Use 2×2 for four. Keep order stable by key. Empty collections get a themed glyph in the same footprint. Reserve circles for artists and participants. Preserve video aspect ratio. Decode at the displayed size adjusted for DPR and replace placeholders without moving text.

## 05 · Player and motion

See the [gesture analysis](namida-gestures.md) for recognizer priority, sensitivity thresholds, cancellation and Hialyth integration tests.

**Frame.** At 00:16, scaling the 1080×2400 recording to 360 wide places the video at approximately x=11…349 and y=191…381. The waveform is centered at y≈589 and Play/Pause at y≈673. Sparse dots move, time changes and playback advances across the waveform while the layout stays stable. Treat the opening and closing fades as recording effects when assessing page transitions.

**Mini-player.** [The panel](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/packages/miniplayer_base.dart#L1646-L1704) starts at height 82. Inset it 6 horizontally and place it 8 above navigation. Keep a leading slot for a square or a centered 16:9 video. Follow with two text lines, Previous, Play/Pause and Next. Draw a 2-unit progress line along the bottom with a 16-unit inset. On narrow screens move Previous into the full view first. Calculate list padding from visible pinned layers and the safe area, accounting for space already consumed. The last item must scroll fully into view.

**Full player.** Put collapse, centered queue position and context, and overflow in the top row. Reserve an artwork area below. On board 5 the square occupies about 94% of the inner width. Video at that width is shorter. Center it in the free space while anchoring controls below. In short windows reduce whitespace and media size first. Place metadata opposite the favorite action. Follow with the waveform, time labels flanking transport, then source and secondary modes. [Button metrics](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/packages/miniplayer_base.dart#L2819-L2837) give a maximum glyph of 40 inside a circle of 68. Try a 44 circle in mini mode and 68 in full mode.

**Waveform.** The [painter](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/waveform.dart#L264-L292) draws bars around the centerline and clips the played layer to progress. Start with one bar every 4–5 units, 54% of the pitch in width and round caps. Prepare amplitudes ahead of time and resample when width changes. Fall back to linear progress without data. Disable seeking for unknown duration. Preview the time during drag and issue one seek on release. On cancel restore the actual position. Support keyboard control and accessible time announcements.

**Lyrics.** Replace only the central area. Blur a copy of the cover behind the lyrics. Highlight the current line with a broad tinted strip and fade surrounding lines toward the edges. Derive the active index from playback time. Suspend auto-follow during manual scrolling and provide a “Current line” action to resume. Allow ordinary scrolling for unsynchronized lyrics.

| Event | Time | Behavior |
|---|---|---|
| Palette change | 250, [source](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/core/constants.dart#L1647) | Interpolate color roles together while keeping geometry stable. |
| Panel snap | 300, [source](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/miniplayer_controller.dart#L622-L632) | Follow the finger directly during drag. Use velocity and distance on release. |
| Press | 90 in, 140 out | Local tint and a scale down to 0.97 on the large action. |
| Menu and dialog | 160 and 220 | Opacity and scale 0.97 → 1 with easeOutCubic. Grow a menu from its anchor. |
| Cover replacement | 180 | Crossfade within fixed bounds without flashing the canvas. |

Drive expansion with one parameter p from 0 to 1. Bind media bounds, radius, text position and control scale to it. At p=0.5 only one copy of the title should be readable. Give waveform drags to seeking and vertical header drags to the panel. Back closes the menu first, then the queue or lyrics, then the player. With reduced motion, remove particles, bounce and large transitions while retaining direct manipulation.

## 06 · All 18 reference states

### 1 · Home, genres and playlists

- **Home.** Alternate wide mixes, compact recent items and a shelf with period selection. Two thin offset edges suggest a stack behind a mix. Give the current item a fine outline. Scroll each shelf independently.
- **Genres.** Align count and sort on one axis above a dense grid. Four artwork fragments preview a collection. Keep its title and duration on a calm surface.
- **Playlists.** Four system destinations form a 2×2 group with locally colored icons. Follow with quick picks, tags and the regular list. For an empty library retain Create and hide empty shelves.

### 2 · Sorting, details and adding tracks

- **Sorting.** Anchor the menu to the active field. Show criterion and direction separately. Flip the opening direction near an edge. Retain the visible item by ID when reordering.
- **Details.** Stretch an artwork strip behind the header and fade it into the canvas. Overlay one crisp collage beside the title and count. Follow with actions, time range and a list with trailing statistics.
- **Add tracks.** Present methods in a dialog with a heading, short explanations and grouped actions. Dim the background. Keep internal rows flat.

### 3 · Settings, lyrics and track menu

- **Settings.** Put frequent actions first. Repeat icon, title, explanation and disclosure below. Allow two-line descriptions and growing rows. Search should open the actual setting.
- **Lyrics.** Compare with the dark player on board 5. Keep transport and metadata anchored while swapping artwork for lyrics.
- **Track menu.** Repeat the selected item’s thumbnail and name in the header. Expand related entities inline. Pin two common queue actions below. Test a selection different from the playing item.

### 4 · Statistics, listening party and map

- **Statistics.** Pair bold values with quieter units, followed by period selection and a single-hue chart. Show direction with arrows and signs. Identify the comparison period and provide a text equivalent.
- **Room.** Use large groups with lighter headers. Keep code and QR together, stacking on narrow screens. Spell out connection state. Separate Leave from invitation actions.
- **Map.** Give the graph the whole canvas. Use rings for groups and a double outline with stronger connections for selection. Cull overlapping labels when zooming out. Provide search, recentering and an alternative list.

### 5 · Drawer, dark player and equalizer

- **Drawer.** Leave part of the dimmed source page visible. Highlight one route. Keep the theme control separate from scrolling links in long lists.
- **Player.** The saturated square overlaps the upper edge of the lower panel. A cool tint on the button, heart and progress is enough. The composition should still work without particles.
- **Equalizer.** Repeat parameter, value, reset and slider in that order. Give the zero line more contrast than the grid. Link the selected point to its value and frequency band. Enable precise changes without dragging.

### 6 · Queues, search and separators

- **Queues.** Give each saved session one surface. Place the collage first, followed by source, count and absolute date. Put relative time and menu at the trailing edge. In compact mode move time below the name.
- **Search.** Preserve raw input and caret. Normalize punctuation only in the search key. Separate sources with tabs and result types with counted filters. Keep a single result at normal card width. Reject stale responses.
- **Separators.** Group rules by field in a small window. Show active characters and exceptions. Preview parsing during editing. Keep Done accessible above the keyboard.

## 07 · Project integration

**Ownership.** The theme owns type, geometry, motion and color roles. A palette service returns keyed data. The shell handles navigation, overlays and usable bounds. In a reference architecture, MediaArtwork handles aspect ratio, loading and collage layout. MediaRow receives formatted lines and actions. PlayerSurface reads a single playback state. Keep time and waveform repaints local. Reuse the playback engine throughout expansion.

**Wide windows.** [Namida’s controller](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/miniplayer_controller.dart#L210-L223) switches at W/H > 1. Base player width is 400. Above W/H = 1.5 it becomes 0.68H with a cap of 0.4W. Check remaining room before adopting this pattern. At 1280×720 a panel of about 490 and navigation of 72 leave 718 for the list. At 840×560 widths of 336 and 72 leave 432. If two columns of at least 240 are essential, collapse the reference player to a bottom bar at 840. Preserve active item and scroll position across resize. Support hover, visible focus, Esc, Enter and keyboard context menus.

**States.** Keep loading placeholders in the final layout. Retain an actionable row when artwork fails. Show the query and Reset filters for empty results. Keep local data accessible offline. For missing files explain the reason and offer Retry. When playback has no current item remove the mini-player and its reserved inset. Selection, playing and favorite can coexist and each needs its own indicator.

**Hialyth review path.** Start at `lib/presentation/library_screen.dart` and `lib/providers/library_provider.dart`. Check the compact header in `lib/presentation/library/phone_library_header.dart`. Follow episode selection through `lib/presentation/anime_details/` to `lib/presentation/player/player_screen.dart` and `lib/providers/player/player_provider.dart`. Check the narrowest supported layout and desktop keyboard flow before changing a shared token. Use the existing test cases in `test/app_theme_extension_test.dart`, `test/desktop_screens_test.dart`, `test/glass_surface_test.dart` and `test/playback_timeline_test.dart` as applicable.

## 08 · Acceptance and handoff

The following targets apply to the reference prototype. For Hialyth use the assigned milestone’s checks and the [device verification recipe](reference-audit.md#repeatable-verification). Keep desktop evidence separate from Android measurements.

| Check | Reproduction | Acceptance |
|---|---|---|
| Density | 360×800, 412×915, 430×932 | At scale 1 on 412×915 with top bars and mini-player, at least seven full standard rows fit. The last row is reachable. |
| Text | RU/EN, scales 1 / 1.3 / 2, long name, missing album | No overflow. Actions remain accessible. Details expose the full name. |
| Theme | White, near-black, red and gray covers in both themes | Text, focus and time stay legible. No white flash or stale palette. |
| Motion | p=0 / 0.5 / 1, cancel, rotate, return | No jump, duplicate audio or controls, or lost position. |
| Overlays | Open a menu near the bottom, then a dialog with keyboard | Dismissal works and focus returns to the invoker. The background receives no taps. |
| Performance | Profile build, warm cache, 20 seconds of fast scrolling and 10 expansions | Target p95 separately for UI and raster ≤16.7 ms at 60 Hz or ≤8.3 ms at 120 Hz. Record device and results. |
| Regression | Freeze clock, palette, position, artwork and animations | Golden captures repeat. Review differences before updating baselines. |

**Review order.** Normalize views by inner phone width. Compare thumbnails at 25%, then text and edges at 100%. Align guides to covers, text starts and trailing actions. Check size, tone and spacing independently. Ignore differences in the presentation frames.

**Agent deliverables.** Supply changed components and tokens, before/after screenshots for supported themes, a recording of expansion and cancellation where applicable, test results and deliberate deviations. For Flutter run `flutter analyze` and `flutter test` with project flags. Inspect diffs before refreshing goldens. Identify any device metrics that could not be measured.

**Ready-to-use agent brief**

> Read this guide and identify existing integration points. For a reference prototype, implement the journey in section 01 with project data and try the last typography column. For Hialyth, use the assigned roadmap scope, existing tokens and equivalent anime journey. Preserve behavior and localization. Check Cyrillic, supported themes and relevant list and playback states. Reuse reviewed components across in-scope screens. Run the applicable acceptance checks and state which ones passed.
