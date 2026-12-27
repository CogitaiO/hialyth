import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/anime_details/anime_details_screen.dart';
import 'package:nekaido_pre/presentation/anime_details/dialogs/anime_dialogs.dart';
import 'package:nekaido_pre/presentation/anime_details/dialogs/collection_dialog.dart';
import 'package:nekaido_pre/presentation/anime_details/widgets/right_info_panel.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/theme/app_motion.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:nekaido_pre/theme/app_theme_extension.dart';

class _Repository extends Fake implements AnimeRepository {
  final saved = <String>[];
  Completer<void>? pending;
  Duration? saveDelay;
  bool fail = false;

  @override
  Future<OperationOutcome<bool>> addToCollection(int id, String name) async {
    saved.add(name);
    if (fail) throw StateError('Save failed');
    await pending?.future;
    if (saveDelay != null) {
      await Future<void>.delayed(saveDelay!);
    }
    return const Applied(true);
  }
}

class _RouteLog extends NavigatorObserver {
  final pushes = <Route<dynamic>>[];
  final pops = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pops.add(route);
  }
}

void main() {
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      (call) async => false,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('hialyth/android_documents'),
      (call) async => true,
    );
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('window_manager'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('hialyth/android_documents'),
      null,
    );
  });

  Future<_RouteLog> mount(
    WidgetTester tester,
    _Repository repository, {
    List<String> collections = const [],
    bool details = false,
    Color? artwork,
    Size size = const Size(390, 800),
    double textScale = 1,
    List<String> episodes = const [],
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final anime = Anime()
      ..id = 1
      ..title = 'Example'
      ..episodePaths = episodes;
    final observer = _RouteLog();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          animeRepoProvider.overrideWithValue(repository),
          allCollectionsProvider.overrideWithValue(collections),
          animeDetailsProvider(1).overrideWith((ref) => Stream.value(anime)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [observer],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: details
              ? Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.of(context).push(
                        AppMotion.pageRoute<void>(
                          context,
                          builder: (_) => const AnimeDetailsScreen(
                            animeId: 1,
                            heroTag: 'test',
                          ),
                        ),
                      ),
                      child: const Text('Open details'),
                    ),
                  ),
                )
              : Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => TextButton(
                      onPressed: () => AnimeDialogs.showCollectionDialog(
                        context,
                        ref,
                        anime,
                        artwork ?? Theme.of(context).colorScheme.primary,
                      ),
                      child: const Text('Open'),
                    ),
                  ),
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (details) {
      await tester.tap(find.text('Open details'));
      await tester.pumpAndSettle();
    }
    return observer;
  }

  final field = find.byKey(const ValueKey('collection-name'));
  final save = find.byKey(const ValueKey('collection-save'));

  ScrollPosition detailsScroll(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(
          of: find.byType(RightInfoPanel),
          matching: find.byType(Scrollable),
        ),
      )
      .position;

  testWidgets('Cancel stays readable on a dark artwork dialog', (tester) async {
    await mount(tester, _Repository(), artwork: const Color(0xFF564496));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final label = find.text('Cancel');
    final ink = DefaultTextStyle.of(tester.element(label)).style.color!;
    final surface = tester
        .widget<AlertDialog>(find.byType(AlertDialog))
        .backgroundColor!;
    expect(
      (ink.computeLuminance() + .05) / (surface.computeLuminance() + .05),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('collection dialog inherits the shared corner radius', (
    tester,
  ) async {
    await mount(tester, _Repository());
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    final shape =
        tester.widget<AlertDialog>(dialog).shape ??
        Theme.of(tester.element(dialog)).dialogTheme.shape;
    expect(
      (shape as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(AppRadii.dialog),
    );
  });

  testWidgets('keyboard focus waits until the dialog entrance completes', (
    tester,
  ) async {
    await mount(tester, _Repository());
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large collection lists are lazy and fit above the keyboard', (
    tester,
  ) async {
    final repository = _Repository();
    await mount(
      tester,
      repository,
      collections: List.generate(1000, (i) => 'Collection $i'),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile).evaluate().length, lessThan(20));
    expect(find.text('Collection 999'), findsNothing);
    expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
    await tester.tap(find.text('Collection 0'));
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    final selectedOption = find.byKey(
      const ValueKey('collection-option-Collection 0'),
    );
    expect(tester.widget<ListTile>(selectedOption).selected, isTrue);
    expect(
      find.byKey(const ValueKey('collection-selected-Collection 0')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: save, matching: find.text('Add')),
      findsOneWidget,
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(save.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.saved, ['Collection 0']);
  });

  testWidgets(
    'new-name creation and existing selection are visually separated and labelled',
    (tester) async {
      final repository = _Repository();
      await mount(
        tester,
        repository,
        collections: const ['Favourites', 'Later'],
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
      expect(
        find.descendant(of: save, matching: find.text('Create')),
        findsOneWidget,
      );

      await tester.enterText(field, '   ');
      await tester.pump();
      expect(tester.widget<ElevatedButton>(save).onPressed, isNull);

      await tester.enterText(field, 'Road Trip');
      await tester.pump();
      expect(tester.widget<ElevatedButton>(save).onPressed, isNotNull);
      expect(
        find.descendant(of: save, matching: find.text('Create')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('collection-selected-Favourites')),
        findsNothing,
      );

      final favourites = find.byKey(
        const ValueKey('collection-option-Favourites'),
      );
      final later = find.byKey(const ValueKey('collection-option-Later'));
      final laterMaterial = tester.widget<Material>(
        find.ancestor(of: later, matching: find.byType(Material)).first,
      );
      await tester.tap(favourites);
      await tester.pump();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(tester.widget<ListTile>(favourites).selected, isTrue);
      expect(tester.widget<ListTile>(later).selected, isFalse);
      expect(
        find.byKey(const ValueKey('collection-selected-Favourites')),
        findsOneWidget,
      );
      final selectedMaterial = tester.widget<Material>(
        find.ancestor(of: favourites, matching: find.byType(Material)).first,
      );
      expect(selectedMaterial.color, isNot(laterMaterial.color));
      expect(
        find.descendant(of: save, matching: find.text('Add')),
        findsOneWidget,
      );

      await tester.enterText(field, 'Other');
      await tester.pump();
      expect(tester.widget<ListTile>(favourites).selected, isFalse);
      expect(
        find.byKey(const ValueKey('collection-selected-Favourites')),
        findsNothing,
      );
      expect(
        find.descendant(of: save, matching: find.text('Create')),
        findsOneWidget,
      );

      await tester.tap(later);
      await tester.pump();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(tester.widget<ListTile>(favourites).selected, isFalse);
      expect(tester.widget<ListTile>(later).selected, isTrue);
      expect(
        find.descendant(of: save, matching: find.text('Add')),
        findsOneWidget,
      );
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repository.saved, ['Later']);
      expect(find.byType(CollectionDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed save of a chosen collection keeps the selection', (
    tester,
  ) async {
    final repository = _Repository()..fail = true;
    await mount(tester, repository, collections: const ['Favourites']);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final option = find.byKey(const ValueKey('collection-option-Favourites'));
    await tester.tap(option);
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(find.byType(CollectionDialog), findsOneWidget);
    expect(tester.widget<ListTile>(option).selected, isTrue);
    expect(
      find.byKey(const ValueKey('collection-selected-Favourites')),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(field).decoration!.errorText, isNotNull);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);

    repository.fail = false;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.saved, ['Favourites', 'Favourites']);
    expect(find.byType(CollectionDialog), findsNothing);
  });

  testWidgets('save trims the name and prevents overlapping submissions', (
    tester,
  ) async {
    final repository = _Repository()..pending = Completer<void>();
    await mount(tester, repository);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
    await tester.enterText(field, '  Favourites  ');
    await tester.pump();
    final submit = tester.widget<ElevatedButton>(save).onPressed!;
    submit();
    submit();
    await tester.pump();
    expect(repository.saved, ['Favourites']);
    expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
    repository.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CollectionDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed saves retain the name and allow retry', (tester) async {
    final repository = _Repository()..fail = true;
    await mount(tester, repository);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(field, 'Favourites');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).decoration!.errorText, isNotNull);
    expect(tester.widget<TextField>(field).controller!.text, 'Favourites');
    repository.fail = false;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.saved, ['Favourites', 'Favourites']);
    expect(find.byType(CollectionDialog), findsNothing);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionDialog), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
  });

  testWidgets('keyboard insets do not relayout the details behind the dialog', (
    tester,
  ) async {
    await mount(tester, _Repository(), details: true);
    final before = tester.getSize(find.byType(RightInfoPanel));
    await tester.tap(find.byTooltip('Collection'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(RightInfoPanel)), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back and scrim dismiss an idle dialog without leaving details', (
    tester,
  ) async {
    final observer = await mount(tester, _Repository(), details: true);
    final detailsRoute = observer.pushes[1];

    await tester.tap(find.byTooltip('Collection'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionDialog), findsOneWidget);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(CollectionDialog), findsNothing);
    expect(detailsRoute.isCurrent, isTrue);
    expect(find.byType(AnimeDetailsScreen), findsOneWidget);
    expect(observer.pops.whereType<PageRoute<dynamic>>(), isEmpty);

    await tester.tap(find.byTooltip('Collection'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionDialog), findsOneWidget);
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionDialog), findsNothing);
    expect(detailsRoute.isCurrent, isTrue);
    expect(find.byType(AnimeDetailsScreen), findsOneWidget);
    expect(observer.pops.whereType<PageRoute<dynamic>>(), isEmpty);
  });

  testWidgets(
    'a held save keeps the dialog and details intact through Done, Add, scrim and Back',
    (tester) async {
      final repository = _Repository()
        ..saveDelay = const Duration(milliseconds: 500);
      final observer = await mount(
        tester,
        repository,
        collections: List.generate(1000, (i) => 'Collection $i'),
        details: true,
        episodes: List.generate(
          12,
          (i) => 'content://audit/document/orbit-${i + 1}.mp4',
        ),
      );
      final scroll = detailsScroll(tester);
      scroll.jumpTo(80);
      await tester.pumpAndSettle();
      final geometry = tester.getRect(find.byType(RightInfoPanel));
      expect(scroll.pixels, 80);
      final detailsRoute = observer.pushes[1];

      await tester.tap(find.byTooltip('Collection'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(save.hitTestable(), findsOneWidget);

      await tester.enterText(field, '  Favourites  ');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(repository.saved, ['Favourites']);
      expect(find.byType(CollectionDialog), findsOneWidget);
      expect(tester.widget<ElevatedButton>(save).onPressed, isNull);

      await tester.tap(save, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(const Offset(4, 4));
      await tester.pump(const Duration(milliseconds: 100));
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(CollectionDialog), findsOneWidget);
      expect(find.byType(AnimeDetailsScreen), findsOneWidget);
      expect(detailsRoute.isActive, isTrue);
      expect(observer.pops, isEmpty);
      expect(repository.saved, ['Favourites']);

      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();

      expect(find.byType(CollectionDialog), findsNothing);
      expect(find.byType(AnimeDetailsScreen), findsOneWidget);
      expect(detailsRoute.isCurrent, isTrue);
      expect(repository.saved, ['Favourites']);
      expect(observer.pops, hasLength(1));
      expect(observer.pops.single, isNot(isA<PageRoute<dynamic>>()));
      expect(observer.pops.whereType<PageRoute<dynamic>>(), isEmpty);
      expect(tester.getRect(find.byType(RightInfoPanel)), geometry);
      expect(detailsScroll(tester).pixels, 80);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'small landscape with keyboard and large text keeps Add and Cancel reachable',
    (tester) async {
      final repository = _Repository();
      await mount(
        tester,
        repository,
        collections: List.generate(1000, (i) => 'Collection $i'),
        size: const Size(800, 360),
        textScale: 1.3,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      final dialogScroll = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(SingleChildScrollView),
      );
      expect(dialogScroll, findsOneWidget);
      final outerScroll = tester.state<ScrollableState>(
        find
            .ancestor(
              of: find.text('Collection').first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(outerScroll.position.maxScrollExtent, greaterThan(0));
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      expect(save.hitTestable(), findsOneWidget);

      await tester.drag(dialogScroll, const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(outerScroll.position.pixels, greaterThan(0));
      expect(field.hitTestable(), findsOneWidget);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      expect(save.hitTestable(), findsOneWidget);

      await tester.enterText(field, 'Favourites');
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repository.saved, ['Favourites']);
      expect(find.byType(CollectionDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'compact landscape with keyboard selects an existing collection and confirms',
    (tester) async {
      final repository = _Repository();
      await mount(
        tester,
        repository,
        collections: List.generate(1000, (i) => 'Collection $i'),
        size: const Size(800, 360),
        textScale: 1.3,
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      expect(tester.widget<ElevatedButton>(save).onPressed, isNull);
      final dialogScroll = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(SingleChildScrollView),
      );
      for (
        var i = 0;
        i < 4 && find.text('Collection 0').hitTestable().evaluate().isEmpty;
        i++
      ) {
        await tester.drag(dialogScroll, const Offset(0, -80));
        await tester.pumpAndSettle();
      }
      expect(find.text('Collection 0').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Collection 0'));
      await tester.pump();
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(
        find.byKey(const ValueKey('collection-selected-Collection 0')),
        findsOneWidget,
      );
      expect(save.hitTestable(), findsOneWidget);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repository.saved, ['Collection 0']);
      expect(find.byType(CollectionDialog), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
