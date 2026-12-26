import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/dialogs/anime_dialogs.dart';
import 'package:nekaido_pre/presentation/anime_details/dialogs/edit_anime_dialog.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EditRepository extends Fake implements AnimeRepository {
  final edits = <(int, String, String)>[];
  Object? error;

  @override
  Future<void> editAnimeDetails(
    Anime snapshot,
    String title,
    String cover,
  ) async {
    if (error != null) throw error!;
    edits.add((snapshot.id, title, cover));
  }
}

Future<SharedPreferences> _prefs() async {
  SharedPreferences.setMockInitialValues({});
  return SharedPreferences.getInstance();
}

void main() {
  testWidgets(
    'shared edit dialog saves trimmed values and disposes controllers',
    (tester) async {
      final prefs = await _prefs();
      final repository = _EditRepository();
      final anime = Anime()
        ..id = 7
        ..title = 'Original'
        ..coverUrl = 'old.png';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            animeRepoProvider.overrideWithValue(repository),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Consumer(
              builder: (context, ref, _) => Scaffold(
                body: TextButton(
                  onPressed: () => AnimeDialogs.showEditDialog(
                    context,
                    ref,
                    anime,
                    Colors.teal,
                  ),
                  child: const Text('Open edit'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open edit'));
      await tester.pumpAndSettle();

      expect(find.byType(EditAnimeDialog), findsOneWidget);
      final state = tester.state<EditAnimeDialogState>(
        find.byType(EditAnimeDialog),
      );
      expect(state.titleController.text, 'Original');
      expect(state.coverController.text, 'old.png');

      await tester.enterText(find.byType(TextField).at(0), '  New title  ');
      await tester.enterText(find.byType(TextField).at(1), '  new.png  ');
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repository.edits, [(7, 'New title', 'new.png')]);
      expect(find.byType(EditAnimeDialog), findsNothing);
      expect(
        () => state.titleController.addListener(() {}),
        throwsFlutterError,
      );
      expect(
        () => state.coverController.addListener(() {}),
        throwsFlutterError,
      );
    },
  );

  testWidgets('edit dialog stays open and disposes controllers after failure', (
    tester,
  ) async {
    final prefs = await _prefs();
    final repository = _EditRepository()
      ..error = const DuplicateAnimeTitle('Taken');
    final anime = Anime()
      ..id = 8
      ..title = 'Original';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          animeRepoProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showEditAnimeDialog(context, anime),
                child: const Text('Open edit'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open edit'));
    await tester.pumpAndSettle();

    final state = tester.state<EditAnimeDialogState>(
      find.byType(EditAnimeDialog),
    );
    await tester.enterText(find.byType(TextField).at(0), 'Taken');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.byType(EditAnimeDialog), findsOneWidget);
    expect(
      find.text(
        'Unable to save. Check the title for duplicates and try again.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(EditAnimeDialog), findsNothing);
    expect(() => state.titleController.addListener(() {}), throwsFlutterError);
    expect(() => state.coverController.addListener(() {}), throwsFlutterError);
  });
}
