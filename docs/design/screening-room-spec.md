# Screening Room — Hialyth video player redesign

Implementation-ready redesign specification for the Hialyth video player. Findings, file and widget references, and acceptance criteria are preserved from the design review.

## 1. Research summary

**Verification basis.** The harness working directory `/home/nekaido/Documents/ProjectVCode/nekaido/nekaido_pre` is a stub containing only empty `lib/` and `build/` directories. The actual checkout is `/home/nekaido/Documents/Projects/ProjectVCode/nekaido/nekaido_pre` on branch `feat/manga-local-reader`; every path, symbol, and line reference below was verified there. The main checkout was not modified. Rendered evidence came from widget tests run in the isolated `/tmp/opencode/hialyth-manga-reader` worktree, whose `lib/presentation/player`, `lib/theme`, and `lib/widgets` were byte-identical to the main checkout. No Midjourney concept image was attached to this session or present in the repository, so no reference-derived choices are claimed.

### 1.1 Player flow

- **Entry points**
  - `AnimeCard._play` in `lib/widgets/media_card.dart` pushes `PlayerScreen` through `AppMotion.pageRoute`.
  - `ContinueWatchingCard` in `lib/presentation/library/library_components.dart` opens `PlayerScreen` from the resume button.
  - `RightInfoPanel._openEpisode` in `lib/presentation/anime_details/widgets/right_info_panel.dart` checks `AndroidDocuments.exists` and then pushes `PlayerScreen`.
- **Screen composition**
  - `PlayerScreen` / `_PlayerScreenState` in `lib/presentation/player/player_screen.dart`: creates a `VideoController`, calls `playerNotifier.loadVideo(...)` from a post-frame microtask, registers keyboard shortcuts and `Focus`, and builds a `Stack` of `Video` (`controls: NoVideoControls`), `PlayerStatusOverlay`, `SeekRippleOverlay`, `PipOverlay` or `PlayerOverlay`, the next-episode overlay, and `PlayerSidebar`.
  - Platform split: `PlayerOverlay.build` returns `MobilePlayerOverlay` when `Platform.isAndroid || Platform.isIOS`; otherwise desktop top bar, bottom control surface, and skip pill.
- **State and control calls**
  - `playerProvider` in `lib/providers/player/player_provider.dart` is an `autoDispose` `StateNotifierProvider<PlayerNotifier, AppPlayerState>`.
  - `AppPlayerState` (`lib/providers/player/player_state.dart`) groups `PlayerPlaybackState`, `PlayerUiState`, and `PlayerTracksState`.
  - `loadVideo`, `playNext`, `togglePlay`, `seek`, `seekRelative`, `setVolume`, `toggleMute`, `setPlaybackSpeed`, `toggleSideBar`, `toggleFullscreen`, and `togglePiP` live on `PlayerNotifier`; UI widgets call the notifier directly.
  - `_PlayerTimeline` in `lib/presentation/player/widgets/player_progress_bar.dart` subscribes to `notifier.player.stream.position` only while controls are visible; the provider throttles stored/UI position updates to once per second. `PlaybackTimeline` keeps local drag state and smoothing.
  - Auto-hide: `PlayerNotifier._startUiHider` hides controls after 3 seconds while playing and not in the sidebar; `beginUiInteraction`/`endUiInteraction` pause that timer during scrubbing and menus.

### 1.2 Styling sources

- **App theme:** `AppTheme.dark(accent:)` in `lib/theme/app_theme.dart` builds the dark Material 3 theme, `ColorScheme`, text theme, and component themes. `MyApp` in `lib/main.dart` supplies the user accent from `settingsProvider.accentColorValue`.
- **Tokens:** `AppThemeExtension.dark` (`lib/theme/app_theme_extension.dart`), `AppSurfaces` (`lib/theme/app_surfaces.dart`), `AppPalette` (`lib/theme/app_palette.dart`), `AppSpacing`/`AppRadii` (`app_theme_extension.dart`), `AppTypography` (`lib/theme/app_typography.dart`), `AppIcons` (`lib/theme/app_icons.dart`), `AppMotion` (`lib/theme/app_motion.dart`), `AppBreakpoints` (`lib/theme/app_breakpoints.dart`).
- **Bundled fonts:** `pubspec.yaml` declares `Inter` and `JetBrainsMono` from `assets/fonts/Inter-Variable.ttf` and `assets/fonts/JetBrainsMono-Variable.ttf`.
- **Shared components used by the player:** `CustomTitleBar`, `GlassSurface`, `PlayPauseButton`, `AnimatedPlayPauseIcon`, `AnimatedStateIcon`, `AnimeArtwork`.
- **Player-specific overrides:** `PlayerScreen` wraps the whole player in `Theme(data: _neutralTheme)` where `_neutralTheme = AppTheme.dark(accent: Colors.white)`. The same white-accent theme is re-applied inside desktop/mobile track dialogs and mobile bottom sheets.

### 1.3 Most visible issues

| # | Issue and exact current code | Visible effect / evidence |
|---|---|---|
| 1 | **Error/loading state competes with live controls.** `PlayerScreen.build` stack places `PlayerStatusOverlay` before `PlayerOverlay`; `PlayerOverlay.build` has no `isLoading`/`errorCode` guard. | Confirmed in a real `PlayerScreen` render at 1280×720 with `errorCode: 'load'`: the top title bar, `Skip opening`, `00:00 / 00:00` timeline, play, next, mute, speed chip, and utility icons all remained drawn above the error. `PlayerStatusOverlay.onBack` is unused while loading. |
| 2 | **White-accent theme removes app selection identity.** `PlayerScreen._neutralTheme` and the `Theme` wrappers in `PlayerProgressBar._TransportControls._openTrackSelector`, `MobilePlayerOverlay._tracks`, and `MobilePlayerOverlay._settings`. | Selected tracks, notes, active speed, focus/hover states, and dialog confirmation buttons lose the user accent. Current tests explicitly assert selected track text stays white under an app theme. In the 1280×720 render the active speed chip is neutral grey. |
| 3 | **Title and episode are one flattened string.** `PlayerOverlay.build` builds `displayTitle = '${anime.title} · ${playerEpisodeNumber(epIndex)}'`; both desktop `Text` and `MobilePlayerOverlay` render it as one ellipsized line with inline sizes (16/w500 desktop, 15–20/w600 mobile). | At 840×560 the capture ellipsized before the episode; at 320×640 the episode disappears entirely. There is no poster, no separate episode context, and no fallback distinction from filename. |
| 4 | **Mixed icon families.** `MobilePlayerOverlay` uses Material `Icons.keyboard_arrow_down`, `Icons.closed_caption_outlined`, `Icons.settings_outlined`, `Icons.skip_previous`, `Icons.skip_next`, `Icons.audiotrack_outlined`, `Icons.speed`, `Icons.playlist_play`, `Icons.check`; `AppIcons.transportPlay`/`transportPause` are Material rounded icons while the rest of `AppIcons` is Iconsax. | Adjacent icons have visibly different stroke weights and silhouettes, especially in the mobile top row and transport cluster. The player looks like a Material assembly rather than one product. |
| 5 | **Hardcoded colors and too many translucent layers.** `MobilePlayerOverlay` hardcodes `Color(0xB3000000)`/`Color(0x40000000)` gradient stops, `Colors.black38` time chip with radius 20, and white 14/w500 text; `PlayPauseButton` hardcodes `Colors.black54`, `Color(0xCC383838)`, white borders; `PlaybackTimeline` hardcodes white/`Colors.white30`. `AppSurfaces.maxGlassLayers` is 2. | Mobile simultaneously shows four separate translucent control surfaces plus a full-screen gradient; the time pill, skip text, and three circular transport buttons read as unrelated overlays. `MobilePlayerOverlay` never reads `reduceTransparency`. |
| 6 | **Skip intervals look like played progress.** `PlaybackTimeline.build` sets active track white and passes `AppPalette.skipMarker` (`Color(0xCCFFFFFF)`) to `SkipIntervalTrackShape.paint`; the shape cuts the track into gaps and paints skip segments inline in that near-white color. | In the 844×390 and 1280×720 captures the future ending interval near 88% reads as a white progress segment, while the played section looks broken into pieces. On desktop, inactive `#565C60`, skip `#CCFFFFFF`, and active white are only weakly distinct. |
| 7 | **Flat control hierarchy and Material defaults.** `_TransportControls.build` is a row of default `IconButton`s with a bare 32px play glyph, `Slider`, and `PopupMenuButton`; `PlayerOverlay` wraps everything in one full-width `GlassSurface`. Mobile uses three floating circular buttons, a plain `TextButton` skip, and a pill time label. | The primary action has no more visual weight than mute, subtitles, PiP, or fullscreen on desktop; on mobile the 80px play bubble is only slightly more prominent than the 56px neighbours and carries a generic Material outline. |
| 8 | **Ad hoc typography.** Inline styles replace `AppTypography` across `PlayerOverlay` (title, skip), `MobilePlayerOverlay` (title, time), `PlayerProgressBar` (speed chip, menu items), `PlayerSidebar` (Menu 18/bold, filename 11, note timestamps 13/bold), `SeekRippleOverlay` (16/bold), and `_buildNextEpisodeScreen` (24/bold title, 48/bold countdown). | The player does not share the editorial hierarchy of Library/Details; bold text is used at many unrelated sizes. Only `PlayerTimeLabel` uses `AppTypography.mono`. |
| 9 | **Next-episode state is a stock Material modal.** `_PlayerScreenState._buildNextEpisodeScreen` uses a plain scrim, centered 24/bold prompt, 120×120 white `CircularProgressIndicator(strokeWidth: 8)`, 48/bold number, and hardcoded white/black `ElevatedButton` plus `OutlinedButton`. | Confirmed in the 1280×720 capture: it reads as a generic countdown dialog, shows no next-episode context or artwork, and is visually disconnected from playback. |
| 10 | **Status and secondary surfaces are default Material.** `PlayerStatusOverlay.build` is an unadorned centered column with `CircularProgressIndicator`, 48px icon, `titleLarge`, and stock buttons. `TrackSelectorDialog` and `PlayerSidebar` use default `ListTile`/`TabBar` structure with local overrides. | Loading/error states have no product identity; dialogs and the sidebar do not follow the same selection, type, and row treatment as the rest of Hialyth. |

**Secondary observations:** `SeekRippleOverlay` uses three rotated `AppIcons.play` glyphs, `elasticOut`, and a 16/bold label — visually out of family, though not captured in a rendered screenshot. `PipOverlay` uses a separate glass-circle play button and pill bar that would otherwise diverge from the redesigned primary button.

### 1.4 Reference and typography findings

- **Reference:** unavailable. The prompt mentions an attached Midjourney concept, but no image arrived in this session and none is tracked or stored in the repository. This specification does not invent a reference composition; it derives the target from Hialyth’s existing design system, showcase posters, and rendered player. If a concept is supplied later, compare its artwork treatment and color use against the constraints in §2.2 before changing the direction.
- **What the player actually displays:** there are no music “track” and “artist” fields. The equivalents are the series title (`Anime.title`), localized episode label (`playerEpisodeNumber`), and episode filename. Long series titles, long filenames, and Cyrillic metadata are the cases to design for.
- **Font coverage check:** `Inter-Variable.ttf` covers Latin and Russian Cyrillic plus most extended Cyrillic (checked against a Cyrillic sample; missing Armenian `և` and Abkhaz `ԥ`). `JetBrainsMono-Variable.ttf` covers Latin and basic Cyrillic but lacks several extended Cyrillic characters (`ҩ`, `ә`, `җ`, `ң`, `ҷ`, `ҳ`, etc.). Both expose variable `wght` axes. Keep JetBrains Mono for timecodes/numbers/technical readouts only; never use it for localized prose or metadata. The current fallback order in `AppTypography` puts `JetBrainsMono` before `Roboto`, so any Inter gap falls back to monospace before the system face. The shipped app has only English ARB strings, but library metadata can contain Cyrillic.

---

## 2. Redesign specification

### 2.1 Direction: “Screening Room”

Replace the generic “dark video player with Material controls” with an **editorial screening console**:

1. **Video is uninterrupted; controls are one deliberate instrument.** A single neutral console dock holds timeline and transport. It is constrained, inset, and centered instead of stretching edge to edge.
2. **The series has a visible identity while controls are shown.** A small 2:3 poster tile, an accent episode overline, and the series title form a compact editorial block — top-left under the window bar on desktop, in the top row on mobile. Missing artwork falls back through the existing `AnimeArtwork` initial tile.
3. **One unmistakable primary action.** Play/pause is a solid ivory disc with a near-black glyph at every size. Hover/focus/press tint it toward the user accent and scale it subtly. Secondary actions are quiet rounded-square tiles.
4. **Neutral chrome, colored state.** Dock, gradients, panels, body icons, and text stay neutral. The user accent (`Theme.of(context).colorScheme.primary`, default Iris `#8B7CF6`) is used only for playback state and selection: played timeline, thumb, focus rings, active speed, selected rows, current episode marker, loading spinner, and up-next progress.
5. **Skip cues have their own visual grammar.** The main timeline remains continuous; OP/ED intervals are drawn as a separate 3px cue rail below the track, with end margins, in cue gold `#E7C27A`. They never read as buffered/played progress and do not rely on color alone.
6. **Calm state surfaces.** Loading/error appear alone, without the live controls behind them. Up-next becomes a compact programme card with poster, horizontal countdown bar, and real episode context. Seek ripple is restrained.
7. **One icon family.** Iconsax throughout, addressed only through `AppIcons`.

**Glass budget:** at most two `GlassSurface` layers are visible over video at once: the dock and the floating skip button (PiP uses one bar; the primary disc is solid, not glass). Opening `PlayerSidebar` is a third layer, so the existing rule passes `reduceTransparency: reduceTransparency || sidebarOpen` to dock and skip; mobile now follows that rule too. No `BackdropFilter` is introduced.

### 2.2 Tokens

Add a player-owned token file rather than changing shared theme values:

**New file `lib/theme/player_tokens.dart` — `abstract final class PlayerTokens`**

| Token | Value | Use |
|---|---|---|
| `ivory` | `AppSurfaces.contentPrimary` (`#F1F2F2`) | Primary disc rest fill; timeline thumb |
| `ink` | `AppSurfaces.base` (`#000000`) | Glyph on ivory disc; focus keyline |
| `cue` | `Color(0xFFE7C27A)` | OP/ED cue rail and its caps only; never status |
| `panel` | `AppSurfaces.overlay` (`#E10A0B0D`) | Up-next card; opaque dock fallback via `GlassSurface` |
| `trackInactive` | `Color(0x47FFFFFF)` (28% white) | Unplayed timeline and volume track |
| `hairline` | `Color(0x24FFFFFF)` (14% white) | Borders, card hairlines, drag handle |
| `controlFill` | `Color(0x1FFFFFFF)` (12% white) | Hover/focus tile fill |
| `controlFillStrong` | `Color(0x33FFFFFF)` (20% white) | Pressed tile fill |
| `disabledContent` | `Color(0x61F1F2F2)` (38% white) | Disabled secondary controls |
| `dockMaxWidth` | `1120` | Desktop console max width |
| `timelineDesktopHeight` / `timelineMobileHeight` | `32` / `48` | Timeline hit/paint heights |
| `controlDesktopSize` / `controlTouchSize` | `44` / `48` | Secondary control hit targets |
| `primaryDesktopSize` / `primaryMobileSize` / `primaryPipSize` | `48` / `80` / `56` | `PlayPauseButton` outer targets; visible disc is `size - 8` |
| `artworkDesktop` / `artworkMobile` | `Size(40, 60)` / `Size(28, 42)` | Identity poster tiles |
| `focusRingWidth` | `2` | Focus ring width |
| `skipRailGap` / `skipRailHeight` / `skipRailInset` | `4` / `3` / `4` | Cue rail geometry |

- Leave `AppPalette.skipMarker` untouched for compatibility; the player stops using it in favor of `PlayerTokens.cue`.
- Do not add these values to `AppThemeExtension` or change `AppTheme.dark`, `AppSurfaces`, `AppPalette`, `AppTypography`, or `GlassSurface` defaults. Add `test/player_tokens_test.dart` for values and contrast checks.
- Gradients use existing `AppThemeExtension.scrim(alpha)`; no new raw color literals in player widgets.

### 2.3 Typography hierarchy

Use existing named `AppTypography` roles only. Inside player buttons, use `AppTypography.title` so button text is 16/24 w600 rather than the theme’s 12px `label` role.

| Role | Token | Color | Application |
|---|---|---|---|
| Series title, desktop | `AppTypography.titleLarge` (Inter 20/28 w600, +0.15) | `textPrimary` | Identity plate, max 2 lines, ellipsis |
| Series title, mobile | `AppTypography.title` (Inter 16/24 w600) | `textPrimary` | Top row, max 1 line, ellipsis |
| Episode / context overline | `AppTypography.label` (Inter 12/16 w600, +0.5) | resolved accent | Localized episode label, max 1 line, no uppercase transform, ellipsis |
| Primary action / skip / card button labels | `AppTypography.title` (Inter 16/24 w600) | `textPrimary`, `onPrimary`, or `ink` | Skip, Watch now, Cancel, Back, Try again |
| Panel, dialog, sidebar titles | `AppTypography.titleLarge` (Inter 20/28 w600) | `textPrimary` | “Menu”, up-next prompt, error title, loading |
| Body / descriptions / fallback filename | `AppTypography.body` (Inter 14/20 w400), `AppTypography.bodySmall` (13/18) | `textPrimary` / `textSecondary` / `textMuted` | Error body, notes, secondary metadata |
| Timecode, speed, list filenames, note timestamps | `AppTypography.mono` (JetBrains Mono 13/20 w500), `AppTypography.monoSmall` (12/18 w500) | `textPrimary` / `textSecondary` / accent for timestamps | Tabular digits only; never localized prose |
| Countdown value | `AppTypography.display` (Inter 32/40 w700) with `FontFeature.tabularFigures()` | `textPrimary` | `${secondsLeft}s` |

- Keep Cyrillic series/file names in Inter. Do not add a new font; Inter covers the target metadata. Avoid `toUpperCase()` on localized overlines.
- Long metadata rule: the episode label lives on its own line and is rendered before the title; title truncation must never remove episode context.
- Mobile compact identity is exactly two lines (`16 + 24 = 40px`), fitting the 42px poster and 48px action targets at text scale 1.0.

### 2.4 Target layout and component behavior

#### Shared bottom console

- **`PlayerDock`** (new): full-width padding with `horizontalInset` 16 desktop / 0 inside mobile’s already-inset padding; `bottomInset` 16 desktop / 0 mobile; centers a `ConstrainedBox(maxWidth: PlayerTokens.dockMaxWidth)`; the child is one `GlassSurface(reduceTransparency: ..., borderRadius: BorderRadius.circular(AppRadii.xl))`; inner padding `EdgeInsets.symmetric(horizontal: 12, vertical: 8)`.
- **Desktop `PlayerProgressBar`:**
  - Timeline row: 32px high, then 4px gap.
  - Control row: minimum 44px high; `PlayPauseButton(size: 48, iconSize: 24)`; `PlayerControlButton` next episode (44); 4px gap; mute `PlayerControlButton` (44) with the existing animated volume icon; volume slider only at width ≥900 (`SizedBox(width: 92, height: 44)`, track 2, thumb radius 5, active accent, inactive `trackInactive`, thumb `ivory`); 12px gap; `PlayerTimeLabel`; `Spacer`; speed chip; subtitles, PiP, playlist, fullscreen tiles (44 each, tooltips unchanged).
  - Speed chip: `PopupMenuButton<double>` with `borderRadius: BorderRadius.circular(AppRadii.md)`; child is a 48px-high hit area containing a 32px-high rounded-8 chip. Label uses `formatPlayerSpeed`: `0.5×`, `0.75×`, `1×`, `1.25×`, `1.5×`, `2×` in `AppTypography.monoSmall`. Rest: `controlFill` with hairline border; non-1.0: `accent @ 16%` fill, `accent @ 60%` border, accent text. Menu inherits `AppTheme.popupMenuTheme` and uses `AppIcons.checkCircle`/`AppIcons.circleOutline` and accent selection.
  - Playlist tile passes `selected: sidebarOpen`; selected tiles use `accent @ 16%` fill, accent icon, and an accent border.
- **`PlayPauseButton`:**
  - Outer hit size unchanged (`MobilePlayerOverlay` keeps 80; tests keep measuring 80); disc is inset 4px on every side (visible 72 mobile, 40 desktop, 48 PiP), circle, fill `Color.lerp(ivory, accent, 0.28 * feedback)` with no border. Feedback remains 0 at rest, 0.35 on hover/focus, 1 while held; release timer (`AppMotion.pressHold`) unchanged. Scale is `1 - 0.05 * feedback` unless reduced motion. Remove the old white outline.
  - Focus: draw a 4px ring zone outside the disc: 2px accent ring on the outer edge and a 2px `ink` outer keyline, 1px gap to the disc; visible on ivory or bright video. Use semantic focus state plus tooltip.
  - `AppIcons.transportPlay`/`transportPause` become `Iconsax.play`/`Iconsax.pause`; crossfade behavior in `AnimatedPlayPauseIcon` unchanged.
- **`PlayerControlButton`** (new, in `player_controls.dart`):
  - 44×44 desktop / 48×48 touch, rounded rectangle `AppRadii.md`, icon 24 (28 for transport prev/next), transparent at rest.
  - Hover/focus: `controlFill`; pressed: `controlFillStrong`; selected: `accent @ 16%` fill, accent icon, 1px `accent @ 45%` border; focus: 2px accent border; disabled: `disabledContent`, no fill, no hover. No splash. `icon` is a `Widget` so existing animated icons can be passed.
  - Used for every secondary icon action on video instead of raw `IconButton`.
- **`PlayerSkipButton`** (new, in `player_controls.dart`):
  - `GlassSurface(reduceTransparency: ..., borderRadius: pill)` wrapping `TextButton.icon` with `AppIcons.skipForward` 20 and label `AppTypography.title`; minimum height 48; horizontal padding 16; foreground `textPrimary`; `StadiumBorder`; same label/seek logic. Accepts `reduceTransparency`. Key is placed on this widget so existing `ValueKey('desktop-player-skip')` lookups and hidden pass-through tests keep working.

#### Timeline and skip rail

- **`PlaybackTimeline`:**
  - Resolve `accent = Theme.of(context).colorScheme.primary`.
  - Height: 32 desktop, 48 mobile. Track height: 2 at rest desktop, 4 on hover/focus/drag or always on mobile.
  - Colors: active `accent`, inactive `trackInactive`, thumb `ivory`, skip rail `PlayerTokens.cue`.
  - Thumb radius: desktop 0 at rest, 6 on hover/focus/drag; mobile 5 at rest, 7 while dragging. Add a private `FocusNode _sliderFocus`; Slider uses it and `_focused` triggers the same active state, thumb visibility, and `RoundSliderOverlayShape(overlayRadius: 12)` with `accent @ 20%`.
  - Keep all position smoothing, drag/cancel, `_pendingSeek`, disabled duration, and pointer-cancel logic unchanged.
- **`SkipIntervalTrackShape.paint`:**
  - Draw one continuous rounded inactive track over the full width, then the active rounded track from left edge to clamp(thumb, left, right).
  - Separately, for each sorted interval with known valid times, draw a 3px rounded rail at `Rect.fromLTRB(startX + 4, trackRect.bottom + 4, endX - 4, trackRect.bottom + 7)`, skipping intervals narrower than 4px after inset. Color `sliderTheme`-provided skip color (`PlayerTokens.cue`). No cutting gaps in the main track.
  - This keeps skip markers spatially and chromatically separate from progress even when the user accent is amber.

#### Desktop overlay (`PlayerOverlay.build`)

- **Top zone**
  - `PlayerControlFade` wraps a gradient container with `padding: EdgeInsets.only(bottom: 64)`, gradient top→bottom `[tokens.scrim(0.86), tokens.scrim(0.58), tokens.scrim(0)]`, stops `[0, 0.72, 1]`.
  - Inside: `CustomTitleBar(backgroundColor: Colors.transparent, title: const SizedBox.shrink(), leading: Row[PlayerControlButton(icon: AppIcons.back, size: 40, iconSize: 22, tooltip: playerBack), gap])`. Window drag/window-control behavior stays in `CustomTitleBar`; remove the one-off `Tooltip` decoration in `PlayerOverlay`.
  - Below the 40px bar: `Padding(left: 24, top: 8)`, `ConstrainedBox(maxWidth: 560)`, `PlayerIdentity(info, compact: false)` (poster 40×60 radius 8, 12px gap, accent overline, titleLarge 2-line title). Identity can grow with text scale because the bar is not in a fixed-height container.
- **Bottom zone**
  - `PlayerControlFade` wraps a gradient container with top padding 64, bottom→top gradient `[tokens.scrim(0.92), tokens.scrim(0.64), tokens.scrim(0)]`, stops `[0, 0.55, 1]`, then `SafeArea(top: false)`.
  - Column, bottom-aligned: optional skip row aligned to the dock’s right content edge, 12px gap, `PlayerDock(reduceTransparency: reduceTransparency || sidebarOpen, child: PlayerProgressBar())`. The skip row’s `AnimatedSwitcher` keeps the existing fade and only takes height when `activeSkip != null`; the dedicated `Positioned(bottom: 120, right: 48)` is removed.
- **Identity model**
  - Resolve `PlayerMediaInfo`: `title = anime?.title ?? fileName`; `episodeLabel = epIndex > 0 ? l10n.playerEpisodeNumber(epIndex) : null`; `artwork = anime?.coverUrl`. Do not append episode text into the title string.

#### Mobile overlay (`MobilePlayerOverlay`)

- Extend constructor additively: `title` stays required; add optional `episodeLabel`, `artwork`. Existing `const MobilePlayerOverlay(title: ...)` calls remain valid. `PlayerOverlay` passes the resolved `PlayerMediaInfo` pieces.
- Watch `reduceTransparency` and `sidebarOpen` from providers in addition to existing state.
- Keep `PlayerControlFade` at 140ms and the full-screen `IgnorePointer` gradient, now using `[tokens.scrim(0.78), tokens.scrim(0.14), tokens.scrim(0.14), tokens.scrim(0.84)]`, stops `[0, 0.28, 0.62, 1]`.
- `SafeArea` → `Padding(fromLTRB(wide ? 28 : 8, 8, wide ? 28 : 8, 8))` → `Stack`:
  - **Top row:** `PlayerControlButton(key: 'mobile-player-back', icon: AppIcons.collapse, size 48)`; 8px gap; `Expanded(PlayerIdentity(info, compact: true, showArtwork: width >= 360 && textScaler.scale(14) <= 18))`; subtitles and settings tiles (48, keys `mobile-player-subtitles`, `mobile-player-settings`, icons `AppIcons.subtitles`, `AppIcons.settings`). Row uses `CrossAxisAlignment.start`; no fixed height. Top row grows with text scale.
  - **Center transport (only when `ready`):** keep `Center` so the play center remains `(height + topInset - bottomInset) / 2`. Row: 48px previous slot (`PlayerControlButton(key: 'mobile-player-previous', icon: AppIcons.previous, iconSize: 28)` when previous exists), 32px gap compact / 40px wide, `PlayPauseButton(key: 'mobile-player-play', size: 80, iconSize: 38)`, 32/40px gap, 48px next slot (`AppIcons.next`). Slots stay present when unavailable so the play disc remains centered.
  - **Bottom:** `Align(bottomCenter)` → `Column(mainAxisSize.min)`: optional skip row (`AnimatedSwitcher` wrapping `PlayerSkipButton(key: 'mobile-player-skip', ...)`, right-aligned, reduced transparency honored), 8px gap, `PlayerDock(reduceTransparency: reduceTransparency || sidebarOpen, horizontalInset: 0, bottomInset: 0, child: Column(mainAxisSize.min, crossAxisAlignment.start, children: [PlayerTimeLabel(style: AppTypography.monoSmall.copyWith(color: texts.textPrimary)), SizedBox(height: 2), PlayerProgressBar(timelineOnly: true, mobileStyle: true)]))`.
- Remove `_TransportButton`; use `PlayerControlButton`. Remove the black38 time chip, raw gradient constants, and `IconButtonTheme` white override.
- `_tracks`: open `TrackSelectorDialog(initialIndex: index)` directly; remove the `Theme(AppTheme.dark(accent: Colors.white))` wrapper.
- `_settings` and speed sheet: `showModalBottomSheet` uses the app `bottomSheetTheme`, `showDragHandle: true`, no `backgroundColor`/`Theme` override. Icons: `AppIcons.audio`, `AppIcons.speed`, `AppIcons.playlist`; trailing speed in `AppTypography.monoSmall` using `formatPlayerSpeed`; selected check `AppIcons.check` in accent.

#### Status and up-next states

- **`PlayerStatusOverlay`:**
  - Root `ColoredBox(color: tokens.scrim(0.86))`; `SafeArea` with `Stack`.
  - While loading, top-left `PlayerControlButton(key: 'player-status-back', icon: mobile ? AppIcons.collapse : AppIcons.back, size 48, onPressed: onBack)`; error keeps its Back button.
  - Center column maxWidth 400, padding 24: loading shows `SizedBox.square(dimension: 32)` `CircularProgressIndicator(strokeWidth: 2.5, color: accent)` (or static `AppIcons.movie` 36 when reduced motion) + 16 gap + `AppTypography.titleLarge` “Loading...”. Error shows `AppIcons.imageBroken` 40 `textSecondary` + 16 gap + `AppTypography.titleLarge` error title + 8 gap + `AppTypography.body` `textMuted` body + 24 gap + `Wrap` of existing Back (`OutlinedButton`, min 96×48, `textPrimary`, `borderStrong`, label `AppTypography.title`) and Try again (`FilledButton`, min 96×48, label `AppTypography.title`; fill comes from theme accent). Keep exact existing localized strings and button labels.
- **`PlayerUpNextPanel`** (new, `lib/presentation/player/widgets/player_up_next_panel.dart`; `ConsumerWidget`):
  - `PlayerScreen._buildNextEpisodeScreen` replaced by `const PlayerUpNextPanel()`; root keeps `key: ValueKey('NextEpisodeScreen')`.
  - Watches `playerProvider` for `animeId`, `videoPath`, `playlist`; reads `animeDetailsProvider(animeId).valueOrNull` for poster/title. Computes `nextIndex = playlist.indexOf(videoPath) + 2`; label via `l10n.playerEpisodeNumber(nextIndex)` when valid.
  - Root `ColoredBox(color: tokens.scrim(0.72))`; `Center` → `SingleChildScrollView(padding: EdgeInsets.all(24))` → `ConstrainedBox(maxWidth: 420)` → opaque card (`PlayerTokens.panel`, radius `AppRadii.xxl`, 1px `PlayerTokens.hairline` border, padding 24, no shadow/blur).
  - Content: 48×72 `AnimeArtwork` (radius 8, cacheWidth 160) when anime data exists, 12px gap, `Expanded` column: prompt in `AppTypography.titleLarge`; 4px gap; episode label in `AppTypography.label` accent; 16px gap; countdown `'${secondsLeft}s'` in `AppTypography.display` tabular, wrapped in `Semantics(liveRegion: true, label: l10n.playerNextEpisodeIn(secondsLeft))` with `ExcludeSemantics` on the visible text; 10px gap; 4px `LinearProgressIndicator(value: value, minHeight: 4, color: accent, backgroundColor: PlayerTokens.trackInactive)` clipped to pill. Then 24px gap and right-aligned `Wrap` with Cancel (`OutlinedButton`, min 96×48, `borderStrong`, `textPrimary`, `AppTypography.title`) and Watch now (`FilledButton`, min 96×48, theme accent fill/onPrimary, `AppTypography.title`).
  - Keep existing `TweenAnimationBuilder<double>(1→0, 5s, linear)` timing and the provider’s 5-second auto-next/cancel logic unchanged. The countdown bar/number are functional, so they still run under reduced motion; only the panel transition uses `AppMotion.resolveDuration`.
- **`SeekRippleOverlay`:**
  - Replace white 25% 35%-width panel with a 28%-width edge curtain, inner corner radius `AppRadii.xxl` (not 1000), fill white at low animated opacity plus a 2px accent edge bar. Replace three rotated `AppIcons.play` with two `AppIcons.skipForward` 26 staggered with existing timing; label uses `AppTypography.mono` 13/20 w500 (`+10 sec`), text pulse `.92→1.0` with `AppMotion.enter` (remove `elasticOut`). Keep existing 600ms ripple and 600ms hide timer; `PlayerScreen` still skips building it under reduced motion.
- **`PipOverlay`:**
  - Keep drag/double-tap/toggle logic. Replace glass-circle play button with `PlayPauseButton` keyed none, `size: 56, iconSize: 28` (disc 48, ring zone 4). Bottom bar stays one `GlassSurface(reduceTransparency: ..., borderRadius: pill, padding: horizontal 2)` containing `PlayerControlButton` size 40 (volume, return), icon 20. Root scrim remains `tokens.scrim(0.54)`. No overflow at 320×180.

#### Sidebar, track dialog, notes

- **`PlayerSidebar`:**
  - Width uses `AppBreakpoints.playerSidebarWidth` (360; full width below 360). Keep offscreen `ExcludeFocus`/`ExcludeSemantics`/`IgnorePointer` and slide.
  - GlassSurface stays full-height, radius zero; left border `PlayerTokens.hairline`. Header “Menu” in `AppTypography.titleLarge`, close `PlayerControlButton(size: 48, icon: AppIcons.close)`.
  - Tab bar: selected accent, unselected `textSecondary`, `indicatorColor` accent, `labelStyle`/`unselectedLabelStyle` `AppTypography.label`, divider `borderSubtle`, tab icons unchanged. (Accent now reaches the sidebar because the player is no longer wrapped in white-accent theme.)
  - Episode rows: episode title `AppTypography.title` (accent + w600 when current, otherwise `textPrimary` w500/w400), filename `AppTypography.monoSmall` `textSecondary` max 1 line; current row gets `primaryContainer` fill plus a 3px left accent rail; leading `AppIcons.playCircle` accent, `AppIcons.checkCircleOutline` success for watched, `AppIcons.circleOutline` `textSecondary`; min height 48. Existing tap behavior unchanged.
  - Notes tab: use theme `InputDecoration` defaults (filled container, radius 12, focused accent border) with `AppTypography.body`; add action as `PlayerControlButton(icon: AppIcons.add, selected: true, size: 48)`. Empty state uses `AppIcons.editNote` 40 `textMuted` + `AppTypography.body` `textSecondary`. Note timestamp chip uses `AppTypography.monoSmall` accent, `primaryContainer` fill, accent 45% border, radius `AppRadii.sm`, wrapped in a 48px-high tap area; note text `AppTypography.body`; delete action standard icon as today.
- **`TrackSelectorDialog`:**
  - Remove explicit `Dialog` background/shape overrides so `AppTheme.dialogTheme` applies (containerHigh, radius `AppRadii.xxl`, elevation 8). Keep width 400 and height clamp (`max(120, min(500, viewHeight - safeVertical - 48))`).
  - Tabs use `TabBarTheme` with icon + label; selected row `primaryContainer` fill, accent 40% border, accent title `AppTypography.title` w600; unselected `textPrimary` w400; rows minimum 48px; trailing check accent. `showDialog` callers no longer override the theme, so selected rows and checks take the app accent.

### 2.5 Change map

#### Foundations and shared primitives

| ID | File | Existing symbol / new symbol | Change | Acceptance check |
|---|---|---|---|---|
| F1 | `lib/theme/player_tokens.dart` (new) | `PlayerTokens` | Add the player-only values in §2.2. | `test/player_tokens_test.dart`: values exact; no raw color literals added outside this token file in player widgets. |
| F2 | `lib/theme/app_icons.dart` | `AppIcons.transportPlay`, `transportPause`; add `previous`, `collapse`, `speed` | Map transport icons to `Iconsax.play`/`Iconsax.pause`; add `Iconsax.previous`, `Iconsax.arrow_down_1_copy`, `Iconsax.speedometer_copy`. Keep existing aliases. | `flutter analyze`; no `Icons.`/`Iconsax.` references in `lib/presentation/player/`; `animated_play_pause_icon_test.dart` still passes. |
| F3 | `lib/presentation/player/player_screen.dart`; `.../widgets/player_progress_bar.dart`; `.../widgets/mobile_player_overlay.dart` | `_PlayerScreenState._neutralTheme`; `Theme(data: ...)` wrappers around player; `_TransportControls._openTrackSelector`; `MobilePlayerOverlay._tracks`, `_settings` | Remove the white-accent overrides from screen, dialogs, and sheets. Player widgets resolve accent from the app theme; neutral surfaces come from `PlayerTokens`/`GlassSurface`. | Widget test with `AppTheme.dark(accent: Colors.green)`: selected track, notes timestamp, speed selection, focus ring, and Watch now button resolve green; dock/surfaces remain neutral. |
| F4 | `lib/presentation/player/player_screen.dart` | `_PlayerScreenState.build` Stack; remove `_buildNextEpisodeScreen` | Compute `statusVisible = isLoading || errorCode != null`; build `PlayerOverlay` only when not status-visible; place `PlayerStatusOverlay` after overlay/ripple/PiP and before next-episode; return `const PlayerUpNextPanel()` for completion. | Real screen test at 1280×720 with `errorCode:'load'`: no `Skip opening`, no `00:00 / 00:00`, no transport; status Back/Try again 48px. Loading test: top-left back 48px; Retry/Cancel/auto-next tests unchanged. |
| F5 | `lib/presentation/player/widgets/player_identity.dart` (new) | `PlayerMediaInfo`, `PlayerIdentity` | Add `PlayerMediaInfo.resolve(...)` and the identity widget using `AnimeArtwork`; desktop poster 40×60 radius 8, compact 28×42 radius 6, overline `label` accent, title `titleLarge`/`title`, max 2/1 lines. | Tests: 100+ char Latin+Cyrillic title shows full episode overline and ellipsized title at 320 and 840; `coverUrl == null` renders fallback initial at exact poster size; 320 compact hides poster, 390 shows it. |
| F6 | `lib/presentation/player/widgets/player_controls.dart` (new) | `PlayerControlButton`, `PlayerSkipButton`, `formatPlayerSpeed` | Add rounded-square secondary tiles, glass skip pill, speed label helper per §2.4. | Size tests: 44 desktop, 48 touch; disabled next at 38% white and not tappable; hover/focus/selected/pressed fills and 2px accent focus border; skip key lookup/tap and hidden pass-through preserved; labels `1×`, `1.25×`. |
| F7 | `lib/presentation/player/widgets/player_dock.dart` (new) | `PlayerDock` | One centered glass console: max 1120, radius 16, padding 12×8, 16 desktop / 8 mobile insets, opaque fallback. | At 1280 dock width 1120 centered; at 840 width 808; at 1920 width 1120; no `BackdropFilter`; reduceTransparency uses `AppSurfaces.overlay`; sidebar open forces opaque dock/skip. |
| F8 | `lib/widgets/play_pause_button.dart` | `PlayPauseButton` | Replace dark bubble/border with inset ivory disc, accent tint feedback, 0.95 press scale, double focus ring; keep press timers/API. | `play_pause_button_test.dart` updated: rest ivory, press tinted/grey channel not equal, no border, scale .95 at press, back to 1 on release/cancel; keyboard Tab/Space shows ring; reduced motion scale 1, tint instant; size remains 80 default and 48/56/80 callers. |
| F9 | `lib/presentation/player/widgets/playback_timeline.dart` | `PlaybackTimeline`, `_PlaybackTimelineState.build` | Apply accent/track/thumb colors, 32/48 heights, focus node + overlay, radii per §2.4; leave state/cancel logic intact. | `playback_timeline_test.dart` updated: mobile height 48, desktop 32, active accent, inactive `trackInactive`, thumb `ivory`, radius 5 idle/7 drag mobile, focus shows thumb/overlay; existing seek/cancel/disabled-duration tests pass unchanged. |
| F10 | `lib/presentation/player/widgets/skip_interval_track_shape.dart` | `SkipIntervalTrackShape.paint` | Replace inline gap segments with continuous track + separate 3px cue rail below. | Golden with OP/ED intervals and amber accent: played line continuous, rail distinct below track, no gaps in progress; first/last interval clamp inside bounds. |

#### Screens, overlays and secondary surfaces

| ID | File | Existing symbol / new symbol | Change | Acceptance check |
|---|---|---|---|---|
| F11 | `lib/presentation/player/widgets/player_progress_bar.dart` | `_TransportControls.build`, `PopupMenuButton`, `PlayerTimeLabel`, `_PlayerTimeline` | Use `PlayPauseButton(48)`, `PlayerControlButton`s, `formatPlayerSpeed` chip, theme popup menu, accent volume slider, 92×44 slider, labels per §2.4; keep StreamBuilder and seek callbacks unchanged. | 1280 and 840 render rows fit; volume slider only ≥900; disabled next state; speed menu keys open/select; time label JetBrainsMono tabular; timeline still updates locally while visible. |
| F12 | `lib/presentation/player/widgets/player_overlay.dart` | `PlayerOverlay.build` | Replace combined title with `PlayerIdentity`/`PlayerMediaInfo`; transparent `CustomTitleBar` with `PlayerControlButton` back and empty title; top/bottom gradients per §2.4; `PlayerDock`; skip row inside bottom column; keep activeSkip logic, keys, `PlayerControlFade`. | 1280×720, 840×560, 1920×1080 goldens; long title shows separate episode; `desktop-player-skip` still found and hidden controls pass taps through; window controls/drag unchanged. |
| F13 | `lib/presentation/player/widgets/mobile_player_overlay.dart` | `MobilePlayerOverlay`, `_tracks`, `_settings`; remove `_TransportButton` | Add optional `episodeLabel`/`artwork`; rebuild top row, centered transport, one dock, skip above dock; use Iconsax aliases; remove neutral overrides; use app bottom sheets with drag handle, `minTileHeight`/48px rows, mono speed values; honor `reduceTransparency` and sidebar. | 320×640, 390×844, 800×360, 844×390: keys sizes ≥48 (play 80), play center matches safe-area center, no overflow at textScale 1.2/2.0, poster hidden at 320 and shown at ≥360, skip does not overlap dock, sheets use accent check. |
| F14 | `lib/presentation/player/widgets/player_status_overlay.dart` | `PlayerStatusOverlay.build` | Restyle per §2.4; add loading top-left Back; accent spinner; 48px Back/Try again; reduced-motion static icon; keep signatures and `OutlinedButton`/`FilledButton` labels. | `player_overlay_test.dart` 48px test passes; loading shows back spinner and no controls behind; error for `missing` vs `load` strings unchanged; reduced motion shows static icon. |
| F15 | `lib/presentation/player/widgets/player_up_next_panel.dart` (new); `lib/presentation/player/player_screen.dart` | `PlayerUpNextPanel`; remove `_buildNextEpisodeScreen` | Implement programme card, poster, episode label, countdown and bar, Cancel/Watch now per §2.4. | Existing auto-next provider test passes; widget test: countdown text and bar decrease over 5s, Cancel calls `cancelAutoPlay`, Watch now calls `playNext`, 320×640 and textScale 2.0 no overflow, missing artwork fallback, root `ValueKey('NextEpisodeScreen')` present. |
| F16 | `lib/presentation/player/widgets/player_sidebar.dart` | `PlayerSidebar.build`, `_buildEpisodeList`, `_EpisodeNoteTab` | Apply width constant, header/tab/row/notes styling, accent current rail, mono filenames/timestamps, 48px controls per §2.4; preserve callbacks and focus behavior. | 360 width and <360 width fit; closed sidebar excludes focus/semantics; Escape/Back behavior tests pass; current row accent rail + fill; add/delete note tests pass; timestamps mono accent. |
| F17 | `lib/presentation/player/widgets/track_selector_dialog.dart` | `TrackSelectorDialog.build`, `_buildTrackList` | Use dialog theme, accent selection, `AppTypography.title` rows, min 48px; keep tab/selection callbacks and height clamp. | Landscape 800×360 test passes; 320×640 no overflow; green accent test selected row/check green; empty track state `textMuted`. |
| F18 | `lib/presentation/player/widgets/seek_ripple_overlay.dart` | `SeekRippleOverlay`, `_buildSide`, `_buildIconSequence`, `_buildLabelLayer` | Replace rotated play glyphs/elastic text/large white curtain with two forward icons, mono label, restrained accent-edged curtain per §2.4. | +10/-10 double-tap overlay still shows/hides at 600ms; `AppMotion.isReduced` path not built; golden check at 1280×720; no overflow on 320 wide. |
| F19 | `lib/presentation/player/widgets/pip_overlay.dart` | `PipOverlay.build` | Use `PlayPauseButton(size: 56, iconSize: 28)` and 40px `PlayerControlButton`s in one bottom `GlassSurface`; keep drag/double-tap/togglePiP. | 400×225 and 320×180 no overflow; double tap exits PiP; volume mute works; one glass bar; reduced transparency fallback. |

#### Tests and documentation updates

| ID | File | Symbol | Change | Acceptance check |
|---|---|---|---|---|
| T1 | `test/play_pause_button_test.dart`, `test/goldens/transport_feedback.png` | Play/pause tests and golden | Update old `Colors.black54`/white-border/0.97 assertions to ivory disc, accent tint, no border, 0.95 scale; regenerate feedback golden with fonts loaded. | File passes; screenshot shows three distinct rest/held/released disc states. |
| T2 | `test/playback_timeline_test.dart` | Timeline widget tests | Update color/height/radius assertions; add desktop 32px and focus-overlay assertions. | All timeline tests pass including existing seek/cancel/duration cases. |
| T3 | `test/player_overlay_test.dart` | Overlay/dialog/status tests | Update selected-track assertion from `Colors.white` to resolved accent; add accent-propagation case; keep hidden pass-through and 48px target tests. | File passes; new error/loading ordering test in `test/player_redesign_test.dart` passes. |
| T4 | `test/mobile_layout_test.dart` | Mobile action fit tests | Keep keys/sizes and textScale 1.2; update expectations for new top row/dock; add poster-hide/show and skip/dock non-overlap checks. | 320×640 and 800×360 pass with no exceptions. |
| T5 | `test/player_redesign_test.dart` (new) | Identity, controls, dock, status, up-next, PiP tests | Add behavioural tests from F4–F19. | All listed checks pass in `flutter test --no-pub`. |
| T6 | `test/player_golden_test.dart` (new) + `test/goldens/player_*.png` | Player goldens | Capture with Inter/JetBrains/Iconsax loaded (pattern from `design_system_gallery_golden_test.dart`), deterministic frame, states/sizes in §2.8. | Goldens stable after two consecutive runs; baseline reviewed visually. |

### 2.6 Shared-code impact and ownership

- **Do not modify:** `AppTheme.dark`, `AppTypography`, `AppSurfaces`, `AppPalette` values, `GlassSurface`, `CustomTitleBar`, `AnimatedPlayPauseIcon` behavior, `PlayerControlFade` behavior, `AppMotion` values. This confines visual change to the player and protects Library, Details, Settings, and Manga screens.
- **`AppIcons.transportPlay`/`transportPause`** are shared through `AnimatedPlayPauseIcon`, but current usage is player primitives plus tests (`PlayPauseButton`, `PipOverlay`, `_TransportControls`, `mobile_layout_test`, `animated_play_pause_icon_test`). Updating them to Iconsax is therefore player-scoped in effect.
- **Removing white-accent overrides** is intentionally player-scoped: the overrides exist only in player files. Dialogs/sheets opened from the player inherit the root `MyApp` theme; no global dialog/bottom-sheet change is required.
- **`MobilePlayerOverlay`** gains only optional named fields, so existing call sites/tests compiling against `title` continue to work.
- **`PlayerScreen` ordering change** removes controls during loading/error but keeps the same notifier methods, shortcut actions, focus ownership, and escape/pop behavior; loading gets an explicit Back control to replace the lost overlay back icon.
- **Token ownership:** add `test/player_tokens_test.dart`; keep `test/app_palette_test.dart` and `test/glass_surface_test.dart` unchanged. Any future player role goes into `PlayerTokens`, not raw literals.

### 2.7 Implementation order

1. **Baseline and tokens.** Add `PlayerTokens` and `test/player_tokens_test.dart`; update `AppIcons` aliases. Run `flutter analyze` and existing tests to establish a clean baseline.
2. **Primitives.** Add `player_controls.dart`, `player_dock.dart`, `player_identity.dart`; restyle `PlayPauseButton`, `PlaybackTimeline`, `SkipIntervalTrackShape`. Update `play_pause_button_test.dart`, `playback_timeline_test.dart`, and the feedback golden.
3. **Desktop wiring.** Refactor `PlayerProgressBar`, `PlayerOverlay`, and `PlayerScreen`: remove neutral overrides; fix status/overlay ordering; wire identity, dock, skip, and loading back. Verify 1280×720 and 840×560 renders.
4. **Mobile wiring.** Refactor `MobilePlayerOverlay` and `_tracks`/`_settings`; remove `_TransportButton`; wire compact identity, centered transport, dock, skip, transparency, and sheets. Run 320×640, 800×360, 844×390 checks.
5. **State and secondary surfaces.** Add `PlayerUpNextPanel` and replace `_buildNextEpisodeScreen`; restyle `PlayerStatusOverlay`, `SeekRippleOverlay`, `PipOverlay`, `PlayerSidebar`, and `TrackSelectorDialog`.
6. **Acceptance and goldens.** Add `test/player_redesign_test.dart` and `test/player_golden_test.dart`; update `player_overlay_test.dart` and `mobile_layout_test.dart`; run `flutter analyze` and `flutter test --no-pub`.
7. **Device verification.** On Linux and Windows desktop: 1280×720, minimum 840×560, fullscreen 1920×1080, real bright/dark video frames, custom title bar drag/window controls, reduced transparency/motion, text scale. On Android: portrait 320/390 width and landscape 800/844 width, real cutouts/insets, immersive mode, PiP window minimum, real video playback. Record separate desktop and Android evidence.

### 2.8 Acceptance criteria

#### Layout and responsive checks

- [ ] **Desktop 1280×720, 840×560, 1920×1080:** identity plate sits below the 40px title bar (8px gap, left 24, max 560); poster 40×60; episode overline remains visible; title truncates at 2 lines. Console dock is centered, max 1120, bottom inset 16; no overflow; volume slider appears only at width ≥900.
- [ ] **Mobile 320×640, 390×844, 800×360, 844×390 with safe-area padding:** top row fits; poster hidden at 320 and shown at ≥360 when text scale ≤1.3; title is one line with ellipsis; episode overline always present when known; play disc is 80 and centered in the safe content area; previous/next slots are 48 and keep play centered; dock inset 8 compact / 28 wide; skip sits above dock with 8px gap and never overlaps transport or dock.
- [ ] **Mobile sheets/dialogs and desktop sidebar:** sidebar 360 wide, no overflow at 320/800 width; TrackSelectorDialog fits 800×360 (existing test) and 320×640; next-episode card fits 320×640 without overflow and scrolls under large text.

#### Typography, metadata, and artwork

- [ ] **Mixed Latin/Cyrillic 100+ character title** at 320×640, 844×390, 840×560, 1280×720: no clipping/overflow; title ellipsizes within its role; episode overline is intact and readable; no missing-glyph boxes.
- [ ] **Text scale 1.2 and 2.0** at 320×640 and 800×360: no RenderFlex overflow; top row grows; action targets remain ≥48; skip label ellipsizes instead of pushing the dock; timecode/speed stay tabular JetBrains Mono; titles/body/buttons use only named `AppTypography` roles.
- [ ] **Missing artwork** in desktop identity, mobile identity, and up-next card: `AnimeArtwork` fallback initial/variant fills the exact poster box; no broken-image icon or layout shift. Network-error behavior also falls back.
- [ ] **Long filename fallback** when no anime record is resolved: displayed as series title with no fabricated episode label, max lines enforced, no overflow.

#### Controls and playback states

- [ ] **Play/pause disc states:** rest ivory + ink glyph; hover/focus accent-tinted; press accent-tinted and scaled 0.95; release returns after existing 100ms hold; focus shows accent ring + ink keyline; reduced motion keeps color state, removes scale. Outer target remains 80 mobile / 48 desktop / 56 PiP.
- [ ] **Secondary controls:** 44 desktop / 48 touch; rounded 8; hover/focus/pressed/selected/disabled states visibly distinct; disabled next episode is 38% white and does not invoke `playNext`; playlist tile is selected while sidebar is open.
- [ ] **Timeline:** played line is accent; inactive track is 28% white; thumb is ivory; desktop height 32 with hidden rest thumb and visible hover/focus/drag thumb; mobile height 48 with visible rest thumb (radius 5) and drag thumb (radius 7); focus overlay visible; scrubbing preview updates timecode without seeking, cancel restores, release seeks once; unknown duration disables seeking; position smoothing still local to the timeline.
- [ ] **Skip cues:** OP/ED intervals always appear as a separate 3px gold rail below the track with 4px end insets, never as played progress; continuous played line remains; active skip pill still seeks to `endTime`; desktop key `desktop-player-skip` works; mobile skip key exists; hidden controls let taps pass through.
- [ ] **Speed, menu, dialogs, sidebar:** speed chip shows `1×`/`1.25×`; menu selects and persists speed; selected track/episode/note uses the user accent (test with default Iris and green); popup/dialog/sheet surfaces come from app theme; sidebar focus/semantics exclusion and Escape/Back order unchanged; note add/seek/delete unchanged.
- [ ] **Up-next:** appears on completion with poster/fallback, localized episode label, prompt, decreasing `${secondsLeft}s` and progress bar; 5s auto-next still opens the next episode once; Cancel cancels auto-next; Watch now advances immediately; both buttons ≥48.
- [ ] **Loading/error:** while loading or errored, no live `PlayerOverlay` controls are visible or focusable/semantically exposed; loading shows accent spinner and a 48px top-left Back (static icon under reduced motion); error shows correct `missing`/`load` copy, 48px Back and Try again; Retry calls `loadVideo` with current values.
- [ ] **Hidden controls / motion:** `PlayerControlFade` still fades, excludes focus/hit-test/semantics when hidden, reverse-retargets; 3s auto-hide unchanged; all decorative animations use `AppMotion.resolveDuration` and collapse under reduced motion; seek ripple is absent under reduced motion; up-next countdown remains functional.
- [ ] **PiP:** 400×225 and 320×180 fit without overflow; drag/double-tap toggle works; one glass bar; primary disc 56; restored window geometry logic untouched.
- [ ] **Glass and transparency:** no `BackdropFilter` anywhere; desktop shows at most dock + skip as glass; mobile shows dock + skip; PiP shows one bar; opening sidebar forces opaque dock/skip; `reduceTransparency` produces opaque panel fallback on mobile as well as desktop.

#### Verification limits to keep flagged

- Rendered verification used the real `PlayerScreen`/widgets with bundled fonts, an idle media output, and synthetic light/dark frames. Real decoded video, HDR/wide-gamut frames, Android cutouts/gesture bars, Linux/Windows fullscreen window-manager behavior, and profile-mode raster cost still require device verification.
- Android portrait vs landscape safe-area behavior was only simulated via `MediaQuery` padding in widget tests.
- The Midjourney concept was not available; if reference-specific motifs are required, the concept must be supplied for a comparison pass.
