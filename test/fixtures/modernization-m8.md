# M8 — Android document access (2026-12-24)

Branch `refactor/android-document-access` from `b8be4b2`.

## Contract

`DocumentAccess` owns `hialyth/android_documents`. The existing shared
`pickLibraryFolder` requests a persisted grant. `scan` returns only video name
and URI; `scanTree` batches child listings and metadata (relative path, type,
optional size and modification time) in one response. Both traverse the tree
breadth-first, with a visited set and the same persisted read check.

`exists` checks a document, `readBytes` opens loose images, and `materialize`
copies an archive into the existing cache. Cache pins, trimming and copies
remain serialized; playback checks use a separate worker. The player still
receives the original URI. `checkPermission` and explicit `releasePermission`
operate on an exact tree read grant. Removing a library folder never calls
release automatically. The two libraries can share a grant.

## Upgrade test

On Xiaomi 2311DRK48G, used two temporary ARM64 debug builds with the same
isolated `com.example.nekaido_pre.m8audit.debug` ID. An audit entrypoint
called the original two channels, saved tree and document URIs in preferences,
then used the unified channel after force-stop and `adb install -r`.
The picker opened only on first launch. The test tree contained copies of
two real CBZ volumes, their extracted image files, a RAR fixture and video
extension probes in two subdirectories. Both runs returned 533 entries,
6 video matches, a readable document, a 45,186,746-byte materialized archive
and a 64,643-byte page. The saved document URI matched after upgrade.
Explicitly releasing the audit grant made `checkPermission` false and the
next scan returned `document_access`. Removed the audit package and tree.

## Transport experiment

The temporary build exposed the same Kotlin `scanTree(tree, false)` through
a [JNIgen 1.0.0](https://pub.dev/packages/jnigen/versions/1.0.0) static
binding (`String` → `byte[]`). The JNI prototype encoded the map with
`StandardMessageCodec`, copied the byte array in bulk and decoded it in Dart.
MethodChannel used the normal worker; JNI ran synchronously on the calling
thread. Each Dart stopwatch covered the call through decoding. Compared the
full JSON results outside the timed interval. All matched.

Four warm-up pairs, then 20 measured pairs alternating which ran first:

| Transport | Median | p95 (nearest rank) |
|---|---:|---:|
| MethodChannel | 555 ms | 645 ms |
| JNIgen prototype | 682 ms | 849 ms |

JNI was faster in 8/20 pairs. This measures a full SAF scan on one device in
debug mode, including provider latency, scheduling and copies. It does not
isolate JNI overhead or measure direct file descriptor access. Keep the
asynchronous channel. No benchmark dependencies ship in the app.

## libarchive

Checked the 13 symbols referenced by `_LibArchiveBindings` against the
bundled ARM64 dynamic exports using `nm -D --defined-only`; all were present.
The RAR5 and UTF-8 entry points have optional lookups. A future
[ffigen](https://pub.dev/packages/ffigen) migration should restrict generation
to the used symbols, preserve optional lookup behavior and verify pointer-sized
types against target headers. Keep the native binary and build script for now.
Before moving to build hooks, pin the NDK and source checksum, use isolated
build directories, and compare clean builds and RAR fixtures. The existing
script selects the newest installed NDK and reuses a build directory.

## Host verification

- `tool/mem_run.sh flutter analyze --no-pub` — no issues.
- `tool/mem_run.sh flutter test --no-pub -j 2 --dart-define=MANGA_CBZ_FIXTURE_DIR=...`
  — 424 passed with temporary CBZ copies, including three shared contract tests.
- `tool/mem_run.sh flutter build apk --debug --no-pub --target-platform android-arm64`
  — built the standard application APK without the audit entrypoint.
