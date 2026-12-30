import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/dialogs/edit_anime_dialog.dart';
import 'package:nekaido_pre/providers/anime_metadata_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/widgets/media_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ActionRepository extends Fake implements AnimeRepository {
  final metadataUpdates = <(int, String?, String?, int?)>[];
  final edits = <(int, String, String)>[];

  @override
  Future<bool> applyMetadata(
    int id,
    MetadataDetails details, {
    Anime? expected,
    bool onlyIfMissing = false,
    bool replaceCover = false,
  }) async {
    metadataUpdates.add((
      id,
      details.coverUrl,
      details.description,
      details.malId,
    ));
    return true;
  }

  @override
  Future<void> editAnimeDetails(
    Anime snapshot,
    String title,
    String cover,
  ) async {
    edits.add((snapshot.id, title, cover));
  }
}

void main() {
  testWidgets(
    'card metadata sync uses the injected fetcher instead of a widget HTTP client',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repository = _ActionRepository();
      final requestedTitles = <String>[];
      final anime = Anime()
        ..id = 7
        ..title = 'Card Anime'
        ..coverUrl = 'old.png'
        ..episodePaths = ['/anime/01.mkv'];

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            animeRepoProvider.overrideWithValue(repository),
            animeMetadataFetcherProvider.overrideWithValue((
              title,
              request,
            ) async {
              requestedTitles.add(title);
              return MetadataDetails(
                title: title,
                source: 'shikimori',
                externalId: '42',
                coverUrl: 'new.png',
                description: 'Updated description',
                malId: 42,
              );
            }),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Center(
                child: SizedBox(width: 170, child: AnimeCard(anime: anime)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPress(find.byType(AnimeCard));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('anime-action-sync')));
      await tester.pumpAndSettle();

      expect(requestedTitles, ['Card Anime']);
      expect(repository.metadataUpdates, [
        (7, 'new.png', 'Updated description', 42),
      ]);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Data updated successfully!'), findsOneWidget);

      await tester.longPress(find.byType(AnimeCard));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('anime-action-edit')));
      await tester.pumpAndSettle();
      expect(find.byType(EditAnimeDialog), findsOneWidget);
      final state = tester.state<EditAnimeDialogState>(
        find.byType(EditAnimeDialog),
      );
      expect(state.titleController.text, 'Card Anime');
      expect(state.coverController.text, 'old.png');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(EditAnimeDialog), findsNothing);
    },
  );
}
