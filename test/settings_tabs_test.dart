import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_typography.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _UnusedRepository extends Fake implements AnimeRepository {}

Future<void> _mountSettings(
  WidgetTester tester, {
  required Size size,
  required double textScale,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'pref_discord': false});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        animeRepoProvider.overrideWithValue(_UnusedRepository()),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const SettingsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Rect _viewport(WidgetTester tester) =>
    tester.getRect(find.byKey(const ValueKey('settings-tabs-strip')));

Rect _tab(WidgetTester tester, int index) =>
    tester.getRect(find.byKey(ValueKey('settings-tab-$index')));

void _expectTabFullyVisible(WidgetTester tester, int index) {
  final viewport = _viewport(tester);
  final tab = _tab(tester, index);
  expect(
    tab.left,
    greaterThanOrEqualTo(viewport.left - 0.5),
    reason: 'tab $index left ${tab.left} viewport ${viewport.left}',
  );
  expect(
    tab.right,
    lessThanOrEqualTo(viewport.right + 0.5),
    reason: 'tab $index right ${tab.right} viewport ${viewport.right}',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final width in [320.0, 360.0, 390.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets(
        'compact Settings tabs stay unclipped and scrollable at ${width.toInt()} x$scale',
        (tester) async {
          await _mountSettings(
            tester,
            size: Size(width, 800),
            textScale: scale,
          );

          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('settings-tabs-strip')),
            findsOneWidget,
          );
          _expectTabFullyVisible(tester, 0);
          expect(
            tester.getSize(find.byKey(const ValueKey('settings-tab-0'))).height,
            greaterThanOrEqualTo(48),
          );
          expect(
            find.byKey(const ValueKey('settings-tabs-fade-right')),
            findsOneWidget,
          );

          final before = tester
              .state<ScrollableState>(
                find.descendant(
                  of: find.byKey(const ValueKey('settings-tabs-strip')),
                  matching: find.byType(Scrollable),
                ),
              )
              .position
              .pixels;
          await tester.drag(
            find.byKey(const ValueKey('settings-tabs-strip')),
            const Offset(-180, 0),
          );
          await tester.pumpAndSettle();
          final after = tester
              .state<ScrollableState>(
                find.descendant(
                  of: find.byKey(const ValueKey('settings-tabs-strip')),
                  matching: find.byType(Scrollable),
                ),
              )
              .position
              .pixels;
          expect(after, greaterThan(before));
          expect(
            find.byKey(const ValueKey('settings-tabs-fade-left')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets(
    'when compact tabs fit, every label is fully visible without fade cues at 840x560',
    (tester) async {
      await _mountSettings(tester, size: const Size(840, 560), textScale: 1.0);

      final viewport = _viewport(tester);
      for (var i = 0; i < 5; i++) {
        final tab = _tab(tester, i);
        expect(tab.left, greaterThanOrEqualTo(viewport.left - 0.5));
        expect(tab.right, lessThanOrEqualTo(viewport.right + 0.5));
      }
      expect(
        find.byKey(const ValueKey('settings-tabs-fade-left')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('settings-tabs-fade-right')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('selecting another tab reveals it fully and updates content', (
    tester,
  ) async {
    await _mountSettings(tester, size: const Size(320, 800), textScale: 1.3);

    final viewport = _viewport(tester);
    final targetTab = _tab(tester, 1);
    expect(targetTab.left, lessThan(viewport.right));
    await tester.tapAt(Offset(viewport.right - 12, targetTab.center.dy));
    await tester.pumpAndSettle();
    _expectTabFullyVisible(tester, 1);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const ValueKey('settings-tab-1')))
          .selected,
      isTrue,
    );
    expect(find.text('Languages (Priority)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Bring the far-right tab into view and select it, then verify it remains
    // fully inside the viewport after the automatic reveal.
    final strip = find.byKey(const ValueKey('settings-tabs-strip'));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-tab-4')),
      120,
      scrollable: find
          .descendant(of: strip, matching: find.byType(Scrollable))
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-tab-4')));
    await tester.pumpAndSettle();
    _expectTabFullyVisible(tester, 4);
    expect(find.text('Danger Zone'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('section headers use the shared label tracking token', (
    tester,
  ) async {
    await _mountSettings(tester, size: const Size(390, 800), textScale: 1.0);

    final header = tester.widget<Text>(find.text('Accessibility'));
    expect(header.style?.letterSpacing, AppTypography.label.letterSpacing);
    expect(header.style?.fontSize, AppTypography.label.fontSize);
    expect(header.style?.fontWeight, FontWeight.w700);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected Settings tab is exposed to TalkBack as selected', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await _mountSettings(tester, size: const Size(390, 800), textScale: 1.0);
      expect(
        tester.getSemantics(find.byKey(const ValueKey('settings-tab-0'))),
        isSemantics(isSelected: true, isButton: true),
      );
      expect(
        tester.getSemantics(find.byKey(const ValueKey('settings-tab-1'))),
        isSemantics(isSelected: false, isButton: true),
      );
    } finally {
      semantics.dispose();
    }
  });
}
