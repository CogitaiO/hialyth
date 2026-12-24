# M7 — cover decoding and caching

Branch `perf/image-pipeline` from M6 (`c794a72`). Updated
[cached_network_image](https://pub.dev/packages/cached_network_image/changelog)
from 3.4.1 to 4.1.2. The tests use `flutter_cache_manager` and `file` directly
to isolate disk writes from application data.

## Decode policy

Anime posters (including assets) and manga covers in the library and details
use `CoverImage`. Estimate the width of a 2:3 poster that covers the viewport,
apply DPR once, and round up to a 32-pixel bucket. Limit the decode box to
768×1536 and preserve the source ratio with `ResizeImagePolicy.fit`.
Extremely wide or tall artwork can be softer when cropped. High-density
displays may request larger decodes than the old fixed sizes.

`artworkSource` selects the same underlying source for the poster and its
48×72 palette sample. Disposing a palette request releases its listener and
prevents the result being written. A shared download can still finish.

## Measurements and tests

- `test/cover_image_test.dart` decodes a 720×1080 PNG with the old manga
  width and the new 54×76 list layout at DPR 3. Measured frame dimensions:
  360×540 → 192×288. At four bytes per pixel that is 777,600 → 221,184 bytes
  (−71.6%). This estimates one frame, not process RSS or GPU memory.
- The HTTP client is mocked. The real provider, decoder and temporary disk
  cache serve a synchronous memory hit and an offline disk hit from a single
  request. After evicting the resized provider and clearing the isolated disk
  cache, the offline request fails as expected. A controlled late frame
  cannot replace another title; returning to the cached cover displays it
  on the first frame.
- On the pinned SDK the [ResizeImage](https://api.flutter.dev/flutter/painting/ResizeImage-class.html)
  option is `useLogicalSize`. At 390×800, DPR 1/2/2.75/3 and zoom 1/2/3,
  all 12 logical-size keys match the existing physical-size keys. There is
  no reduction in decoded size for these cases. The reader keeps its current
  fractional zoom calculation, 8192-pixel cap and explicit eviction.

## Verification

- `tool/mem_run.sh flutter analyze --no-pub` — no issues.
- `tool/mem_run.sh flutter test --no-pub -j 2 --dart-define=MANGA_CBZ_FIXTURE_DIR=...`
  — 421 passed with temporary CBZ copies, including five cover pipeline tests.
- `tool/mem_run.sh flutter build apk --debug --no-pub --target-platform android-arm64`
  — built `app-debug.apk`. Device memory profiling and live HTTP were not run.
