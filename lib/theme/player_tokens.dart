import 'package:material_ui/material_ui.dart';

import 'app_surfaces.dart';

/// Player-owned visual tokens from the Screening Room specification.
///
/// Keep shared theme values (`AppTheme`, `AppSurfaces`, `AppTypography`) and
/// `AppPalette.skipMarker` untouched; player chrome uses these roles instead
/// of embedding raw values in widgets.
abstract final class PlayerTokens {
  /// Primary disc rest fill; timeline thumb.
  static const Color ivory = AppSurfaces.contentPrimary;

  /// Glyph on the ivory disc; focus keyline.
  static const Color ink = AppSurfaces.base;

  /// OP/ED cue rail and its caps only; never status.
  static const Color cue = Color(0xFFE7C27A);

  /// Up-next card; opaque dock fallback via [GlassSurface].
  static const Color panel = AppSurfaces.overlay;

  /// Unplayed timeline and volume track.
  static const Color trackInactive = Color(0x47FFFFFF);

  /// Borders, card hairlines, drag handle.
  static const Color hairline = Color(0x24FFFFFF);

  /// Hover/focus tile fill.
  static const Color controlFill = Color(0x1FFFFFFF);

  /// Pressed tile fill.
  static const Color controlFillStrong = Color(0x33FFFFFF);

  /// Disabled secondary controls.
  static const Color disabledContent = Color(0x61F1F2F2);

  /// Desktop console max width.
  static const double dockMaxWidth = 1120;

  /// Timeline hit/paint heights.
  static const double timelineDesktopHeight = 32;
  static const double timelineMobileHeight = 48;

  /// Secondary control hit targets.
  static const double controlDesktopSize = 44;
  static const double controlTouchSize = 48;

  /// `PlayPauseButton` outer targets; visible disc is `size - 8`.
  static const double primaryDesktopSize = 48;
  static const double primaryMobileSize = 80;
  static const double primaryPipSize = 56;

  /// Mobile landscape YouTube-style center transport.
  static const double mobilePlaySize = 64;
  static const double mobilePlayIconSize = 36;
  static const double mobileStepSize = 48;
  static const double mobileStepIconSize = 26;
  static const Color mobileTransportFill = Color(0x59000000);
  static const Color mobileTransportPressedFill = Color(0x80000000);
  static const double mobileDisabledOpacity = 0.35;

  /// Mobile landscape timeline geometry and colors.
  static const Color mobileTrackInactive = Color(0x4DFFFFFF);
  static const double mobileTrackHeight = 3;
  static const double mobileThumbRadius = 6;
  static const double mobileThumbDraggingRadius = 9;
  static const double mobileSegmentGap = 2;

  /// Identity poster tiles.
  static const Size artworkDesktop = Size(40, 60);
  static const Size artworkMobile = Size(28, 42);

  /// Focus ring width.
  static const double focusRingWidth = 2;

  /// Cue rail geometry.
  static const double skipRailGap = 4;
  static const double skipRailHeight = 3;
  static const double skipRailInset = 4;

  /// Next-episode overlay geometry.
  static const double nextEpisodeCountdownSize = 120;
  static const double nextEpisodeRingStroke = 8;
  static const Size nextEpisodeButtonMinSize = Size(88, 48);
}
