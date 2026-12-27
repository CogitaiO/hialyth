import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/details_progress.dart';
import 'package:nekaido_pre/widgets/metadata_tags.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('MetadataTag uses chip radius and 12 px label', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: Center(child: MetadataTag(label: 'Экшен')),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(find.text('Экшен'));
    expect(text.style?.fontSize, 12);
    final decoration =
        tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: find.byType(MetadataTag),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(AppRadii.chip));
  });

  testWidgets('DetailsProgress exposes one concise semantics value', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: SizedBox(
            width: 320,
            child: DetailsProgress(
              label: '1 / 2',
              percent: '50%',
              value: .5,
              progressKey: ValueKey('test-progress'),
              semanticsLabel: 'Progress',
            ),
          ),
        ),
      ),
    );
    final bar = find.byKey(const ValueKey('test-progress'));
    expect(bar, findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(bar).value, .5);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Progress')).value,
      '1 / 2, 50%',
    );
    expect(find.bySemanticsLabel('50%'), findsNothing);
    semantics.dispose();
  });
}
