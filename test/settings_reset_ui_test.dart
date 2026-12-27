import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/app_data_reset_service.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/app_data_reset_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _UnusedAnimeRepository extends Fake implements AnimeRepository {}

class _FakeResetService extends Fake implements AppDataResetService {
  int cacheClears = 0;
  int animeRemovals = 0;
  int mangaRemovals = 0;
  int allSettingsResets = 0;
  int fullResets = 0;
  final categories = <PreferenceCategory>[];
  final clearCacheSteps = <Set<ResetStep>?>[];
  OperationOutcome<ResetProgress>? nextClearCacheOutcome;
  Completer<void>? clearCacheGate;
  Future<void> Function()? beforeClearCache;

  static OperationOutcome<ResetProgress> _applied(ResetStep step) =>
      Applied(ResetProgress(applied: {step}, remaining: const {}));

  @override
  Future<OperationOutcome<ResetProgress>> clearCache({
    Set<ResetStep>? steps,
  }) async {
    cacheClears++;
    clearCacheSteps.add(steps);
    final gate = clearCacheGate;
    if (gate != null) await gate.future;
    await beforeClearCache?.call();
    return nextClearCacheOutcome ?? _applied(ResetStep.covers);
  }

  @override
  Future<OperationOutcome<ResetProgress>> removeAnimeLibrary({
    Set<ResetStep>? steps,
  }) async {
    animeRemovals++;
    return _applied(ResetStep.animeLibrary);
  }

  @override
  Future<OperationOutcome<ResetProgress>> removeMangaLibrary({
    Set<ResetStep>? steps,
  }) async {
    mangaRemovals++;
    return _applied(ResetStep.mangaLibrary);
  }

  @override
  Future<OperationOutcome<ResetProgress>> resetSettings(
    PreferenceCategory category,
  ) async {
    categories.add(category);
    return _applied(ResetStep.settings);
  }

  @override
  Future<OperationOutcome<ResetProgress>> resetAllSettings() async {
    allSettingsResets++;
    return _applied(ResetStep.settings);
  }

  @override
  Future<OperationOutcome<ResetProgress>> resetApplicationData({
    Set<ResetStep>? steps,
  }) async {
    fullResets++;
    return _applied(ResetStep.preferences);
  }
}

Future<({Widget widget, _FakeResetService service, Directory coverDir})> _mount(
  WidgetTester tester,
) async {
  SharedPreferences.setMockInitialValues({'pref_color': 0xFF123456});
  final prefs = await SharedPreferences.getInstance();
  final coverDir = Directory.systemTemp.createTempSync('hialyth_reset_ui_');
  addTearDown(() => coverDir.deleteSync(recursive: true));
  final service = _FakeResetService();
  final widget = ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      animeRepoProvider.overrideWithValue(_UnusedAnimeRepository()),
      mangaRepoProvider.overrideWithValue(MemoryMangaRepository()),
      mangaCoverDirectoryProvider.overrideWithValue(coverDir),
      appDataResetServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const SettingsScreen(),
    ),
  );
  return (widget: widget, service: service, coverDir: coverDir);
}

Future<void> _openAdvanced(WidgetTester tester) async {
  await tester.tap(find.text('Advanced'));
  await tester.pumpAndSettle();
}

Future<void> _ensureVisible(WidgetTester tester, Finder finder) async {
  final scrollable = find.byType(Scrollable).last;
  await tester.scrollUntilVisible(finder, 120, scrollable: scrollable);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async =>
              [
                'isMaximized',
                'isFullScreen',
                'isAlwaysOnTop',
              ].contains(call.method)
              ? false
              : null,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null);
  });

  testWidgets('danger zone exposes scoped cache and category reset actions', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final mounted = await _mount(tester);
    await tester.pumpWidget(mounted.widget);
    await tester.pumpAndSettle();
    await _openAdvanced(tester);

    await tester.tap(find.byKey(const ValueKey('clear-cache-action')));
    await tester.pumpAndSettle();
    expect(find.text('Clear cached files?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('clear-cache-submit')));
    await tester.pumpAndSettle();
    expect(mounted.service.cacheClears, 1);

    await _ensureVisible(
      tester,
      find.byKey(const ValueKey('reset-appearance-action')),
    );
    await tester.tap(find.byKey(const ValueKey('reset-appearance-action')));
    await tester.pumpAndSettle();
    expect(find.text('Reset appearance settings'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('reset-appearance-submit')));
    await tester.pumpAndSettle();
    expect(mounted.service.categories, [PreferenceCategory.appearance]);

    await _ensureVisible(
      tester,
      find.byKey(const ValueKey('reset-all-settings-action')),
    );
    await tester.tap(find.byKey(const ValueKey('reset-all-settings-action')));
    await tester.pumpAndSettle();
    final submit = find.byKey(const ValueKey('reset-all-settings-submit'));
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('reset-all-settings-confirm')),
      'DELETE',
    );
    await tester.pump();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(mounted.service.allSettingsResets, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reset appearance updates the live app settings only', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      PreferencesStore.accentColorKey: 0xFF123456,
      PreferencesStore.reduceMotionKey: true,
      PreferencesStore.audioLanguageKey: 'eng,jpn',
    });
    final prefs = await SharedPreferences.getInstance();
    final coverDir = Directory.systemTemp.createTempSync('hialyth_reset_live_');
    addTearDown(() => coverDir.deleteSync(recursive: true));
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        animeRepoProvider.overrideWithValue(_UnusedAnimeRepository()),
        mangaRepoProvider.overrideWithValue(MemoryMangaRepository()),
        mangaCoverDirectoryProvider.overrideWithValue(coverDir),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openAdvanced(tester);
    await _ensureVisible(
      tester,
      find.byKey(const ValueKey('reset-appearance-action')),
    );
    await tester.tap(find.byKey(const ValueKey('reset-appearance-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reset-appearance-submit')));
    await tester.pumpAndSettle();

    expect(prefs.containsKey(PreferencesStore.accentColorKey), isFalse);
    expect(prefs.containsKey(PreferencesStore.reduceMotionKey), isFalse);
    expect(prefs.getString(PreferencesStore.audioLanguageKey), 'eng,jpn');
    expect(
      container.read(settingsProvider).accentColorValue,
      PreferencesStore.defaultAccentColorValue,
    );
    expect(container.read(settingsProvider).reduceMotion, isFalse);
    expect(container.read(settingsProvider).audioLanguage, 'eng,jpn');
    expect(tester.takeException(), isNull);
  });

  testWidgets('library removal and full reset require explicit DELETE', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final mounted = await _mount(tester);
    await tester.pumpWidget(mounted.widget);
    await tester.pumpAndSettle();
    await _openAdvanced(tester);

    await tester.tap(find.byKey(const ValueKey('clear-library-action')));
    await tester.pumpAndSettle();
    final animeSubmit = find.byKey(const ValueKey('clear-library-submit'));
    expect(tester.widget<FilledButton>(animeSubmit).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('clear-library-confirm')),
      'DELETE',
    );
    await tester.pump();
    await tester.tap(animeSubmit);
    await tester.pumpAndSettle();
    expect(mounted.service.animeRemovals, 1);

    await _ensureVisible(
      tester,
      find.byKey(const ValueKey('clear-manga-library-action')),
    );
    await tester.tap(find.byKey(const ValueKey('clear-manga-library-action')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('clear-manga-library-confirm')),
      'DELETE',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('clear-manga-library-submit')));
    await tester.pumpAndSettle();
    expect(mounted.service.mangaRemovals, 1);

    await _ensureVisible(
      tester,
      find.byKey(const ValueKey('full-reset-action')),
    );
    await tester.tap(find.byKey(const ValueKey('full-reset-action')));
    await tester.pumpAndSettle();
    final fullSubmit = find.byKey(const ValueKey('full-reset-submit'));
    expect(tester.widget<FilledButton>(fullSubmit).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('full-reset-confirm')),
      'DELETE',
    );
    await tester.pump();
    await tester.tap(fullSubmit);
    await tester.pumpAndSettle();
    expect(mounted.service.fullResets, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'partial cache reset explains remaining steps and retries only them',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final mounted = await _mount(tester);
      mounted.service.nextClearCacheOutcome = Partial(
        const ResetProgress(
          applied: {ResetStep.covers},
          remaining: {ResetStep.archiveCache, ResetStep.imageCache},
        ),
        OperationFailure(
          OperationAttempt('reset'),
          'archiveCache',
          StateError('cache rejected'),
          StackTrace.current,
          reason: FailureReason.writeRejected,
        ),
      );
      await tester.pumpWidget(mounted.widget);
      await tester.pumpAndSettle();
      await _openAdvanced(tester);

      await tester.tap(find.byKey(const ValueKey('clear-cache-action')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('clear-cache-submit')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Completed: Cached covers. Remaining: Archive cache, Image cache. '
          'Try again to finish only the remaining steps.',
        ),
        findsOneWidget,
      );
      expect(mounted.service.clearCacheSteps, [null]);

      mounted.service.nextClearCacheOutcome = Applied(
        const ResetProgress(
          applied: {ResetStep.archiveCache, ResetStep.imageCache},
          remaining: {},
        ),
      );
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(mounted.service.clearCacheSteps, [
        null,
        {ResetStep.archiveCache, ResetStep.imageCache},
      ]);
    },
  );

  testWidgets('reset refreshes live providers after the settings route pops', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      PreferencesStore.accentColorKey: 0xFF123456,
    });
    final prefs = await SharedPreferences.getInstance();
    final coverDir = Directory.systemTemp.createTempSync('hialyth_reset_pop_');
    addTearDown(() => coverDir.deleteSync(recursive: true));
    final gate = Completer<void>();
    final service = _FakeResetService()
      ..clearCacheGate = gate
      ..nextClearCacheOutcome = const Applied(
        ResetProgress(applied: {ResetStep.preferences}, remaining: {}),
      )
      ..beforeClearCache = () async {
        await PreferencesStore(prefs)
            .resetCategory(PreferenceCategory.appearance);
      };
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        animeRepoProvider.overrideWithValue(_UnusedAnimeRepository()),
        mangaRepoProvider.overrideWithValue(MemoryMangaRepository()),
        mangaCoverDirectoryProvider.overrideWithValue(coverDir),
        appDataResetServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                ),
                child: const Text('Open settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    await _openAdvanced(tester);
    await tester.tap(find.byKey(const ValueKey('clear-cache-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('clear-cache-submit')));
    await tester.pump();
    expect(container.read(settingsProvider).accentColorValue, 0xFF123456);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);

    gate.complete();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).accentColorValue,
      PreferencesStore.defaultAccentColorValue,
    );
  });

  testWidgets('reset action is disabled while maintenance is active', (
    tester,
  ) async {
    final mounted = await _mount(tester);
    final gate = Completer<void>();
    mounted.service.clearCacheGate = gate;
    await tester.pumpWidget(mounted.widget);
    await tester.pumpAndSettle();
    await _openAdvanced(tester);

    await tester.tap(find.byKey(const ValueKey('clear-cache-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('clear-cache-submit')));
    await tester.pump();
    expect(
      tester
          .widget<ListTile>(find.byKey(const ValueKey('clear-cache-action')))
          .onTap,
      isNull,
    );

    gate.complete();
    await tester.pumpAndSettle();
    expect(mounted.service.cacheClears, 1);
  });
}
