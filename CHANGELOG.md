# Changelog

All notable changes to Hialyth are documented in this file.

## [0.7.1-beta.1] - 2026-12-25

- Added Screening Room player foundations: player tokens, dock, identity, control tiles, restyled play/pause button, timeline and cue rail, status overlay, and accent-aware track/speed controls.
- Added a dedicated non-interactive subtitle layer that reserves space for player chrome and the sidebar, and isolated overlay controls while the sidebar is open (P0-1).
- Fixed manga grid cards so the chapter action has its own layout area and saved progress remains fully visible at large text scales (P0-2).

## [0.7.0-beta.2] - 2026-12-24

- Fixed manga retry scan settling in automated tests.
- Aligned beta release metadata and master/develop sync.

## [0.7.0-beta.1] - 2026-12-24

- Updated baseline to Flutter 3.50.4, Dart 3.14, AGP 9.1.1, `material_ui`, and `flutter_riverpod` 3.5.0 (`Notifier` API migration).
- Added cooperative manga scan cancellation, volume/series grouping (`ComicInfo.xml`, cover selection, copy grouping, manual cover controls), and duplicate snapshot revalidation while preserving reading progress.
- Upgraded file pickers and shared persisted SAF directory selection across libraries.

## [0.6.0] - 2026-12-23

- Added local-first manga library and reader MVP with a dedicated Isar database (`manga.isar`), Android SAF support, CBZ/CBR/RAR archive support, content-hash duplicate detection, and optional Shikimori metadata.
- Completed Android M1–M10 reliability and UX pass: single-tap player entry, immediate resume when duration is known, safe collection dialog saves, scan progress/cancel/retry feedback, persistent search across layout changes, platform-appropriate folder actions, library drawer gesture priority and predictive Back, neutral low-saturation artwork handling and contrast fixes, and player scrub preview/cancel-restore/focus isolation.

## [0.5.0] - 2026-11-24

- Introduced pure-black artwork-led dark theme, collapsing mobile library header, left-half swipe navigation drawer, and draggable poster gesture on mobile details.
- Switched library folder scanning to manual-only refreshes.

## [0.4.0] - 2026-11-16

- Added signed Android split-APK release pipeline, SAF document access, mobile player controls, and reduced-motion support.

## [0.1.0] - 2026-11-10

- Initial desktop release (Windows and Linux) with local media scanning, Shikimori metadata, MediaKit playback, AniSkip OP/ED skipping, and collections.
