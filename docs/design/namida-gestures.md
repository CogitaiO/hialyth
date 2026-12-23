# Namida gestures and the Hialyth integration plan

**Scope.** This is a source review and a proposed interaction design. It does not activate new gestures. Read it alongside the [visual guide](namida-spec.md), the [earlier runtime audit](reference-audit.md) and [Hialyth roadmap](../../ROADMAP.md). M8 and M10 cover verification of existing behavior. D1 covers changes to drawer scope and motion. The proposed gestures below are separate follow-up work.

**Evidence.** Namida [8.8.0-beta+261203171](https://github.com/namidaco/namida/tree/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5), Hialyth at `77c26ef`, local Flutter SDK `c197ca5199e`. The supplied video shows steady playback without touch coordinates. Thresholds come from source. They have not been calibrated on an Android device. Implement independently using Hialyth’s own widgets, assets and state.

[Open the offline gesture calculator](gesture-calculator.html) to compare video gain, timeline scale and release thresholds.

## 1. Read sensitivity as four decisions

1. **Entry.** Which region accepted pointer down? Use local logical pixels, with positive x pointing right and positive y pointing down. W and H below refer to the relevant surface.
2. **Recognition.** Which recognizer won? Flutter’s gesture arena lets recognizers compete. A raw Listener can still receive events after another recognizer wins. Avoid committing actions merely because a pointer was seen.
3. **Gain.** Once recognized, how far does the UI or playback move per accepted delta? Slop, visual friction and action thresholds serve different purposes.
4. **Commit.** On release, check the relevant displacement or velocity in logical pixels per second. A cancellation should discard unfinished actions. A timer may control repeated input independently of recognition.

For touch, the inspected Flutter SDK fallback values are 18 logical pixels for touch slop, 36 for pan slop and 500 ms for long press. Device settings can change effective slop. The drawer uses computePanSlop. Do not hardcode a universal 36 or multiply by devicePixelRatio. Compare [Flutter gesture constants](https://github.com/flutter/flutter/blob/c197ca5199e/packages/flutter/lib/src/gestures/constants.dart) and [recognizer helpers](https://github.com/flutter/flutter/blob/c197ca5199e/packages/flutter/lib/src/gestures/recognizer.dart).

## 2. Video surface

| Input | Namida recognition and response |
|---|---|
| Single tap | First tap-up immediately toggles controls when eligible. An active seek burst suppresses this toggle. Normal hide delay 3 s, hover exit 1 s, transition 300 ms. |
| Double tap | Second tap-up while a 200 ms timer is active. The second local x determines the action. x < W/3 seeks back, x > 2W/3 seeks forward. The inclusive middle third has no seek. The double-tap path hides controls even in the middle. |
| Repeated taps | A separate 900 ms timer keeps seek accumulation alive. Later pointer downs can seek while active. Direction changes restart the displayed count. The 900 ms timer is not a double-tap deadline. |
| Seek step | Default ±5 s. Optional 2% mode truncates to whole seconds and falls back to 5 s when a positive percentage rounds down to zero. Zero disables the step. At 24 minutes, 2% gives 28 s. |
| Horizontal drag | Fullscreen by default. Relative movement is 200 ms per accepted logical pixel. Start from the current playback fraction. Preview within the playable span, seek on finish without start magnet. Cancel clears the preview. |
| Vertical drag | Fullscreen with eligible controls. Start strictly inside 0.1H < y < 0.9H. Choose side on down and retain it. x > W/2 controls device volume, otherwise brightness. The seek bar takes priority. |
| Volume | Accumulate signed dy. At +10 lower by one native volume step, at −10 raise by one. The accumulator resets to zero per triggered update. A 30-unit event can produce one step. |
| Brightness | At ±2 accumulated units, change by ∓0.01 and reset. Internal range 0.1–1 or 0.1–2 where app brightness is supported. Values above 1 send value − 1 to app brightness. This combines dimming and brightness. Slider hide timers are 500 ms. |
| Hold | Standard Flutter long press on unlocked video. Temporary rate defaults to 1.5× absolute. Release or cancel restores the item override or global speed. A nonpositive setting disables it. |

**Trace.** [Timers and tap zones](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/video_widget.dart#L88-L235), [vertical bounds](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/video_widget.dart#L588-L628), [pointer and gesture handlers](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/video_widget.dart#L1723-L1817), [hold registration](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/video_widget.dart#L1996-L2005), [seek math and finish](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/youtube/seek_ready_widget.dart#L115-L178), [drag defaults](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/settings.youtube.dart#L60-L61), [player defaults](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/settings.player.dart#L13-L22), [rate restoration](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/player_controller.dart#L470-L493), [seek step resolution](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/player_controller.dart#L1050-L1082).

**Important implementation detail.** Both raw down and tap-up paths can reach the same seek handler in a rapid series. Verify command counts before copying that behavior. In Hialyth choose one commit path per completed tap. Keep overlays responsive without dispatching a seek on a down that could turn into a drag.

## 3. Timeline, waveform and markers

**Absolute scrubbing.** A horizontal position maps to clamp(x / usable track width, 0, 1) of the playable span. Use the actual track origin and width. A 60-unit move on a 360-unit timeline for a 24-minute episode spans **240 seconds**. The same accepted delta on the video surface spans **12 seconds** in Namida. These controls solve different precision problems.

- **Cancel upward.** The local waveform and expanded video seek-bar handlers accumulate −0.1 × dy. Finish seeks only below 5, or 8 for fullscreen video. This corresponds to about 50 or 80 units of net upward motion while eligible. At equality the seek is already suppressed. The stronger feedback check uses strict > and runs before another update. This applies to the bar, separate from a free drag across video.
- **Start magnet.** Where enabled, a fraction ≤5% on compact non-fullscreen touch, or ≤1% on desktop or fullscreen, resolves to zero. The first 25% controls glow intensity only. On 24 minutes, the two snap regions cover 72 s and 14.4 s. For episode playback retain precise access to the opening.
- **Markers.** Eligible taps prefer the nearest bookmark within round(12 / width × durationMs). A marker match bypasses the zero magnet. A stationary 800 ms hold arms a bookmark action with haptic feedback. Movement beyond kTouchSlop before readiness cancels the timer. On successful tap-up the bookmark action replaces ordinary seeking.

**Trace.** [Local waveform](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/packages/miniplayer_base.dart#L2265-L2353), [video bar](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/youtube/seek_ready_widget.dart#L197-L316), [magnet](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/seek_magnet.dart#L7-L22), [bookmark hold](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/seekbar_bookmarks.dart#L57-L104), [marker reach](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/bookmarks_controller.dart#L176-L196).

## 4. Drawer, rows and scrolling

**Drawer.** When enabled the closed drawer normally accepts starts across the surface. The Artists Map route limits starts to the leftmost 24 units. An already moving or open drawer accepts starts beyond that strip. Android and iOS also have edge absorbers. Start eligibility does not guarantee winning a drag. A custom horizontal recognizer waits until absolute horizontal motion exceeds pan slop so child scrolling or text selection can win earlier.

The page translates with the drag. Nominal travel D = 194 × clamp(W / 400, 0.7, 1). Beyond full travel the next delta is damped. On release test vx > 300 to open, vx < −300 to close, otherwise open only if travel > 0.4D. At W=390, D=189.15 and the slow threshold is 75.66. At exactly 300 the distance branch decides. A system cancel returns to the previous open state. Settling uses 400 ms and fastEaseInToSlowEaseOut.

**Track rows.** Default start range is inclusive 10–90% of available app content width. The horizontal recognizer must pass Flutter’s own threshold and |dx| > 2 × |dy|, within about 26.6° of horizontal. Once accepted, test velocity first, strictly above +800 or below −800. Otherwise trigger past 12% of the measured row width. Finger displacement drives the threshold. Only the displayed translation is multiplied by 0.58. At width 390 the trigger is beyond 46.8 units while visible offset at the boundary is about 27.1. In the default LTR configuration left requests play-after and right opens info. Queue rows exclude these actions. Check allowed directions before committing.

**Pull to refresh.** The default mixin waits for an event with dy ≥ 1 and tests |dx| < 1.2 on that event while the list is at or above its start. Row dismissal, scrollbar dragging and reordering interfere with eligibility. The indicator begins after 20 units and fills over another 100. Normal release refreshes at full progress, about 120 total. The 128-unit default is visual travel. Per-event thresholds vary with event frequency. Prefer cumulative intent for new code.

**Trace.** [Drawer geometry](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/main_page_wrapper.dart#L91-L108), [route exception](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/core/enums.dart#L824), [drawer interaction](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/inner_drawer.dart#L86-L298), [row bounds and release](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/custom_widgets.dart#L4582-L4717), [axis recognizer](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/custom_widgets.dart#L4825-L4858), [row configuration](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/custom_widgets.dart#L8135-L8165), [queue exclusions](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/library/track_tile.dart#L96-L99), [action defaults](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/settings_controller.dart#L386-L387), [refresh](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/base/pull_to_refresh.dart#L87-L174).

## 5. Player panels and images

**Local music player.** A Listener tracks raw movement and velocity alongside drag recognizers. The vertical stops are mini, expanded and queue at offsets 0, M and 2M. A normal swipe advances one stop. A bottom strip of 12 is ignored by movement handlers. With bottom navigation enabled, the default, the displacement threshold A is 100. With it disabled A is 60.

| Axis | Local release rule | Feedback |
|---|---|---|
| Vertical | Directional displacement > A or directional speed > 500. Up expands or opens queue. Down leaves queue or minimizes. | Snap 300 ms. Expanded uses fastEaseInToSlowEaseOut. Mini and queue use different overshoot curves. |
| Horizontal | Directional displacement > 1.5A (150 or 90) or directional speed > 1000. Right requests previous, left next. | Visual travel uses a 1.25 multiplier. Adjacent animation lasts 600 ms. Interrupted animations carry a generation ID. |

Both tests use signed branches. If velocity and displacement disagree the first matching branch wins, down from expanded or right for track changes. The mini dismissal path separately checks distance == 50 with dismissal enabled and a lower clamp at −50. A scrolled queue normally owns its body, with an exception near its header. Wide screens restrict downward minimization. A denied skip or the end of the queue can return the panel to the current item.

**YouTube panel.** A separate controller uses vy > 200 to collapse, vy < −200 to expand, otherwise a weighted height fraction > 0.4 to expand. With dismissal available in normal mode, height ≤65% of minimum or a downward speed >200 with height ≤90% of minimum can dismiss. The alternative downward mode uses a 0.25 multiplier and a >32 height-loss test. Cancellation restores the starting state.

**Image viewer.** Double tap above 1.02 × minimum zoom resets. Otherwise it targets max(cover scale, 2.5 × minimum), clamped to limits and anchored at the tap. After a pan with unchanged scale, fling starts at speed ≥300. These are image-viewer rules. Embedded video and artwork can bind double tap to fullscreen or lyrics in other contexts.

**Trace.** [Local listeners](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/packages/miniplayer_raw.dart#L25-L37), [navigation-dependent distances](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/miniplayer_controller.dart#L198-L207), [local motion and settling](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/controller/miniplayer_controller.dart#L356-L735), [YouTube panel](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/packages/mp.dart#L198-L250), [image zoom](https://github.com/namidaco/namida/blob/15ec3666193b9a3a713f3fab8036e9cfeb6f9bb5/lib/ui/widgets/zoomable_image.dart#L220-L284).

## 6. Hialyth implementation plan

**Baseline.** [LibraryScreen](../../lib/presentation/library_screen.dart) uses a compact Scaffold drawer with a left-half start region. [Drawer tests](../../test/library_drawer_test.dart) distinguish starts at 170 and 220 on the test viewport. The inspected [Flutter drawer](https://github.com/flutter/flutter/blob/c197ca5199e/packages/flutter/lib/src/material/drawer.dart#L604-L620) uses |vx| ≥365 for a fling and otherwise closes below half travel. Preserve this overlay and the current routes until D1 is resolved.

[PlayerScreen](../../lib/presentation/player/player_screen.dart) closes an open sidebar first, then toggles controls on mobile taps. Its double-tap-down handler is disabled on Android and iOS. Desktop uses 30/40/30 zones, ±10 s at the sides and fullscreen in the center. Keyboard seek is ±5 s. [PlaybackTimeline](../../lib/presentation/player/widgets/playback_timeline.dart) uses a Slider with local preview, a seek on change end, a two-second pending timeout and a disabled state for unknown duration. Test pointer cancellation explicitly. A change-end callback alone does not distinguish every cancellation path.

### Phase A · Mobile video seeking

1. Keep one touch handler on the exposed video behind the existing controls. Measure local bounds with the actual player layout. Use the existing timeline and buttons as independent hit targets. Give sheets, sidebar, loading/error actions, next-episode prompt, timeline and visible buttons priority over background gestures. Hidden controls should leave hit testing and focus traversal.
2. Start with **30/40/30**, **±10 s**, a **250 ms** second-tap window and a **700 ms** repeat window. These are Hialyth proposals. Keep the existing desktop behavior. At x=0.3W and x=0.7W treat the tap as central. A center tap toggles the UI immediately. Delay a side single tap until the second-tap deadline, keeping its action cancellable. An opposite-side second tap outside a burst starts a new pair. Accept a repeat only on completed tap-up. A direction reversal within a burst resets the displayed count.
3. For a horizontal drag wait for platform slop and |dx| > 1.5 × |dy|. Lock the owner until up or cancel. Begin with **150 ms per logical pixel** and compare against Namida’s 200. Calculate targetMs = clamp(startMs + round(acceptedDx × 150), 0, durationMs). Use cumulative post-acceptance displacement. A 100-unit move gives 15 s. Retain the current timeline’s absolute mapping. Avoid a percentage-based start magnet on long episodes.
4. Keep preview state in the overlay. Use [PlayerNotifier methods](../../lib/providers/player/player_provider.dart) beginUiInteraction and endUiInteraction exactly once per held interaction. On successful drag end send one absolute seek. On cancel send none. Track pending targets during rapid taps because seekRelative reads the last reported integer-second position, which may lag the engine. Clear pending targets on a matching update, timeout, failure or episode change.
5. Associate each sequence with the current media load generation, including reloads of the same path. Cancel outstanding timers, previews and holds on pointer cancel, second pointer, rotation, route change, app suspension, disposal or a newer load. Ignore late completions. Never interpret a seek as an episode switch.

### Phase B · Hold and vertical controls

- Start with a platform long press, typically 500 ms. For Hialyth try a temporary 1.5× rate only when it would increase speed. Preserve the exact prior rate and the user’s latest explicit selection. Restore on release or cancellation for the same load. A hold competes with scrubbing and cannot also toggle controls.
- Try the same middle 80% height gate. Freeze the initial side. On the right use existing app volume, 0–100, **5 points per 10 logical pixels**. Process all whole steps and carry the remainder within a gesture. Reset it on release. Coalesce persistence writes rather than saving every pointer sample. On the left, postpone brightness until a reversible app-only implementation is available. Preserve normal system controls.
- Use existing AppMotion, SeekRippleOverlay, accessible buttons and localized labels. With TalkBack keep an equivalent explicit action for each shortcut. Verify that system Back, captions and settings remain reachable.

### Phase C · Library and details

Keep Android back navigation and vertical library scrolling available. Before adding any row action, verify that the existing long-press context menu and horizontal Continue Watching shelf still win inside their bounds. If testing an episode-row shortcut, try a reversible action such as opening details with the 2:1 gate and 12% distance. Do not bind a swipe to deletion, marking watched or automatic episode change. Preserve explicit scan and refresh actions.

## 7. Acceptance cases

Use post-recognition deltas and controlled velocities in arithmetic tests. For widget tests send down, moves, up and cancel separately with timestamps. The first movement may be consumed by slop. Mock the player and assert command counts as well as visible feedback.

| Case | Expected result |
|---|---|
| Namida drawer W=400, vx=300, travel 77.6 vs 78 | At 40% the distance rule closes, just above it opens. At vx=301 the velocity rule opens even with short travel. |
| Namida row W=400, accepted dx=48 vs 49, vx=0 | 48 does not trigger. 49 triggers. At dx=50 and dy=25 the recognizer's strict ratio fails if still undecided. |
| Namida local mini, bottom navigation on | Up 100 at speed 500 stays. Up 101 or speed 501 expands. Horizontal 150 at speed 1000 stays, 151 or 1001 crosses the threshold. |
| Namida video W=390, H=800 | x=130 and 260 produce no seek. Vertical starts y=80 and 720 are excluded. x=195 selects brightness. |
| Hialyth proposal, 24 min, current 01:00 | +100 post-lock units previews 01:15. Cancel sends zero seeks. Release sends one. Test clamping at both ends and unknown duration. |
| Hialyth taps at 0, 180 and 410 ms on right | Two +10 commands with targets 01:10 and 01:20 from 01:00 even with stale position. No extra UI toggle. One later left repeat resets the count and targets 01:10. |
| Hialyth 4 s scrub, sheet open, rotation or system cancel | Controls stay visible during interaction. A cancelled drag does not seek. No lingering speed override or stale timer. Back dismisses the active layer first. |
| Hialyth diagonal and multi-touch | Vertical scroll never opens a row. A timeline drag never changes volume. A second pointer cancels the proposed video action. A new episode receives no previous gesture. |

Run the existing regression suite after implementation with `flutter test test/library_drawer_test.dart test/player_loading_test.dart test/player_overlay_test.dart test/playback_timeline_test.dart`. Add the mobile cases above separately. Compare portrait 390×800 and landscape 800×360 on Android. Repeat slow, fast, diagonal and interrupted gestures at least ten times each. Record attempted action, winning recognizer, accepted displacement, release speed, engine call count and final state. Tune one threshold per comparison. Report accidental activations and missed gestures separately. No device tests or runtime changes are claimed by this document.
