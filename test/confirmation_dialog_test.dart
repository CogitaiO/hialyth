import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/confirmation_dialog.dart';

void main() {
  for (final size in const [Size(320, 640), Size(640, 320)]) {
    testWidgets('confirmation with large text at $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final results = <bool?>[];
      final theme = AppTheme.artwork(const Color(0xff241343));
      final tokens = theme.extension<AppThemeExtension>()!;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  results.add(
                    await showDialog<bool>(
                      context: context,
                      builder: (_) => ConfirmationDialog(
                        title: 'Remove “Последняя станция · Last stop · 次の電車”?',
                        body: 'Files on disk are kept. ' * 10,
                        confirmLabel: 'Remove',
                        destructive: true,
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      Future<void> open() async {
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final label in ['Cancel', 'Remove']) {
          expect(find.text(label).hitTestable(), findsOneWidget);
        }
      }

      await open();
      final cancel = find.widgetWithText(TextButton, 'Cancel');
      final confirm = find.widgetWithText(FilledButton, 'Remove');
      expect(tester.getSize(cancel).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(confirm).height, greaterThanOrEqualTo(48));
      expect(
        tester.widget<TextButton>(cancel).style!.foregroundColor!.resolve({}),
        tokens.accentInk,
      );
      expect(
        tester
            .widget<FilledButton>(confirm)
            .style!
            .foregroundColor!
            .resolve({}),
        tokens.onAccentFor(tokens.danger),
      );
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      await open();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await open();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(results, [false, null, true]);
    });
  }
}
