# Modernization M0 — Host baseline and Android protocol

**Scope.** Record pre-modernization evidence at commit `b2946b6`. The Linux host checks below are completed for that host only. `b2946b6` and `3e96e91` have identical app sources; `3e96e91` includes the M0 tests. The Android section is the protocol plus **partial device evidence (2026-12-23)** captured on `3e96e91` with an isolated profile build; the full Android baseline remains pending. All 15 original audit files were verified SHA-256 unchanged; device capture used disposable copies of 14 (12 manga + 2 videos, excluding `HialythAuditExtra`). Expanded manifest: 2028 files (16 Manga, 2010 Large, 2 Video). Do not tune code or fixtures during capture.

**Linux host baseline (2026-12-23).** Commit `b2946b6` (same tree as audit `448bcee`); Flutter 3.47.9, Dart 3.13.7, Fedora 45 x64. Initial locked pub get passed with the lockfile unchanged; analyze was clean. Exact M0 commands and results:
- `flutter pub get --enforce-lockfile` — passed unchanged.
- `flutter analyze --no-pub` — clean.
- `flutter test --no-pub --exclude-tags slow` — 228 passed before concurrency additions.
- `flutter test --no-pub` — 326 passed before concurrency additions.
- `flutter build apk --debug --no-pub --target-platform android-arm64` — debug APK built; warnings: Java native-access, `shared_preferences_android` KGP, SDK XML version.
- **Focused host sample:** `flutter test --no-pub test/manga_fingerprint_cache_test.dart --plain-name 'mixed false match is rejected by full hash and remembered'` — synthetic CBZ/CBR scanner only; initial scan 108.2 ms with `hash x2`; repeat with passing `first.hashMismatches` 5.8 ms with `hash x0`. Single sample only; no performance threshold and no Android inference.
- **MS01/MS04 characterization:** MS01 confirms a same-root double scan executes once; MS04 confirms saved page index `1` reverted to `0` during duplicate resolution (real Isar, mocked document reads). The default characterization does not enforce progress preservation.
- **Strict MS04 reproduction (historical, `3e96e91` only):** `flutter test --no-pub --dart-define=MS04_EXPECT_PROGRESS_PRESERVED=true test/manga_duplicate_index_test.dart --plain-name MS04` fails on `3e96e91`; no fix is included in M0.

**Android protocol — scope and profile.** Capture Android evidence on `b2946b6` (or `3e96e91`, which has identical app sources plus M0 tests) using a **profile-mode** build with `--dart-define=profileFrames=true`: `flutter run --profile --dart-define=profileFrames=true` or a profile APK built with that define. Record model, Android build, display size/refresh/DPR, locale, free storage, battery/thermal state, build info (`flutter --version`, `git rev-parse HEAD`, profile flags), APK ABI/version/`apksigner` certificate digest, install type, network state, and screen brightness. Use the same device, profile, orientation, and fixture copies for baseline and comparisons; keep platform defaults unless a scenario requires otherwise.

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

**Partial Android evidence (2026-12-23).** Device: Xiaomi 2311DRK48G, Android 16, 1220×2712 at 480 dpi, locale en-US; build `3e96e91` (identical app sources to `b2946b6`, plus M0 tests), profile ARM64, `profileFrames=true`; isolated applicationId `com.example.nekaido_pre.m0audit` to preserve the differently signed release. Disposable copies of 14 audit files (12 manga + 2 videos, excluding `HialythAuditExtra`) were used; all 15 originals were verified SHA-256 unchanged. Expanded manifest: 2028 files (16 Manga, 2010 Large, 2 Video). Evidence under `/tmp/opencode/` (`m0-device.log`, `m0-manifest.txt`, etc.) is ephemeral.
- **Small manga root (SAF):** loose images, CBZ, CBR, ZIP/RAR duplicates, and two truncated archives. Initial scan **399.8 ms**, warm **304.4 ms**, `hash x0` both; two warnings, with valid titles readable. After moving the broken fixture out and renaming a folder and a RAR: **462.9 ms**, then unchanged **129.0 ms**, no archive relisting.
- **Unavailable root / revocation:** temporarily unavailable by moving the root; error surfaced, index retained, retry restored it. Simulated unavailability only; actual selective SAF grant revocation **unverified**.
- **Bookmark / pages:** Series Alpha ch3 page2 restored after force-stop; image, CBZ, and CBR pages opened. Precise chapter-open latency **unmeasured**.
- **Large separate root:** 20×100 identical PNG copies + 10 CBZ. Scan **4497.5 ms**; both roots rescanned at **2410.7 ms** switching to Anime and **2412.9 ms** opening the reader, `hash x0` both.
- **Sampled peak total PSS (~250 ms `dumpsys meminfo`, plus `dumpsys`):** small **249,518 KiB**, large **280,177 KiB**, video **344,589 KiB**; sampled lower bound, total PSS only.
- **UI/raster:** 120-frame sample around large import: UI p95 **4.40 ms**, raster p95 **7.67 ms**, **2** frames over the 60 Hz budget; single sample.
- **Video/resume:** 45 s Orbit Audit played; Continue watching present after restart, but reopening started near 0; exact resume target **unverified**. Precise video latency and image-cache state **unmeasured**.

**Measurement table (same device profile; archive evidence per row)**

| Metric | Capture method and detail | Result |
| --- | --- | --- |
| Initial full scan | Wall time + `Manga scan timings:`: total, stage ms, calls, roots/fixtures | Partial: small root 399.8 ms (`hash x0`, two warnings); large root 4497.5 ms (`hash x0`) |
| Repeat full scan | Same log after unchanged fixtures, warm app, no cache clear | Partial: small warm 304.4 ms (`hash x0`); large both-roots rescans 2410.7 ms / 2412.9 ms (`hash x0`) |
| Hash calls | `hash` calls and ms from initial/repeat summaries; fixture file/page counts | Observed `hash x0` in all captured scan summaries; expanded manifest 2028 files (16 Manga, 2010 Large, 2 Video) |
| Chapter open | Profile timing: tap to visible first page, cold/warm, first→last page | Pending (precise latency unmeasured); Series Alpha ch3 page2 restored after force-stop; image/CBZ/CBR pages opened |
| Peak memory (sampled) | Fixed-interval `dumpsys meminfo`: max observed total PSS/native/graphics, interval | Sampled max total PSS at ~250 ms interval: small 249,518 KiB, large 280,177 KiB, video 344,589 KiB; native/graphics split not reported |
| Image cache | Entries/bytes before and after cold/warm open; readout method | Pending (unmeasured) |
| UI / raster | `Flutter frame timing:` UI p95 and raster p95 ms separately; `frame_metrics.dart` uses a fixed 16,667 µs per-frame threshold (60 Hz) for its over-budget count; record display refresh and over-budget count | 120-frame sample around large import: UI p95 4.40 ms, raster p95 7.67 ms, 2 over 60 Hz budget; display refresh not recorded |
| First video frame | Tap/seek to first moving decoded frame, cold/warm ms, method and uncertainty | Pending (precise latency unmeasured); 45 s Orbit Audit played, Continue watching present after restart but reopened near 0; exact resume unverified |

Full Android baseline remains pending; this 2026-12-23 profile capture is partial and no measurement has been inferred or backfilled. Unmeasured image-cache state, precise chapter/video latency, exact video resume, and selective SAF grant revocation remain pending; evidence under `/tmp/opencode/` is ephemeral.
