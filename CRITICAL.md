# Hialyth — after the visual pass

[ROADMAP.md](ROADMAP.md) controls priority. This file defines the work that follows the [UI/UX pass](IMPLEMENTATION_PLAN.md). Keep Android and offline use first. A user must be able to open a local folder, watch or read, close the app and resume in the right place without an account or a network connection.

## Checkpoint

- **Status: waiting for owner acceptance of the visual pass.** Preserve its phone review and real-video checks. Do not start architecture work during that pass unless explicitly assigned.
- **Next: A0, read-only audit.** No refactor, dependency change or redesign in A0.
- **Last verified:** No stage in this file has been accepted yet.
- **Blockers:** Record missing devices, fixtures, decisions and failing checks here. Never infer acceptance from a branch name, screenshot or merged code.

### Instructions for the next agent

1. Read `AGENTS.md`, the roadmap and this checkpoint. Check the worktree and any owner instructions. Work on one stage at a time; follow the repository's branch and resource rules.
2. Verify each claim against the checkout. Reuse working abstractions. Keep the existing backend, database, saved data and user-visible behavior unless a change is approved. Avoid repository-wide moves and unrelated cleanup.
3. Before editing, name the behavior at risk and how to reproduce it. Run targeted tests and analysis for code changes. For device checks record device, build, input and actual result. A skipped check remains open.
4. On completion update this checkpoint and the evidence log below. Include changed paths, tests, remaining risks and the next concrete action. Keep the current stage open if acceptance fails. Ask before changing priorities or crossing into product experiments.

## A0 — Verify the baseline

**Deliverable:** a short dependency map and risk table in this file. For each risk give `file:symbol → dependency → user-visible failure → test or missing check`. Rank by risk of data loss, broken playback and frequent user friction. Select the smallest first change for A1.

- Trace open → switch episode → resume → close; scan → rescan → match saved progress; open chapter → change page → restore after restart. Identify who owns cancellation, subscriptions and writes.
- Trace `media_kit` imports, raw `Player` access, mpv property strings, track types, video output and test doubles. Start with `lib/providers/player/` and `lib/presentation/player/player_screen.dart`.
- Check the existing upgrade fixtures and recovery options for progress, notes, collections, manual matches and folder permissions. Use disposable data only. Flag any loss as a blocker before touching persistence.
- Reconcile the two UI plans against the accepted build. The roadmap lists the library switch and landscape collection dialog in both shipped work and backlog. Confirm the result before rescheduling them. Locate the canonical `DESIGN.md` referenced by `AGENTS.md`; if absent, resolve with the owner before further UI changes.

**Exit:** each flow has a verified owner and a regression check or explicit gap; duplication in the plans is documented. Record the baseline revision and propose the A1 test list.

## A1 — Protect existing behavior

Extend existing tests only where A0 found gaps. Start with `test/player_loading_test.dart`, `test/player_lifecycle_test.dart`, `test/playback_progress_test.dart`, `test/player_track_preferences_test.dart` and `test/manga_progress_saver_test.dart`.

- Reproduce rapid A → B switching with delayed A events, failed open and retry, disposal during load, resume with B's duration, and restoration of selected tracks.
- Verify progress survives restart and rescan for anime and manga, including a temporarily unavailable source. Check an existing install with disposable data before approving any storage changes.

**Exit:** targeted tests pass and known device-only gaps have a repeatable manual procedure. No real library is overwritten.

## A2 — Finish the playback boundary

Keep `PlaybackBackend` and the working MediaKit implementation. Land each step independently with the A1 checks.

1. Give Hialyth its own track, selection and error types. Convert engine events inside the adapter. Keep identifiers stable for saved preferences.
2. Move mpv commands (`aid`, `sid`, `sub-pos`, external paths, language and decoder properties) behind named operations. Define what happens when an operation is unsupported.
3. Isolate video output, subtitle events and controller lifetime in the MediaKit integration. Remove raw player access from `PlayerScreen` and the notifier. Keep initialization explicit at startup.
4. Exercise the same session and controls with a fake backend and fake video output. Do not build a second production engine to prove the interface.

**Exit:** only the integration and bootstrap import MediaKit in production. No engine types, dynamic platform calls or mpv keys in shared state, controls or session logic. Verify real Android playback with embedded and external tracks, seek, rotation, background/return, episode switch and close. Record failures separately from fake-backend tests.

## A3 — Separate responsibilities where changes collide

- First isolate overlay visibility, interaction timers and sidebar state from playback. Verify opening a menu keeps controls visible and hidden layers cannot consume taps.
- Keep load cancellation, episode identity and progress writes under one session owner. Reuse `PlaybackProgressTracker` and existing lifecycle helpers. Verify that closing or switching never writes to the wrong episode.
- Use A0 evidence to select at most one further hotspot in manga scanning, duplicate handling or persistence. File length alone is insufficient. Leave unrelated modules in place.

**Exit:** overlay behavior can be tested without video; a playback session can be tested without widgets. Document ownership and disposal. No duplicate subscriptions or lost progress in A1 scenarios.

## A4 — Make customization safe

Inventory existing keys, defaults and precedence. Separate appearance, player, reader and per-title preferences logically. Preserve current defaults and manual choices. Prove the approach on one existing preference before proposing profiles, import/export or additional switches.

**Exit:** test a clean install, upgrade, missing/invalid value, restart and category reset. Reset affects only that category. Any new persistent format requires an approved migration and recovery plan.

## U1 — Unify the existing design before polishing individual screens

Use the accepted visual pass as the reference. Review `lib/theme/`, `lib/widgets/` and `lib/presentation/debug/design_system_gallery.dart`. Start with one repeated component across anime and manga. Agree on typography, spacing, touch targets, pressed/disabled/loading/error states, motion and Back behavior. Keep playback controls readable over real video.

**Exit:** demonstrate the component in the gallery and both screens. Check compact portrait, landscape, large text, reduced motion and long mixed-script labels. Review golden changes individually. Record device results. Agree on the next component before expanding scope.

## P1 — Learn from a small Android beta

Recruit 5–10 people who already keep local anime or manga. Include at least one large library, one external-subtitle user and one archive reader. Give them a release link and a task, with no guided tour. Ask them to add their own folder, start something, close the app and resume the next day.

Record with consent: build, device, time to first playback/page, first point of confusion, correct resume, and whether they used it again within a week. Avoid collecting titles, paths, files or credentials. Ask what they used previously and what would make them switch back.

**Decision:** treat any lost progress as urgent. If two people hit the same obstacle, reproduce it before expanding the feature list. Publish an anonymized summary with counts and one next priority. A small cohort identifies problems; it cannot estimate market share.

For discovery, keep English and Russian READMEs accurate: one clear use case, short demo using permitted assets, installation link, supported formats, offline limits and a feedback link. Use release notes and relevant communities with permission. Ask for honest feedback; stars are optional.

## Product experiments — owner approval required

These are candidates, not queued implementation tasks. Pick one based on repeated beta feedback. For each pilot document the user problem, supported input, failure behavior, effort and a reason to stop.

| Candidate | Smallest useful trial | Acceptance / stop condition |
| --- | --- | --- |
| NAS | One read-only protocol chosen from tester devices, one share, one playable file. | Seek, reconnect and resume without duplicates. Losing the share must never delete library data. Protect credentials and redact logs. |
| Service integrations | One optional provider, one title lookup, manual confirmation and unlink. | Existing offline data survives errors, rate limits and unlink. Review terms and data sent before enabling writes or sync. |
| Torrent links | First evaluate handing a magnet link to an installed client, then importing a completed, authorized download. | Confirm consent, cancellation, missing client and incomplete-file handling. Embedded downloading needs separate storage, battery, privacy, seeding and distribution review. |
| Manga translation | One approved chapter sample, one language pair, editable overlay on a copy. | Evaluate the pipeline below before choosing a provider or shipping a model. |

### Translation pilot

1. Use 10–20 pages with permission, including vertical text, small balloons, emotional dialogue and sound effects. Preserve originals. Start with manual text and boxes to test translation and lettering independently of OCR.
2. Keep extraction, translation and rendering separate. Assign bubble IDs and reading order. Give the translator scene context, names, glossary, tone and length guidance. Request natural dialogue with one result per ID. Check omissions, invented meaning and consistency with a human reader.
3. Compare a lightweight local model and an optional OpenAI API integration on the same sample. Measure quality, time per page, memory, battery and cost. Default to offline; require explicit opt-in before sending selected text. Do not embed a shared API secret in the app. Image upload requires a separate decision.
4. Render locally with wrapping, alignment, minimum readable size and overflow indicators. Allow manual corrections and instant original/translation switching. Check Cyrillic, punctuation and narrow bubbles. **Anime Ace v5** is a candidate only: verify the exact font, glyphs, redistribution rights, GPL compatibility and owner approval under roadmap D5. Use existing approved fonts meanwhile.
5. Record corrections per page, missing bubbles and overflow. Only then assess automatic detection, OCR, background restoration and batch processing. Stop if readability, privacy or device cost is unacceptable.

## Evidence log

Append one entry per verified stage: `date · stage · revision · changed paths · checks and results · device/fixture · unresolved risks · next action`.
