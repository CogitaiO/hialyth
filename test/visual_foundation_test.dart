import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_palette.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/app_back_button.dart';
import 'package:nekaido_pre/widgets/current_row_highlight.dart';
import 'package:nekaido_pre/widgets/expandable_description.dart';

double _contrast(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

void main() {
  testWidgets('AppBackButton uses a 48 dp target, shared glyph and tooltip', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Center(child: AppBackButton(onPressed: () => taps++)),
        ),
      ),
    );
    final button = find.byType(AppBackButton);
    expect(tester.getSize(button), const Size(48, 48));
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(
      find.descendant(of: button, matching: find.byIcon(AppIcons.back)),
      findsOneWidget,
    );
    await tester.tap(button);
    expect(taps, 1);
  });

  testWidgets(
    'CurrentRowHighlight marks selection with tone, side bar and semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _app(
            const Scaffold(
              body: CurrentRowHighlight(
                child: ListTile(title: Text('Current row')),
              ),
            ),
          ),
        );
        expect(find.byKey(const ValueKey('current-row-bar')), findsOneWidget);
        expect(
          tester.getSemantics(find.byType(CurrentRowHighlight)),
          isSemantics(isSelected: true),
        );

        await tester.pumpWidget(
          _app(
            const Scaffold(
              body: CurrentRowHighlight(
                selected: false,
                child: ListTile(title: Text('Other row')),
              ),
            ),
          ),
        );
        expect(find.byKey(const ValueKey('current-row-bar')), findsNothing);
      } finally {
        semantics.dispose();
      }
    },
  );

  test('selected row surface keeps primary text contrast above 4.5:1', () {
    const tokens = AppThemeExtension.dark();
    for (final accent in [
      AppPalette.fallbackAccent,
      ...AppPalette.accentPresets.where(
        (color) =>
            color == const Color(0xFFFBBF24) ||
            color == const Color(0xFF4ADE80) ||
            color == const Color(0xFF60A5FA) ||
            color == const Color(0xFFFEF9C3),
      ),
    ]) {
      final surface = AppSurfaces.controlSurface(accent, tokens.container);
      expect(
        _contrast(tokens.textPrimary, surface),
        greaterThanOrEqualTo(4.5),
        reason: 'Primary text on accent $accent',
      );
      expect(
        _contrast(AppSurfaces.accentInk(accent), surface),
        greaterThanOrEqualTo(4.5),
        reason: 'Accent ink on accent $accent',
      );
      expect(
        _contrast(tokens.textSecondary, surface),
        greaterThanOrEqualTo(4.5),
        reason: 'Secondary text on accent $accent',
      );
    }
  });

  testWidgets('description toggle follows line count, width and text scale', (
    tester,
  ) async {
    Future<void> show(String text, Size size, {double scale = 1}) async {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: size,
                disableAnimations: true,
                textScaler: TextScaler.linear(scale),
              ),
              child: SingleChildScrollView(
                child: ExpandableDescription(
                  text: text,
                  collapsedLines: 2,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const portrait = Size(320, 640);
    const landscape = Size(640, 320);
    for (final text in ['', 'Short', 'One\nTwo']) {
      await show(text, portrait);
      expect(find.byType(TextButton), findsNothing);
    }
    const wrapped = '1234567890 1234567890 1234567890';
    await show(wrapped, portrait);
    expect(find.text('Read more'), findsOneWidget);
    await show(wrapped, landscape);
    expect(find.byType(TextButton), findsNothing);
    await show(wrapped, landscape, scale: 2);
    expect(find.text('Read more'), findsOneWidget);
    await tester.tap(find.text('Read more'));
    await tester.pumpAndSettle();
    expect(find.text('Show less'), findsOneWidget);
    await show('One\nДва\n三', portrait);
    expect(find.text('Read more'), findsOneWidget);
    expect(find.text('Show less'), findsNothing);
  });

  testWidgets('ExpandableDescription toggles with a 48 dp control', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final longText =
        'Длинное описание произведения с японским текстом 日本語 и '
            'повторяющимся текстом, чтобы строка занимала много места и '
            'переносилась без горизонтального переполнения. ' *
        4;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(
                  width: 320,
                  child: ExpandableDescription(
                    text: longText,
                    accentColor: AppPalette.fallbackAccent,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final collapsed = tester.widget<Text>(find.text(longText));
    expect(collapsed.maxLines, 4);
    final toggle = find.text('Read more');
    expect(toggle, findsOneWidget);
    expect(
      tester
          .getSize(find.ancestor(of: toggle, matching: find.byType(TextButton)))
          .height,
      greaterThanOrEqualTo(48),
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final expanded = tester.widget<Text>(find.text(longText));
    expect(expanded.maxLines, isNull);
    expect(find.text('Show less'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('chapter icon is a dedicated book glyph, not the player playlist', () {
    expect(AppIcons.chapters, isNot(AppIcons.playlist));
  });
}
