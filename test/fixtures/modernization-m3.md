# M3 — Flutter 3.50.4, Android & Material UI (2026-12-24)

Branched `chore/flutter-3-50` from `chore/dependency-maintenance` (`2c35735`).

## Summary of changes

- **SDK and CI:** Added `.fvmrc` pinning Flutter `3.50.4` (Dart `3.14.4`),
  gitignored `.fvm/`, switched `.github/workflows/android-ci.yml` and
  `release-android.yml` to `flutter-version-file: .fvmrc`, updated `README.md` /
  `README.ru.md`, and raised `pubspec.yaml` constraints to `sdk: '>=3.13.0 <4.0.0'`
  and `flutter: '>=3.50.4'`. Installed Flutter `3.50.4` locally in
  `~/flutter-sdk-3.50.4` (linked via `.fvm/flutter_sdk`) while leaving the older
  `~/flutter-sdk` untouched because its local `stable` branch had diverged.
- **Android Gradle & Built-in Kotlin:** Bumped AGP from `9.1.0` to `9.1.1` (the
  hard minimum enforced by Flutter `3.50.4`). Upgraded transitive
  `shared_preferences_android` from `2.4.23` to `2.4.28` and enabled
  `android.builtInKotlin=true` in `android/gradle.properties`, eliminating the
  KGP deprecation warning. Kept `android.newDsl=false` because Flutter `3.50.4`
  still re-adds it via `DisableNewDslMigration` and `android_file_picker`
  documents `flutter/flutter#180137` as still open. Kept Gradle `9.3.1` and
  NDK `28.2.13676358` unchanged.
- **Material UI migration (brought forward from M6):** Added `material_ui: ^1.14.0`
  to `pubspec.yaml`, ran `dart fix --apply --code=migrate_design_widgets` across
  88 files, applied `dart fix --apply --code=prefer_initializing_formals` (25
  fixes across 7 files), and added targeted `MaterialUiCompatibilityBridge`
  wrappers (plus a transparent legacy `Material` wrapper around `ColorPicker`)
  for `flutter_colorpicker`, `talker_flutter`, and `media_kit_video` until those
  packages migrate to `package:material_ui`.

## Host verification (`bbe8dbd`)

- `python3 -m unittest discover -s tool -p 'test_*.py'` — 11 passed.
- `tool/mem_run.sh flutter analyze --no-pub` — 0 issues.
- `tool/mem_run.sh flutter test --no-pub -j 2 --dart-define=MANGA_CBZ_FIXTURE_DIR=...`
  (temporary copies of the M1.1 archives) — **409 passed**, 0 skipped,
  including all golden tests (`design_system_gallery_golden_test.dart`) with no
  golden diffs.
- `tool/mem_run.sh flutter build apk --debug --no-pub --target-platform android-arm64` — built `app-debug.apk`.
- `tool/mem_run.sh flutter build apk --release --split-per-abi --no-pub` (signed
  with a disposable temporary keystore via `ANDROID_KEYSTORE_*`, deleted after
  verification):
  - `arm64-v8a` (`38.4 MB`): `libapp.so`, `libarchive.so`, `libdartjni.so`,
    `libdatastore_shared_counter.so`, `libflutter.so`, `libisar.so`,
    `libmediakitandroidhelper.so`, `libmpv.so`.
  - `armeabi-v7a` (`34.8 MB`) and `x86_64` (`42.5 MB`): same runtime libraries
    except no `libarchive.so`; `MangaLibArchive` fails closed with
    `MangaArchiveException` when `libarchive.so` is absent on those ABIs.

## Android device upgrade check

On Xiaomi `2311DRK48G` (Android 16, `arm64-v8a`), installed an isolated audit
package (`com.example.nekaido_pre.m3audit.debug`) before M3, granted persisted
SAF access to a disposable folder containing `Vol 1.cbz`, `Vol 2.cbr`, and
`Orbit Audit - 01.mp4`, and seeded Anime Isar (`M3` @ `17000 ms`), Manga Isar
(`archive:Vol 2.cbr` page `1`), and `SharedPreferences` (`manga_reader_mode = pagedLtr`).

Upgraded the same package in place (`adb install -r`) to the Flutter `3.50.4` /
AGP `9.1.1` / `builtInKotlin=true` / `material_ui` build:

- Persisted SAF grant remained readable without re-prompting (`M3 SAF=3 warnings=[]`).
- Both Isar databases and preferences survived (`anime=M3:17000`,
  `manga=archive:Vol 2.cbr:1`, `mode=pagedLtr`).
- CBZ (`Vol 1 bytes=3485`), CBR via `libarchive.so` (`Vol 2 bytes=3472`), and
  MediaKit playback (`duration=0:00:45.000000`, `playback=0:00:00.433333`,
  `VideoOutput.Resize`) succeeded.
- Also upgraded in place to `-t lib/main.dart` and verified clean startup with no
  Flutter exceptions in `logcat`, then uninstalled the audit package and deleted
  the temporary folder.
