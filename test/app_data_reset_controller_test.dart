import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/services/app_data_reset_service.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:nekaido_pre/data/services/preferences_store.dart';
import 'package:nekaido_pre/providers/app_data_reset_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:nekaido_pre/providers/scan_provider.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'manga_test_support.dart';

class _UnusedAnimeRepository extends Fake implements AnimeRepository {}

class _GatedDiscovery extends Fake implements FileDiscoveryService {
  final started = Completer<void>();
  final gate = Completer<void>();
  int calls = 0;

  @override
  Future<ScanResult> scanAndGroupFiles(
    String folderPath, {
    bool Function()? isCancelled,
    Future<void>? cancellation,
  }) async {
    calls++;
    if (!started.isCompleted) started.complete();
    await gate.future;
    return const ScanResult();
  }
}

class _FakeResetService extends Fake implements AppDataResetService {
  int cacheClears = 0;
  Completer<void>? cacheGate;
  OperationOutcome<ResetProgress> outcome = const Applied(
    ResetProgress(applied: {}, remaining: {}),
  );
  Future<void> Function()? onClear;

  @override
  Future<OperationOutcome<ResetProgress>> clearCache({
    Set<ResetStep>? steps,
  }) async {
    cacheClears++;
    final gate = cacheGate;
    if (gate != null) await gate.future;
    await onClear?.call();
    return outcome;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('active scan blocks reset until the scan finishes', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final cover = Directory.systemTemp.createTempSync('hialyth_reset_ctrl_');
    addTearDown(() => cover.deleteSync(recursive: true));
    final discovery = _GatedDiscovery();
    final resetService = _FakeResetService();
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        animeRepoProvider.overrideWithValue(_UnusedAnimeRepository()),
        mangaRepoProvider.overrideWithValue(MemoryMangaRepository()),
        mangaCoverDirectoryProvider.overrideWithValue(cover),
        scannerProvider.overrideWithValue(discovery),
        appDataResetServiceProvider.overrideWithValue(resetService),
      ],
    );
    addTearDown(container.dispose);

    final scan = container.read(scanProvider.notifier).scan(['content://root']);
    await discovery.started.future;
    final outcome = await container
        .read(appDataResetControllerProvider.notifier)
        .clearCache();
    expect(outcome, isA<OperationFailure>());
    expect((outcome as OperationFailure).stage, 'busy');
    expect(resetService.cacheClears, 0);

    discovery.gate.complete();
    await scan;
    final next = await container
        .read(appDataResetControllerProvider.notifier)
        .clearCache();
    expect(next, isA<Applied<ResetProgress>>());
    expect(resetService.cacheClears, 1);
  });

  test('active reset blocks a conflicting new scan', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final cover = Directory.systemTemp.createTempSync('hialyth_reset_ctrl2_');
    addTearDown(() => cover.deleteSync(recursive: true));
    final discovery = _GatedDiscovery();
    final resetService = _FakeResetService();
    final gate = Completer<void>();
    resetService.cacheGate = gate;
    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        animeRepoProvider.overrideWithValue(_UnusedAnimeRepository()),
        mangaRepoProvider.overrideWithValue(MemoryMangaRepository()),
        mangaCoverDirectoryProvider.overrideWithValue(cover),
        scannerProvider.overrideWithValue(discovery),
        appDataResetServiceProvider.overrideWithValue(resetService),
      ],
    );
    addTearDown(container.dispose);

    final reset = container
        .read(appDataResetControllerProvider.notifier)
        .clearCache();
    await Future<void>.delayed(Duration.zero);
    final blocked = await container.read(scanProvider.notifier).scan([
      'content://blocked',
    ]);
    expect(blocked.blockedByMaintenance, isTrue);
    expect(blocked.errors, isEmpty);
    expect(blocked.outcome, ScanOutcome.failed);
    expect(discovery.calls, 0);

    gate.complete();
    expect(await reset, isA<Applied<ResetProgress>>());
    expect(resetService.cacheClears, 1);
  });

  test(
    'reset refreshes preference-backed providers without a widget route',
    () async {
      SharedPreferences.setMockInitialValues({
        PreferencesStore.accentColorKey: 0xFF123456,
      });
      final prefs = await SharedPreferences.getInstance();
      final cover = Directory.systemTemp.createTempSync('hialyth_reset_ctrl3_');
      addTearDown(() => cover.deleteSync(recursive: true));
      final resetService = _FakeResetService()
        ..outcome = const Applied(
          ResetProgress(applied: {ResetStep.preferences}, remaining: {}),
        )
        ..onClear = () async {
          await PreferencesStore(prefs)
              .resetCategory(PreferenceCategory.appearance);
        };
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          animeRepoProvider.overrideWithValue(_UnusedAnimeRepository()),
          mangaRepoProvider.overrideWithValue(MemoryMangaRepository()),
          mangaCoverDirectoryProvider.overrideWithValue(cover),
          appDataResetServiceProvider.overrideWithValue(resetService),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(settingsProvider).accentColorValue, 0xFF123456);
      final outcome = await container
          .read(appDataResetControllerProvider.notifier)
          .clearCache();
      expect(outcome, isA<Applied<ResetProgress>>());
      expect(
        container.read(settingsProvider).accentColorValue,
        PreferencesStore.defaultAccentColorValue,
      );
    },
  );
}
