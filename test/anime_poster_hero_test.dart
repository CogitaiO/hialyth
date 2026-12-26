import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';
import 'package:nekaido_pre/widgets/media_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _HeroRepo extends Fake implements AnimeRepository {
  _HeroRepo(this.anime);

  final Anime anime;

  @override
  Stream<Anime?> watchAnimeById(int id) => Stream.value(anime);

  @override
  Stream<List<Anime>> watchLibrary() => Stream.value([anime]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'anime poster keeps rounded corners while returning from details',
    (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('window_manager'),
        (call) async => false,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          null,
        ),
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
      final prefs = await SharedPreferences.getInstance();
      final anime = Anime()
        ..id = 1
        ..title = 'Chainsaw Man'
        ..episodePaths = ['/show/1.mkv']
        ..watchedEpisodes = ['/show/1.mkv'];
      final repo = _HeroRepo(anime);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            animeRepoProvider.overrideWithValue(repo),
            animeDetailsProvider(anime.id)
                .overrideWith((ref) => Stream.value(anime)),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 160,
                  height: 340,
                  child: AnimeCard(anime: anime),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cardHero = tester.widget<Hero>(
        find.descendant(
          of: find.byType(AnimeCard),
          matching: find.byType(Hero),
        ),
      );
      expect(cardHero.flightShuttleBuilder, isNotNull);

      await tester.tap(find.byType(AnimeCard));
      await tester.pumpAndSettle();
      expect(find.byType(AnimeDetailsScreen), findsOneWidget);

      final detailsHero = tester.widget<Hero>(
        find.descendant(
          of: find.byType(AnimeDetailsScreen),
          matching: find.byType(Hero),
        ),
      );
      expect(detailsHero.flightShuttleBuilder, isNotNull);

      await tester.tap(find.byKey(const ValueKey('details-back')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final shuttle = find.byKey(const ValueKey('anime-poster-flight-shuttle'));
      expect(shuttle, findsOneWidget);
      final clip = tester.widget<ClipRRect>(shuttle);
      expect(clip.borderRadius, BorderRadius.circular(AppRadii.xl));

      await tester.pumpAndSettle();
      expect(find.byType(AnimeDetailsScreen), findsNothing);
      expect(find.byType(AnimeCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
