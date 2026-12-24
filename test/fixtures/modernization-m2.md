# M2 — Dependency maintenance (2026-12-24)

Flutter 3.47.9, Dart 3.13.7. Replaced eight `any` constraints, removed
unused `font_awesome_flutter` and moved `archive` to dev dependencies after
checking imports and running the 23 archive, metadata and fingerprint tests.
The application still reads CBZ files through `MangaZipArchive`.

- `flutter pub get --enforce-lockfile` and `flutter analyze --no-pub` passed.
- `flutter test --no-pub -j 3 --exclude-tags slow`: 310 passed, one skipped.
- `flutter test --no-pub -j 3`: 408 passed, one skipped. Ran the skipped
  local fixture separately using the [M1.1 procedure](manga-archive-recognition.md);
  all five tests in `manga_series_scan_test.dart` passed.
- `flutter build apk --debug --no-pub --target-platform android-arm64` passed.
  An incremental build in the separate audit checkout failed to resolve
  `LostDataStore`; cleaning that checkout and rebuilding succeeded.

## Android folder access

On Xiaomi 2311DRK48G (Android 16), an isolated debug entry point picked a
temporary folder containing a single marker image via the system picker,
saved the URI in preferences and checked the marker via `MangaDocuments.scanTree`.
Subsequent launches reused the saved URI without reopening the picker.

1. `file_picker` 13.3.2 / `android_file_picker` 2.1.4: read the marker
   immediately and after force-stop/relaunch.
2. Installed 13.6.3 / 2.4.1 over the same package with data retained.
   The marker remained readable without another grant.
3. Cleared only the audit package, selected the folder with the new shared
   picker, and read the marker immediately and after force-stop/relaunch.

Removed the audit package and marker. This checks persisted access and
the shared picker; desktop native dialogs were not exercised.
