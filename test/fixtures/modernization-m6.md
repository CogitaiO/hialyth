# M6 — Material UI verification (2026-12-24)

Branch `refactor/material-ui` from `develop` (`d756ea3`). This is the
modernization plan's M6. The public roadmap tracks folder actions under the
same number.

## Migration audit

- [M3](modernization-m3.md) already migrated the two `MaterialApp` roots,
  themes, routes, generated localization delegates and test imports.
  `flutter gen-l10n` produced no diff. The only configured locale is English.
- `dart fix --dry-run --code=migrate_design_widgets` proposed one change.
  Applying it in a temporary copy replaced the `legacy` import in
  `settings_screen.dart` with a second import of `material_ui`. The picker
  regression test then failed with `No Material widget found` for both
  `DropdownButton<ColorLabelType>` and the hex `TextField`. Keep its transparent
  Flutter `Material` ancestor until `flutter_colorpicker` migrates.
  The [compatibility bridge](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui)
  supplies legacy theme and localization data.

## Regression coverage

- `test/media_library_shell_test.dart` mounts the production `MyApp` with
  test repositories, opens settings, the custom color dialog and the log
  viewer, and dispatches system Back after each overlay.
- The standalone failure app overflowed by 56 logical pixels at 640×320
  with 200% text. `SafeArea` and a centered scroll view keep the retry
  action reachable. The test verifies the localized heading and one retry
  callback without initializing the media engine or opening user databases.

## Host verification

- Flutter 3.50.4: `tool/mem_run.sh flutter analyze --no-pub` — no issues.
- `flutter test --no-pub test/media_library_shell_test.dart` — 10 passed.
- `tool/mem_run.sh flutter test --no-pub -j 2 --dart-define=MANGA_CBZ_FIXTURE_DIR=...`
  with temporary copies of both CBZ volumes and their duplicates — 416 passed,
  including the golden suite. No reference images changed.

## Android verification

Built an arm64 debug APK with `tool/mem_run.sh flutter build apk --debug
--no-pub --target-platform android-arm64` in a temporary copy with identical
`lib/` and an isolated application ID (`com.example.nekaido_pre.m6audit.debug`).
On Xiaomi `2311DRK48G`, verified cold launch, the network dialog, library
drawer, Settings → Custom color (RGB and hex), Advanced → Talker, system Back
from both overlays and settings, and switching to Manga via ADB UI hierarchy.
No fatal exception, critical UI error, missing Material or RenderFlex overflow
appeared in the process log. Removed the audit package. Startup failure was
simulated in the widget suite only.
