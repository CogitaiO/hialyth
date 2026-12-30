import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/core/localization/l10n.dart';
import 'package:nekaido_pre/data/services/direct_storage.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/library/direct_storage_actions.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpPrompt(
  WidgetTester tester,
  List<bool?> results, {
  required Size size,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(2),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final navigator = Navigator.maybeOf(context, rootNavigator: true);
              results.add(
                await promptForDirectAccess(
                  navigator: navigator,
                  l10n: context.l10n,
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final size in const [Size(320, 640), Size(640, 320)]) {
    testWidgets(
      'direct access prompt explains scope and returns choices at $size',
      (tester) async {
        final results = <bool?>[];
        await _pumpPrompt(tester, results, size: size);

        Future<void> open() async {
          await tester.tap(find.text('Open'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byKey(directAccessDialogKey), findsOneWidget);
          expect(find.text('Allow all files access?'), findsOneWidget);
          expect(
            find.textContaining('external subtitles and audio'),
            findsOneWidget,
          );
          expect(find.textContaining('folders you add'), findsOneWidget);
          expect(find.text('Stay with system access'), findsOneWidget);
          for (final key in const [
            directAccessCancelKey,
            directAccessStaySystemKey,
            directAccessOpenSettingsKey,
          ]) {
            expect(
              tester.getSize(find.byKey(key)).height,
              greaterThanOrEqualTo(48),
            );
          }
        }

        await open();
        await tester.tap(find.byKey(directAccessCancelKey));
        await tester.pumpAndSettle();

        await open();
        await tester.tap(find.byKey(directAccessStaySystemKey));
        await tester.pumpAndSettle();

        await open();
        await tester.tap(find.byKey(directAccessOpenSettingsKey));
        await tester.pumpAndSettle();

        expect(results, [null, false, true]);
      },
    );
  }

  testWidgets('saved direct roots offer restore while access is revoked', (
    tester,
  ) async {
    var status = 'available';
    const channel = MethodChannel('hialyth/direct_storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return status;
        case 'request':
          status = 'granted';
          return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({
      'library_folders': ['/storage/emulated/0/Anime'],
    });
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(
              children: const [
                DirectStorageRestoreSection(
                  storage: DirectStorage(android: true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tile = find.byKey(const ValueKey('settings-restore-direct-access'));
    expect(tile, findsOneWidget);
    expect(find.text('Restore all files access'), findsOneWidget);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'All files access restored. Rescan folders to refresh the library.',
      ),
      findsOneWidget,
    );
    expect(tile, findsNothing);
  });

  testWidgets('SAF-only saved roots do not show the direct access action', (
    tester,
  ) async {
    const channel = MethodChannel('hialyth/direct_storage');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'status') return 'available';
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({
      'library_folders': [
        'content://com.android.externalstorage/tree/primary%3AAnime',
      ],
    });
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: DirectStorageRestoreSection(
              storage: DirectStorage(android: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('settings-restore-direct-access')),
      findsNothing,
    );
  });
}
