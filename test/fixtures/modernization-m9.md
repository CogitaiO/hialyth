# M9 — final modernization checks

Validation branch `chore/modernization-validation`, app sources `326e60f`,
Flutter 3.50.4. No version bump, release tag or publication.

## Host checks

- `tool/mem_run.sh flutter analyze --no-pub`: no issues.
- `tool/mem_run.sh flutter test --no-pub -j 2 --exclude-tags slow`: 326 passed.
  Full run without the exclusion: 424 passed. Both runs supplied
  `--dart-define=MANGA_CBZ_FIXTURE_DIR=...` with temporary copies of two
  Kotteri volumes and their duplicate names.
- Golden tests passed. `git diff c2ece0c HEAD -- test/goldens` was empty
  (`c2ece0c` is the M0 test commit in this checkout).
- `python3 -m unittest discover -s tool -p 'test_*.py'`: 19 passed. Packaging
  checks the library paths and nonzero sizes in all splits before copying
  any file, including ARM64-only `libarchive.so`. Signature verification
  remains a separate release workflow step.

## Lifecycle coverage

| Check | Regression tests |
|---|---|
| Coalescing, cancellation, disposal, replacement scan | `manga_scan_operations_test.dart` |
| Stale reader sessions and serialized progress writes | `manga_progress_saver_test.dart`, `manga_repository_test.dart` |
| Player cleanup once, load errors and retry | `player_loading_test.dart` |
| Hidden tab, pushed route, restoration and retry policy | `media_library_shell_test.dart` |
| Shared SAF contract, invalid responses and revoked access | `document_access_test.dart` |

## Device protocol

Xiaomi 2311DRK48G, Android 16, ARM64, 1220×2712 at 480 dpi, en-US.
Used a temporary audit entrypoint and isolated application ID
`com.example.nekaido_pre.m9audit` in profile builds with `profileFrames=true`.
The entrypoint calls the app scanner, loader, preferences and Isar models
directly. The baseline uses sources from `v0.7.0-beta.2` and a seed flag.
The second build has no seed flag and must reopen existing data. This
checks in-place data compatibility independently of production signing.

The disposable SAF folder held a copy of the first Kotteri CBZ, a JPEG,
a two-page stored RAR4/CBR and a silent 45-second 480×270 video test pattern.
An initial setup attempt used the repository's RAR5 `test.bin` fixture;
the scanner correctly found no pages in it. Replaced that test copy with
the image CBR before recording results.

## Upgrade results

After force-stop and `adb install -r`, the app reopened both Isar databases
and accessed the saved SAF tree without a picker. The video URI, 17,000 ms
position, collection, note and note timestamp matched. The manga title,
author, manual cover file, stable chapter key, zero-based page 7 and two
merged source IDs matched. `MangaPreferences` retained the reader mode,
merge decision and ignored source. Both builds read 70,510 bytes from the
saved CBZ page and 226,037 bytes from the CBR. MediaKit rendered a frame
and a seek to the stored position reached 17 seconds. The harness explicitly
requested the seek; this did not exercise the Continue button.

| One-off observation | Seed run | Upgrade run |
|---|---:|---:|
| First / repeat scan, ms | 73 / 14 | 115 / 29 |
| Prepare saved chapter page, ms | 16 | 26 |
| Open to first rendered frame, ms | 369 | 238 |
| Sampled peak total PSS, KiB | 203,560 | 201,492 |

`dumpsys meminfo` samples were spaced by 250 ms plus command time, with
12 samples during setup and 3 on upgrade. These are lower bounds. The seed
run included a picker and writes, and reused cached files from fixture setup.
The [M0 capture](modernization-m0.md) used a different, larger manifest and
lacked first-frame and chapter latencies. Its temporary fixtures were no
longer available. The proposed percentage thresholds remain unapproved;
these observations cannot certify performance against M0.
