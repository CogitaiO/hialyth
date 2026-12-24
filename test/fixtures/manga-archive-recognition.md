# M1.1 — Manga archive recognition (2026-12-24)

Host checks at `bc9b75d`: `flutter analyze --no-pub` clean, 309 fast tests
and 407 full-suite tests passed with the local fixture enabled. Android ARM64
debug APK built. Isar tests cover progress, manual covers and metadata during
regrouping. Widget tests cover the copy setting and cover selection/reset.

To run the optional archive check, put copies of the following files and
their ` (1)` variants in a temporary directory:

- `Kotteri_Manga-Vual_1_Vual-Tom-1.897105.cbz`
- `Kotteri_Manga-Vual_2_Vual-Tom-2.899707.cbz`

```sh
flutter test --no-pub --dart-define=MANGA_CBZ_FIXTURE_DIR=/path/to/Downloads test/manga_series_scan_test.dart
```

The test copies those four files into a second temporary directory before
removing any archive. It checks ordered pages, page 2 as the cover of each
volume, and fallback reads after primary sources disappear.

Device check: Xiaomi 2311DRK48G, Android 16, isolated debug scanner entry
point using local copies of the six exteraGram archives (original, `(1)` and
`(2)` for each volume). Both scans returned `Vual`, `Vol. 1` and `Vol. 2`,
260 pages per volume, two alternatives per page, `veil002.jpg` as cover and
no warnings. Hash calls: 6 cold, 0 with the first result as cached library.
The six original SHA-256 checksums matched after testing. Removed the audit
package and temporary phone files. This exercised local file access; SAF
and the interactive UI were outside this device check.
