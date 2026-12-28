import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/presentation/debug/showcase_console_screen.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';

class _ShowcaseRepository extends Fake implements AnimeRepository {
  final anime = <Anime>[];
  Object? saveError;
  Object? lookupError;
  Object? clearError;
  OperationOutcome<bool> deleteOutcome = const Applied(true);
  int clearCalls = 0;
  int deleteCalls = 0;

  @override
  Stream<List<Anime>> watchLibrary() => Stream.value(List<Anime>.of(anime));

  @override
  Future<void> saveAnime(Anime item) async {
    if (saveError case final error?) throw error;
    anime.add(item);
  }

  @override
  Future<Anime?> getAnimeByTitle(String title) async {
    if (lookupError case final error?) throw error;
    for (final item in anime) {
      if (item.title == title) return item;
    }
    return null;
  }

  @override
  Future<void> clearAll() async {
    clearCalls++;
    if (clearError case final error?) throw error;
    anime.clear();
  }

  @override
  Future<OperationOutcome<bool>> deleteAnime(int id) async {
    deleteCalls++;
    final outcome = deleteOutcome;
    if (outcome is OperationFailure) return outcome;
    anime.removeWhere((item) => item.id == id);
    return const Applied(true);
  }
}

Future<void> _pumpConsole(
  WidgetTester tester,
  _ShowcaseRepository repository,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1280, 960);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [animeRepoProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: const ShowcaseConsoleScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _ShowcaseRepository repository;
  const windowManager = MethodChannel('window_manager');

  setUp(() {
    repository = _ShowcaseRepository();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowManager, (call) async => false);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowManager, null);
  });

  testWidgets('console creates a custom fixture with a bundled poster', (
    tester,
  ) async {
    await _pumpConsole(tester, repository);

    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField).at(0), 'Demo feature title');
    await tester.enterText(find.byType(TextField).at(1), '8');
    await tester.enterText(find.byType(TextField).at(2), '2');
    await tester.tap(find.text('Add to demo library'));
    await tester.pumpAndSettle();

    expect(repository.anime, hasLength(1));
    expect(repository.anime.single.title, 'Demo feature title');
    expect(repository.anime.single.episodePaths, hasLength(8));
    expect(repository.anime.single.watchedEpisodes, hasLength(2));
    expect(
      repository.anime.single.coverUrl,
      'asset:assets/showcase/posters/violet.png',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed custom add keeps the draft and hides raw errors', (
    tester,
  ) async {
    repository.saveError = StateError('storage unavailable /private/path');
    await _pumpConsole(tester, repository);

    await tester.enterText(find.byType(TextField).at(0), 'Draft title');
    await tester.enterText(find.byType(TextField).at(1), '4');
    await tester.enterText(find.byType(TextField).at(2), '1');
    await tester.tap(find.text('Add to demo library'));
    await tester.pumpAndSettle();

    expect(find.text('Could not add anime.'), findsOneWidget);
    expect(find.textContaining('/private/path'), findsNothing);
    final titleField = tester.widget<TextField>(find.byType(TextField).at(0));
    expect(titleField.controller?.text, 'Draft title');
    repository.saveError = null;
    await tester.tap(find.text('Add to demo library'));
    await tester.pumpAndSettle();
    expect(repository.anime.single.title, 'Draft title');
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed sample set mutation has no success feedback', (
    tester,
  ) async {
    repository.lookupError = StateError('seed failed /private/path');
    await _pumpConsole(tester, repository);

    await tester.tap(find.text('Add sample set'));
    await tester.pumpAndSettle();

    expect(find.text('Could not add sample anime.'), findsOneWidget);
    expect(find.textContaining('/private/path'), findsNothing);
    expect(repository.anime, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed clear is reported and leaves the console usable', (
    tester,
  ) async {
    repository.anime.add(
      Anime()
        ..id = 1
        ..title = 'Demo title'
        ..status = AnimeStatus.watching
        ..episodePaths = ['/showcase/demo.mkv'],
    );
    repository.clearError = StateError('clear failed /private/path');
    await _pumpConsole(tester, repository);

    await tester.tap(find.text('Clear demo library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear demo data'));
    await tester.pumpAndSettle();

    expect(repository.clearCalls, 1);
    expect(find.text('Could not clear the Showcase library.'), findsOneWidget);
    expect(find.textContaining('/private/path'), findsNothing);
    expect(repository.anime.single.title, 'Demo title');
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed delete outcome leaves the title available', (
    tester,
  ) async {
    repository.anime.add(
      Anime()
        ..id = 7
        ..title = 'Demo title'
        ..status = AnimeStatus.watching
        ..episodePaths = ['/showcase/demo.mkv'],
    );
    repository.deleteOutcome = OperationFailure(
      OperationAttempt('mutation'),
      'delete',
      const WriteRejected(),
      StackTrace.current,
    );
    await _pumpConsole(tester, repository);

    await tester.ensureVisible(find.byTooltip('Remove demo title'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove demo title'));
    await tester.pumpAndSettle();

    expect(repository.deleteCalls, 1);
    expect(find.text('Could not remove demo title.'), findsOneWidget);
    expect(repository.anime.single.id, 7);
    expect(tester.takeException(), isNull);
  });

  testWidgets('picker failure is reported without escaping', (tester) async {
    await _pumpConsole(tester, repository);

    await tester.tap(find.byTooltip('Choose a local image'));
    await tester.pumpAndSettle();

    expect(find.text('Could not choose a local image.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
