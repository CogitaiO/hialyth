import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';
import 'package:isar_community/isar.dart';
import 'package:window_manager/window_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:discord_rpc/discord_rpc.dart';

import 'dart:async';
import 'dart:io';

import 'core/logger.dart';
import 'core/operation.dart';
import 'core/startup.dart';
import 'presentation/settings/diagnostic_report_screen.dart';
import 'core/logging/log_bindings.dart';
import 'core/frame_metrics.dart';
import 'domain/anime.dart';
import 'domain/manga.dart';
import 'data/repositories/anime_repository.dart';
import 'data/repositories/manga_repository.dart';
import 'data/services/preferences_store.dart';
import 'data/services/startup_migrations.dart';
import 'providers/repositories_provider.dart';
import 'providers/manga_provider.dart';
import 'presentation/library/media_library_shell.dart';
import 'providers/library_provider.dart';
import 'providers/settings_provider.dart';
import 'theme/app_theme.dart';
import 'theme/app_theme_extension.dart';
import 'theme/app_motion.dart';
import 'l10n/app_localizations.dart';
import 'presentation/debug/design_system_gallery.dart';
import 'demo/showcase_fixtures.dart';
import 'demo/showcase_storage.dart';

bool _showcasePreferencesPrefixSet = false;
LogBindings? _logBindings;
Future<void>? _launch;
Startup? _startup;

Future<void> main() => runHialyth();

Future<void> runHialyth({bool showcaseMode = false}) =>
    _launch ??= _launchApplication(showcaseMode);

Future<void> _launchApplication(bool showcaseMode) async {
  WidgetsFlutterBinding.ensureInitialized();
  _logBindings ??= LogBindings();
  final startup = _startup ??= _createStartup(showcaseMode);
  final outcome = await startup.run();
  if (outcome is OperationFailure) {
    _launch = null;
    runApp(
      StartupErrorApp(
        stage: StartupStage.values.byName(outcome.stage),
        onRetry: () {
          if (_launch != null) return;
          runApp(const StartupErrorApp());
          runHialyth(showcaseMode: showcaseMode);
        },
      ),
    );
  }
}

Startup _createStartup(bool showcaseMode) {
  late SharedPreferences prefs;
  late Directory databaseDirectory;
  late AnimeRepository repository;
  late MangaRepository mangaRepository;
  var retryDefaults = false;
  return Startup({
    StartupStage.logging: () => initLogger(),
    StartupStage.media: () {
      MediaKit.ensureInitialized();
      startFrameMetrics();
    },
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
      StartupStage.desktop: () =>
          initializeDesktopIntegration(showcaseMode: showcaseMode),
    StartupStage.preferences: () async {
      if (showcaseMode && !_showcasePreferencesPrefixSet) {
        SharedPreferences.setPrefix(ShowcaseStorage.preferencesPrefix);
        _showcasePreferencesPrefixSet = true;
      }
      prefs = await SharedPreferences.getInstance();
    },
    StartupStage.defaults: () async {
      // Re-read after rejection: an optimistic cached value is not proof
      // that the previous write reached storage.
      if (retryDefaults) await prefs.reload();
      retryDefaults = true;
      await PreferencesStore(prefs).ensureMetadataSourceDefaults();
    },
    StartupStage.directory: () async {
      databaseDirectory = showcaseMode
          ? Directory(
              ShowcaseStorage.databasePath(
                (await getApplicationSupportDirectory()).path,
              ),
            )
          : await getApplicationDocumentsDirectory();
      if (showcaseMode) {
        await databaseDirectory.create(recursive: true);
      }
    },
    StartupStage.animeDatabase: () async {
      final isar = await Isar.open([
        AnimeSchema,
      ], directory: databaseDirectory.path);
      repository = AnimeRepository(isar);
    },
    StartupStage.normalization: () async {
      await migrateLegacyProgressStatusesOnce(
        repository: repository,
        preferences: PreferencesStore(prefs),
        markerFile: progressStatusMigrationMarkerFile(databaseDirectory),
      );
    },
    StartupStage.mangaDatabase: () async {
      final mangaIsar = await Isar.open(
        [MangaSchema],
        name: 'manga',
        directory: databaseDirectory.path,
      );
      mangaRepository = MangaRepository(mangaIsar);
    },
    if (showcaseMode)
      StartupStage.showcase: () async {
        await ShowcaseFixtures.seedOnFirstLaunch(repository, prefs);
      },
    StartupStage.application: () {
      final mangaCoverDirectory = Directory(
        '${databaseDirectory.path}${Platform.pathSeparator}manga_covers',
      );
      runApp(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            animeRepoProvider.overrideWithValue(repository),
            mangaRepoProvider.overrideWithValue(mangaRepository),
            mangaCoverDirectoryProvider.overrideWithValue(mangaCoverDirectory),
            sharedPrefsProvider.overrideWithValue(prefs),
          ],
          child: MyApp(showcaseMode: showcaseMode),
        ),
      );
    },
  }, onWaiting: (stage) => runApp(StartupErrorApp(stage: stage)));
}

/// Optional desktop integration failures must not abort core startup.
@visibleForTesting
Future<void> initializeDesktopIntegration({
  bool showcaseMode = false,
  Future<void> Function()? initializeDiscord,
}) async {
  if (!showcaseMode) {
    try {
      if (initializeDiscord != null) {
        await initializeDiscord();
      } else {
        DiscordRPC.initialize();
      }
    } catch (error, stack) {
      AppLog.debug(
        'DiscordRPC initialization failed',
        event: 'discord.init.failed',
        source: 'discord',
        data: {'reason': failureReason(error).name},
        error: error,
        stackTrace: stack,
      );
    }
  }
  await _initializeDesktopWindow();
}

Future<void> _initializeDesktopWindow() async {
  try {
    await windowManager.ensureInitialized();
  } catch (error, stack) {
    AppLog.warning(
      'Desktop window initialization failed.',
      event: 'desktop.window.init.failed',
      source: 'main',
      data: {'reason': failureReason(error).name},
      error: error,
      stackTrace: stack,
    );
    return;
  }

  const windowOptions = WindowOptions(
    size: Size(1280, 720),
    minimumSize: Size(840, 560),
    center: true,
    titleBarStyle: TitleBarStyle.hidden,
  );
  try {
    await windowManager.waitUntilReadyToShow(windowOptions, () {
      unawaited(_showDesktopWindow());
    });
  } catch (error, stack) {
    AppLog.warning(
      'Desktop window setup failed.',
      event: 'desktop.window.setup.failed',
      source: 'main',
      data: {'reason': failureReason(error).name},
      error: error,
      stackTrace: stack,
    );
    // A window can still be hidden if a sizing or positioning call failed
    // before the ready callback ran.
    unawaited(_showDesktopWindow());
  }
}

Future<void> _showDesktopWindow() async {
  try {
    await windowManager.show();
  } catch (error, stack) {
    AppLog.warning(
      'Desktop window could not be shown.',
      event: 'desktop.window.show.failed',
      source: 'main',
      data: {'reason': failureReason(error).name},
      error: error,
      stackTrace: stack,
    );
  }
  try {
    await windowManager.focus();
  } catch (error, stack) {
    AppLog.warning(
      'Desktop window could not be focused.',
      event: 'desktop.window.focus.failed',
      source: 'main',
      data: {'reason': failureReason(error).name},
      error: error,
      stackTrace: stack,
    );
  }
}

class MyApp extends ConsumerWidget {
  const MyApp({super.key, this.showcaseMode = false});
  final bool showcaseMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final accentColorValue = settings.accentColorValue;
    final accentColor = Color(accentColorValue);

    return MaterialApp(
      onGenerateTitle: (context) => showcaseMode
          ? 'Hialyth Showcase'
          : AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.forSelection(
        presetId: settings.themePresetId,
        accent: accentColor,
      ),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routes: {if (kDebugMode) '/_design': (_) => const DesignSystemGallery()},
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations:
              settings.reduceMotion || AppMotion.isReduced(context),
        ),
        child: HeroMode(
          enabled: !(settings.reduceMotion || AppMotion.isReduced(context)),
          // Temporary bridge for unmigrated packages (flutter_colorpicker,
          // talker_flutter, media_kit_video) until they adopt package:material_ui.
          // ignore: deprecated_member_use
          child: MaterialUiCompatibilityBridge(child: child!),
        ),
      ),
      home: MediaLibraryShell(showcaseMode: showcaseMode),
    );
  }
}

class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, this.onRetry, this.stage});
  final VoidCallback? onRetry;
  final StartupStage? stage;

  String _step(AppLocalizations strings) => switch (stage) {
    StartupStage.media => strings.startupMedia,
    StartupStage.preferences ||
    StartupStage.defaults => strings.startupSettings,
    StartupStage.directory || StartupStage.logging => strings.startupStorage,
    StartupStage.animeDatabase ||
    StartupStage.normalization => strings.startupAnime,
    StartupStage.mangaDatabase => strings.startupManga,
    _ => strings.startupApplication,
  };
  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: AppTheme.dark(),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Builder(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    onRetry == null
                        ? AppLocalizations.of(context).startupWaiting
                        : AppLocalizations.of(context).startupFailed,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (stage != null)
                    Text(
                      _step(AppLocalizations.of(context)),
                      textAlign: TextAlign.center,
                    ),
                  Text(
                    onRetry == null
                        ? AppLocalizations.of(context).startupWaitingBody
                        : AppLocalizations.of(context).startupFailedBody,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (onRetry != null)
                    FilledButton(
                      onPressed: onRetry,
                      child: Text(AppLocalizations.of(context).commonRetry),
                    ),
                  if (defaultTargetPlatform == TargetPlatform.android)
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ProviderScope(
                            retry: (_, _) => null,
                            child: const DiagnosticReportScreen(startup: true),
                          ),
                        ),
                      ),
                      child: Text(
                        AppLocalizations.of(context).settingsCreateReport,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
