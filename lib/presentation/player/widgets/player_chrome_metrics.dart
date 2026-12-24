import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_breakpoints.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/player_tokens.dart';

/// Shared player chrome measurements used by both the overlays that draw the
/// controls and the subtitle layer that reserves space around them.
abstract final class PlayerChromeMetrics {
  static const double desktopDockHorizontalInset = 16;
  static const double desktopDockBottomInset = 16;
  static const double desktopSkipGap = 12;
  static const double desktopIdentityTopGap = 8;
  static const double desktopIdentityHorizontalInset = 24;
  static const double desktopIdentityMaxWidth = 560;
  static const double desktopGradientTopPadding = 64;
  static const double desktopGradientBottomPadding = 64;

  static const double mobileOuterVerticalPadding = 8;
  static const double mobileOuterHorizontalPaddingCompact = 8;
  static const double mobileOuterHorizontalPaddingWide = 28;
  static const double mobileBackGap = 8;
  static const double mobileSkipGap = 8;
  static const double mobileTimeLabelGap = 2;

  static const double dockInnerHorizontalPadding = 12;
  static const double dockInnerVerticalPadding = 8;

  static const double desktopTimelineGap = 4;
  static const double desktopControlRowHeight = PlayerTokens.primaryDesktopSize;
  static const double mobileTransportGapCompact = 32;
  static const double mobileTransportGapWide = 40;
  static const double mobileActionSlotSize = PlayerTokens.controlTouchSize;

  static const double skipButtonHeight = 48;
  static const double subtitleHorizontalPadding = 16;
  static const double subtitleTopGap = 8;
  static const double subtitleBottomGap = 8;

  static double sidebarWidthFor(double viewportWidth) => math.min(
    viewportWidth.clamp(0.0, double.infinity),
    AppBreakpoints.playerSidebarWidth,
  );

  static double desktopDockContentHeight() =>
      PlayerTokens.timelineDesktopHeight +
      desktopTimelineGap +
      desktopControlRowHeight;

  static double desktopBottomChromeHeight({required bool hasSkip}) {
    final dockHeight =
        dockInnerVerticalPadding * 2 + desktopDockContentHeight();
    return desktopDockBottomInset +
        dockHeight +
        (hasSkip ? desktopSkipGap + skipButtonHeight : 0);
  }

  static double desktopTopChromeHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final identityTextHeight =
        _lineHeight(AppTypography.label, scaler) +
        _lineHeight(AppTypography.titleLarge, scaler) * 2;
    final identityHeight = math.max(
      PlayerTokens.artworkDesktop.height,
      identityTextHeight.ceilToDouble(),
    );
    return AppBreakpoints.titleBarHeight +
        desktopIdentityTopGap +
        identityHeight;
  }

  static double mobileTopChromeHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final identityTextHeight =
        _lineHeight(AppTypography.label, scaler) +
        _lineHeight(AppTypography.title, scaler);
    final rowHeight = math.max(
      PlayerTokens.controlTouchSize,
      math.max(
        identityTextHeight.ceilToDouble(),
        PlayerTokens.artworkMobile.height,
      ),
    );
    return mobileOuterVerticalPadding + rowHeight;
  }

  static double mobileTimeLabelHeight(BuildContext context) =>
      _lineHeight(AppTypography.monoSmall, MediaQuery.textScalerOf(context));

  static double mobileBottomChromeHeight(
    BuildContext context, {
    required bool hasSkip,
  }) {
    final dockHeight =
        dockInnerVerticalPadding * 2 +
        mobileTimeLabelHeight(context) +
        mobileTimeLabelGap +
        PlayerTokens.timelineMobileHeight;
    return mobileOuterVerticalPadding +
        dockHeight +
        (hasSkip ? mobileSkipGap + skipButtonHeight : 0);
  }

  static double _lineHeight(TextStyle style, TextScaler scaler) {
    final fontSize = style.fontSize ?? 14;
    final height = style.height ?? 1;
    return (scaler.scale(fontSize) * height).ceilToDouble();
  }
}
