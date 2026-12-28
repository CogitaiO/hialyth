import 'package:file_picker/file_picker.dart';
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

class _FakeFilePicker extends FilePickerPlatform {
  _FakeFilePicker({this.error});

  final Object? error;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (error != null) throw error!;
    return null;
  }
}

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

Future<void> _openEditor(
  WidgetTester tester, {
  required Anime anime,
  required _EditRepository repository,
}) async {
  final prefs = await _prefs();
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

  testWidgets('dismissed image picker leaves the dialog unchanged', (
    tester,
  ) async {
    final original = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = original);
    FilePickerPlatform.instance = _FakeFilePicker();

    final repository = _EditRepository();
    final anime = Anime()
      ..id = 9
      ..title = 'Original'
      ..coverUrl = 'old.png';
    await _openEditor(tester, anime: anime, repository: repository);
    final state = tester.state<EditAnimeDialogState>(
      find.byType(EditAnimeDialog),
    );

    await tester.tap(find.byTooltip('Select from computer'));
    await tester.pumpAndSettle();

    expect(state.coverController.text, 'old.png');
    expect(find.byType(EditAnimeDialog), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('throwing image picker reports a localized safe failure', (
    tester,
  ) async {
    final original = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = original);
    FilePickerPlatform.instance = _FakeFilePicker(
      error: StateError('chooser failed at /private/path'),
    );

    final repository = _EditRepository();
    final anime = Anime()
      ..id = 10
      ..title = 'Original'
      ..coverUrl = 'old.png';
    await _openEditor(tester, anime: anime, repository: repository);
    final state = tester.state<EditAnimeDialogState>(
      find.byType(EditAnimeDialog),
    );

    await tester.tap(find.byTooltip('Select from computer'));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not open the image picker. Try again.'),
      findsOneWidget,
    );
    expect(find.textContaining('private'), findsNothing);
    expect(state.coverController.text, 'old.png');
    expect(find.byType(EditAnimeDialog), findsOneWidget);
  });

  testWidgets('empty title is validated before persisting', (tester) async {
    final repository = _EditRepository();
    final anime = Anime()
      ..id = 11
      ..title = 'Original';
    await _openEditor(tester, anime: anime, repository: repository);

    await tester.enterText(find.byType(TextField).at(0), '   ');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(repository.edits, isEmpty);
    expect(find.text('Enter a title.'), findsOneWidget);
    expect(find.byType(EditAnimeDialog), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'Renamed');
    await tester.pump();
    expect(find.text('Enter a title.'), findsNothing);
  });

  testWidgets('persistence failure has a distinct localized message', (
    tester,
  ) async {
    final repository = _EditRepository()
      ..error = StateError('disk full at /private/path');
    final anime = Anime()
      ..id = 12
      ..title = 'Original';
    await _openEditor(tester, anime: anime, repository: repository);

    await tester.enterText(find.byType(TextField).at(0), 'Renamed');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Could not save the changes. Try again.'), findsOneWidget);
    expect(
      find.text(
        'Unable to save. Check the title for duplicates and try again.',
      ),
      findsNothing,
    );
    expect(find.textContaining('private'), findsNothing);
    expect(find.byType(EditAnimeDialog), findsOneWidget);
    repository.error = null;
    await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
    await tester.pumpAndSettle();
    expect(repository.edits, [(12, 'Renamed', '')]);
    expect(find.byType(EditAnimeDialog), findsNothing);
  });
}
