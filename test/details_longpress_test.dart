import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/theme/app_icons.dart';
import 'package:nekaido_pre/theme/app_surfaces.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/anime_artwork.dart';
import 'package:nekaido_pre/widgets/media_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _mountCard(
  WidgetTester tester,
  Anime anime, {
  Size size = const Size(390, 800),
  double textScale = 1.0,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 170, child: AnimeCard(anime: anime)),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Anime _anime() => Anime()
  ..id = 7
  ..title = 'A very long anime title that must wrap inside the action sheet'
  ..episodePaths = ['/anime/episode-01.mkv'];

void main() {
  testWidgets(
    'long pressing an anime card opens the shared cover action sheet',
    (tester) async {
      final anime = _anime();
      await _mountCard(tester, anime);

      await tester.longPress(find.byType(AnimeCard));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('media-action-sheet'));
      expect(sheet, findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('media-action-sheet-title')),
            )
            .data,
        anime.title,
      );
      expect(
        find.descendant(of: sheet, matching: find.byType(AnimeArtwork)),
        findsOneWidget,
      );
      for (final label in const [
        'Update from network',
        'Edit poster',
        'Add to collection',
        'Remove from library',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      final remove = find.byKey(const ValueKey('anime-action-remove'));
      expect(remove, findsOneWidget);
      expect(
        find.descendant(of: remove, matching: find.byIcon(AppIcons.delete)),
        findsOneWidget,
      );
      final removeLabel = tester.widget<Text>(
        find.descendant(of: remove, matching: find.text('Remove from library')),
      );
      expect(removeLabel.style?.color, AppSurfaces.danger);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('anime-action-edit')));
      await tester.pumpAndSettle();
      expect(find.text('Edit'), findsWidgets);
      expect(find.text('Remove from library'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'anime action sheet stays usable and scrollable at 320 dp x2 text',
    (tester) async {
      await _mountCard(
        tester,
        _anime(),
        size: const Size(320, 640),
        textScale: 2.0,
      );
      await tester.longPress(find.byType(AnimeCard));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('media-action-sheet'));
      expect(sheet, findsOneWidget);
      expect(tester.takeException(), isNull);
      final scrollable = find.descendant(
        of: find.descendant(of: sheet, matching: find.byType(ListView)),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('anime-action-remove')),
        80,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('anime-action-remove')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
