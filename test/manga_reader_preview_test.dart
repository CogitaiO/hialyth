import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/manga_reader/manga_reader_preview.dart';
import 'package:nekaido_pre/presentation/manga_reader/reader_behavior.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _UnusedRepository extends Fake implements AnimeRepository {}

Widget _app(Widget home) => MaterialApp(
  theme: AppTheme.dark(),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

Future<void> _mode(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Reading mode'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(PopupMenuItem<ReadingMode>, label));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('opens the preview from Library settings and returns', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final channel =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const windowManager = MethodChannel('window_manager');
    channel.setMockMethodCallHandler(windowManager, (_) async => false);
    addTearDown(() => channel.setMockMethodCallHandler(windowManager, null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          animeRepoProvider.overrideWithValue(_UnusedRepository()),
        ],
        child: _app(const SettingsScreen()),
      ),
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manga reader preview'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('RTL swipes, taps and keys turn in the expected direction', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const MangaReaderPreview()));
    await tester.pumpAndSettle();

    await tester.fling(find.byType(PageView), const Offset(520, 0), 1100);
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);

    await tester.tapAt(const Offset(710, 300));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('1 / 6'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
  });

  testWidgets('keeps the active page through mode and size changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(const MangaReaderPreview()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('3 / 6'), findsOneWidget);

    await _mode(tester, 'Webtoon with gaps');
    expect(find.text('3 / 6'), findsOneWidget);
    await tester.fling(find.byType(ListView), const Offset(0, -350), 700);
    await tester.pumpAndSettle();
    expect(find.text('4 / 6'), findsOneWidget);

    tester.view.physicalSize = const Size(800, 390);
    await tester.pumpAndSettle();
    expect(find.text('4 / 6'), findsOneWidget);
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(find.text('5 / 6'), findsOneWidget);

    await _mode(tester, 'Vertical pages');
    expect(find.text('5 / 6'), findsOneWidget);
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 4);
    await tester.fling(find.byType(PageView), const Offset(0, -125), 1500);
    await tester.pumpAndSettle();
    expect(find.text('6 / 6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('double tap zooms without turning or hiding controls', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const MangaReaderPreview()));
    await tester.pumpAndSettle();

    Future<void> doubleTap() async {
      await tester.tapAt(const Offset(400, 250));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(const Offset(400, 250));
      await tester.pumpAndSettle();
    }

    double scale() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();

    await doubleTap();
    expect(scale(), greaterThan(1));
    expect(find.text('1 / 6'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(270, 0));
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);

    await doubleTap();
    expect(scale(), 1);
    await tester.tapAt(const Offset(400, 250));
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('1 / 6'), findsNothing);
  });
}
