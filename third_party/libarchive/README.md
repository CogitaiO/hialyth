# libarchive (RAR4/RAR5 decoder)

Hialyth ships a stripped, minimal build of libarchive **3.8.9** (`libarchive.so`,
772 KB) for Android `arm64-v8a` in `android/app/src/main/jniLibs/arm64-v8a/`.
It provides the native RAR4/RAR5 decoder behind `MangaArchiveReader`; CBZ
archives are decoded in Dart with `package:archive`.

- Upstream: https://github.com/libarchive/libarchive
- License: BSD-2-Clause (see `COPYING`), GPLv3-compatible.
- Build: all optional compression/crypto/XML libraries disabled; RAR and RAR5
  format readers plus the `none` filter are compiled in. See
  `tool/build_libarchive_android.sh` for the exact CMake configuration.
- Desktop (Linux) uses the system `libarchive.so.13`; no desktop library is
  bundled.
