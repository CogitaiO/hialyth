import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/player_tokens.dart';

double _contrastRatio(double a, double b) {
  final high = a > b ? a : b;
  final low = a > b ? b : a;
  return (high + .05) / (low + .05);
}

void main() {
  test('PlayerTokens define the Screening Room contract values', () {
    expect(PlayerTokens.ivory, AppSurfaces.contentPrimary);
    expect(PlayerTokens.ink, AppSurfaces.base);
    expect(PlayerTokens.cue, const Color(0xFFE7C27A));
    expect(PlayerTokens.panel, AppSurfaces.overlay);
    expect(PlayerTokens.trackInactive, const Color(0x47FFFFFF));
    expect(PlayerTokens.hairline, const Color(0x24FFFFFF));
    expect(PlayerTokens.controlFill, const Color(0x1FFFFFFF));
    expect(PlayerTokens.controlFillStrong, const Color(0x33FFFFFF));
    expect(PlayerTokens.disabledContent, const Color(0x61F1F2F2));
    expect(PlayerTokens.dockMaxWidth, 1120);
    expect(PlayerTokens.timelineDesktopHeight, 32);
    expect(PlayerTokens.timelineMobileHeight, 48);
    expect(PlayerTokens.controlDesktopSize, 44);
    expect(PlayerTokens.controlTouchSize, 48);
    expect(PlayerTokens.primaryDesktopSize, 48);
    expect(PlayerTokens.primaryMobileSize, 80);
    expect(PlayerTokens.primaryPipSize, 56);
    expect(PlayerTokens.artworkDesktop, const Size(40, 60));
    expect(PlayerTokens.artworkMobile, const Size(28, 42));
    expect(PlayerTokens.focusRingWidth, 2);
    expect(PlayerTokens.skipRailGap, 4);
    expect(PlayerTokens.skipRailHeight, 3);
    expect(PlayerTokens.skipRailInset, 4);
    expect(PlayerTokens.nextEpisodeCountdownSize, 120);
    expect(PlayerTokens.nextEpisodeRingStroke, 8);
    expect(PlayerTokens.nextEpisodeButtonMinSize, const Size(88, 48));
  });

  test('PlayerTokens keep readable ivory/ink and cue contrast', () {
    expect(
      _contrastRatio(
        PlayerTokens.ivory.computeLuminance(),
        PlayerTokens.ink.computeLuminance(),
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(
        PlayerTokens.cue.computeLuminance(),
        PlayerTokens.panel.computeLuminance(),
      ),
      greaterThanOrEqualTo(1.5),
    );
  });
}
