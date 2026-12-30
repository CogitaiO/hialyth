import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> tapMangaAction(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openMangaFolders(WidgetTester tester) async {
  await tapMangaAction(tester, 'library-menu-button');
  final destination = find.byKey(const ValueKey('manga-drawer-folders'));
  await tester.scrollUntilVisible(
    destination,
    160,
    scrollable: find
        .descendant(of: find.byType(Drawer), matching: find.byType(Scrollable))
        .last,
  );
  await tapMangaAction(tester, 'manga-drawer-folders');
}

Future<void> openMangaDetails(
  WidgetTester tester, {
  String title = 'Series',
}) async {
  final card = find.text(title).last;
  await tester.ensureVisible(card);
  await tester.pumpAndSettle();
  await tester.tap(card);
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('manga-details-read')), findsOneWidget);
}

Future<void> startReading(
  WidgetTester tester, {
  String title = 'Series',
}) async {
  await openMangaDetails(tester, title: title);
  await tapMangaAction(tester, 'manga-details-read');
}

Future<void> returnToLibrary(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  await tapMangaAction(tester, 'details-back');
}
