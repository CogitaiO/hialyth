# Modernization M0 — Host baseline and Android protocol

**Scope.** Record pre-modernization evidence at commit `b2946b6`. The Linux host checks below are completed for that host only; the Android section is a protocol only. Fixtures are specified, **not generated or verified**; all Android results are **Pending** and must be backed by archived logs/artifacts. Do not tune code or fixtures during capture.

**Linux host baseline (2026-12-23).** Commit `b2946b6` (same tree as audit `448bcee`); Flutter 3.47.9, Dart 3.13.7, Fedora 45 x64. Initial locked pub get passed with the lockfile unchanged; analyze was clean. Exact M0 commands and results:
- `flutter pub get --enforce-lockfile` — passed unchanged.
- `flutter analyze --no-pub` — clean.
- `flutter test --no-pub --exclude-tags slow` — 228 passed before concurrency additions.
- `flutter test --no-pub` — 326 passed before concurrency additions.
- `flutter build apk --debug --no-pub --target-platform android-arm64` — debug APK built; warnings: Java native-access, `shared_preferences_android` KGP, SDK XML version.
- **Focused host sample:** `flutter test --no-pub test/manga_fingerprint_cache_test.dart --plain-name 'mixed false match is rejected by full hash and remembered'` — synthetic CBZ/CBR scanner only; initial scan 108.2 ms with `hash x2`; repeat with passing `first.hashMismatches` 5.8 ms with `hash x0`. Single sample only; no performance threshold and no Android inference.
- **MS01/MS04 characterization:** MS01 confirms a same-root double scan executes once; MS04 confirms saved page index `1` reverted to `0` during duplicate resolution (real Isar, mocked document reads). The default characterization does not enforce progress preservation.
- **Strict MS04 reproduction:** `flutter test --no-pub --dart-define=MS04_EXPECT_PROGRESS_PRESERVED=true test/manga_duplicate_index_test.dart --plain-name MS04` fails on baseline; no fix is included in M0.

**Android protocol — scope and profile.** Capture Android evidence on `b2946b6` using a **profile-mode** build with `--dart-define=profileFrames=true`: `flutter run --profile --dart-define=profileFrames=true` or a profile APK built with that define. Record model, Android build, display size/refresh/DPR, locale, free storage, battery/thermal state, build info (`flutter --version`, `git rev-parse HEAD`, profile flags), APK ABI/version/`apksigner` certificate digest, install type, network state, and screen brightness. Use the same device, profile, orientation, and fixture copies for baseline and comparisons; keep platform defaults unless a scenario requires otherwise.

**Fixture manifest (create once; record SHA-256, byte size, expected counts).**
- **Images:** local folder with loose PNG, JPEG, WebP, mixed-case extensions, natural-sort names, nested chapter folders, a cover candidate, and one unsupported image; record chapter/page counts, dimensions, and expected order.
- **Archives:** valid ZIP, CBZ, RAR, and CBR containing the same known pages; record packaging tool/version, RAR version, entry count/order, sizes, compression methods, and archive hashes.
- **Corruption:** truncated ZIP and RAR, bad CRC/entry, empty archive, unsupported image, and a misnamed extension (for example a non-ZIP `.cbz`); record each file's expected warning/failure and valid siblings that must stay readable.
- **Duplicate/rename:** byte-identical page copies across two chapters and two archives, plus one disposable folder and archive reserved for an in-place **true rename** (old path removed, same bytes/hash) between two scans; record paths, hashes, and expected duplicate grouping.
- **SAF revocation:** a dedicated disposable small manga tree granted through the system picker. Attempt selective revocation in Settings only if that control exists; otherwise simulate loss with a disposable unavailable provider/path and label it `simulated; selective SAF revocation unverified`. Never revoke the main fixture root.
- **Large volume:** deterministic fixture to generate separately: 2,000 page images across 20 chapters plus 10 CBZ archives; record generator command/seed, dimensions, total bytes, hashes, and expected chapter/page totals.
- **Saved progress:** a manga bookmark at a recorded chapter/page and two deterministic 60 s/120 s 1280×720 MP4 videos with distinct frame counters; record hashes, durations, video seek target (17 s), and expected persisted values.

**Non-destructive capture steps**
1. Use a dedicated test device/user profile; archive a database backup first. Treat fixtures as read-only: snapshot hashes before/after, use disposable copies for corruption/rename/revocation scenarios, and never overwrite, move, or delete originals.
2. Start from the recorded profile state; stay offline, grant the main SAF root via the system picker, and run the initial scan to completion. Capture wall time and the log line beginning `Manga scan timings:` (total, exclusive stage times, and calls, including `hash`).
3. Immediately run a repeat scan on unchanged fixtures without clearing caches or restarting the app; capture the same timing line.
4. On the disposable duplicate/rename fixture, perform a **true rename between scans**: scan, rename one folder and one archive in place (old paths gone), rescan, and record path/hash reconciliation, duplicate grouping, and `hash` calls. Keep this separate from the unchanged repeat scan.
5. Open a manga chapter (first page, then last page) and reopen it warm; record time-to-visible-page and image-cache state. Report Flutter `imageCache` entries/bytes plus app cover/page-cache files, or state the fallback method.
6. Add corruption and large-volume fixtures as separate roots (do not add the rename fixture again); scan each without editing fixtures. Record corruption warnings/failures and large-volume `hash` calls against manifest expectations.
7. Attempt selective SAF revocation only if supported; otherwise use the disposable unavailable provider/path and mark revocation unverified. Relaunch offline, record visible state/recovery, restore access, and rescan or Retry.
8. Save the manga bookmark and video position; exit, force-stop, and relaunch offline. Verify both persisted values and video resume.
9. Measure UI/raster in profile mode from `Flutter frame timing:` logs. Sample `adb shell dumpsys meminfo <applicationId>` at a fixed interval (for example 250 ms; record interval) around scan, chapter open, and playback; report the **sampled peak PSS** (total, native, graphics) as a lower bound on true peak. Measure first video frame from tap/seek to the first changed decoded frame via high-frame-rate screen capture or trace timestamps; record method, uncertainty, and cold/warm state.
10. Archive raw logs, traces, meminfo samples, recording, APK metadata, fixture manifest, and this table. Mark a run `invalid` if profile, fixture hashes, install type, or material thermal state differs.

**Measurement table (same device profile; archive evidence per row)**

| Metric | Capture method and detail | Result |
| --- | --- | --- |
| Initial full scan | Wall time + `Manga scan timings:`: total, stage ms, calls, roots/fixtures | Pending |
| Repeat full scan | Same log after unchanged fixtures, warm app, no cache clear | Pending |
| Hash calls | `hash` calls and ms from initial/repeat summaries; fixture file/page counts | Pending |
| Chapter open | Profile timing: tap to visible first page, cold/warm, first→last page | Pending |
| Peak memory (sampled) | Fixed-interval `dumpsys meminfo`: max observed total PSS/native/graphics, interval | Pending |
| Image cache | Entries/bytes before and after cold/warm open; readout method | Pending |
| UI / raster | `Flutter frame timing:` UI p95 and raster p95 ms separately; `frame_metrics.dart` uses a fixed 16,667 µs per-frame threshold (60 Hz) for its over-budget count; record display refresh and over-budget count | Pending |
| First video frame | Tap/seek to first moving decoded frame, cold/warm ms, method and uncertainty | Pending |

All Android results are pending; no fixture has been generated and no Android measurement has been inferred or backfilled.
