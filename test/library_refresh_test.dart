@Tags(['slow'])
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/file_discovery_service.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/library/library_toolbar.dart';
import 'package:nekaido_pre/presentation/library_screen.dart';
import 'package:nekaido_pre/presentation/settings/settings_screen.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/scan_provider.dart';
import 'package:nekaido_pre/providers/settings_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Scanner extends Fake implements FileDiscoveryService {
  final calls = <String>[];
  final gates = <String, Completer<ScanResult>>{};
  final failures = <String>{};
  final warnings = <String>{};
  bool honorCancellation = true;

  Completer<ScanResult> gateFor(String folder) =>
      gates.putIfAbsent(folder, Completer<ScanResult>.new);

  @override
  Future<ScanResult> scanAndGroupFiles(
    String folderPath, {
    bool Function()? isCancelled,
    Future<void>? cancellation,
  }) async {
    calls.add(folderPath);
    if (failures.remove(folderPath)) {
      throw StateError('Folder unavailable');
    }
    final gate = gates[folderPath];
    if (gate != null) {
      if (honorCancellation && cancellation != null) {
        return Future.any([
          gate.future,
          cancellation.then((_) => const ScanResult(cancelled: true)),
        ]);
      }
      return gate.future;
    }
    return ScanResult(
      committed: true,
      warnings: warnings.contains(folderPath)
          ? const ['Metadata unavailable']
          : const [],
    );
  }
}

List<Anime> _library([int count = 10]) => [
  for (var i = 1; i <= count; i++)
    Anime()
      ..id = i
      ..title = count == 1 ? 'Orbit' : 'Orbit $i',
];

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'has_seen_vpn_warning': true,
      'library_folders': ['/first', '/second'],
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => false,
        );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('window_manager'), null);
  });

  Future<ProviderContainer> mount(
    WidgetTester tester,
    _Scanner scanner, {
    int screen = 0,
    Size? size,
    List<Anime> animes = const [],
    double textScale = 1,
  }) async {
    if (size != null) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          scannerProvider.overrideWithValue(scanner),
          libraryProvider.overrideWith((ref) => Stream.value(animes)),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: LibraryScreen(key: ValueKey(screen)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(LibraryScreen)),
    );
  }

  Future<void> openSettingsLibrary(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Library navigation'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(Drawer), matching: find.text('Settings')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
    final libraryChip = find.widgetWithText(ChoiceChip, 'Library');
    await tester.ensureVisible(libraryChip);
    await tester.pumpAndSettle();
    await tester.tap(libraryChip);
    await tester.pumpAndSettle();
  }

  Finder drawerRescan() => find.descendant(
    of: find.byType(Drawer),
    matching: find.text('Rescan Anime'),
  );

  InkWell drawerRescanInk(WidgetTester tester) => tester.widget<InkWell>(
    find.ancestor(of: drawerRescan(), matching: find.byType(InkWell)).first,
  );

  Future<void> openDrawer(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Library navigation'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> closeDrawer(WidgetTester tester) async {
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.tapAt(Offset(size.width - 12, size.height / 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> tapRescanInDrawer(
    WidgetTester tester, {
    bool close = true,
  }) async {
    await openDrawer(tester);
    await tester.ensureVisible(drawerRescan());
    await tester.pump();
    await tester.tap(drawerRescan());
    await tester.pump();
    if (close) await closeDrawer(tester);
  }

  testWidgets('Anime folders shows the saved sources without starting a scan', (
    tester,
  ) async {
    final scanner = _Scanner();
    await mount(tester, scanner, size: const Size(390, 800));
    await openDrawer(tester);
    await tester.tap(find.byKey(const ValueKey('anime-drawer-folders')));
    await tester.pumpAndSettle();
    expect(find.text('Anime folders'), findsOneWidget);
    expect(find.text('first'), findsOneWidget);
    expect(find.text('second'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('anime-sheet-add-folder')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('anime-sheet-rescan')), findsOneWidget);
    expect(scanner.calls, isEmpty);
  });

  testWidgets('opening and recreating the library never starts a scan', (
    tester,
  ) async {
    final scanner = _Scanner();
    await mount(tester, scanner);
    expect(scanner.calls, isEmpty);
    await mount(tester, scanner, screen: 1);
    expect(scanner.calls, isEmpty);
    await openDrawer(tester);
    expect(drawerRescanInk(tester).onTap, isNotNull);
  });

  testWidgets(
    'refresh scans saved folders once and disables duplicate actions',
    (tester) async {
      final scanner = _Scanner();
      final first = scanner.gateFor('/first');
      final container = await mount(tester, scanner);
      await openDrawer(tester);
      await tester.tap(drawerRescan());
      await tester.pump();
      expect(scanner.calls, ['/first']);
      expect(drawerRescanInk(tester).onTap, isNull);
      expect(container.read(scanProvider).running, isTrue);
      await tester.tap(drawerRescan());
      expect(scanner.calls, ['/first']);

      first.complete(const ScanResult());
      await tester.pumpAndSettle();
      expect(scanner.calls, ['/first', '/second']);
      expect(container.read(scanProvider).completed, 2);
      expect(container.read(savedFoldersProvider), ['/first', '/second']);
      expect(drawerRescanInk(tester).onTap, isNotNull);
    },
  );

  testWidgets('refresh is disabled without saved folders on a narrow phone', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final scanner = _Scanner();
    await mount(tester, scanner);
    await openDrawer(tester);
    expect(drawerRescanInk(tester).onTap, isNull);
    expect(scanner.calls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'rescan stays disabled without saved folders in drawer and settings',
    (tester) async {
      SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
      final scanner = _Scanner();
      await mount(tester, scanner, size: const Size(390, 800));

      await tester.tap(find.byTooltip('Library navigation'));
      await tester.pumpAndSettle();
      final drawerRescan = find.descendant(
        of: find.byType(Drawer),
        matching: find.text('Rescan Anime'),
      );
      final drawerInk = tester.widget<InkWell>(
        find.ancestor(of: drawerRescan, matching: find.byType(InkWell)).first,
      );
      expect(drawerInk.onTap, isNull);
      expect(scanner.calls, isEmpty);

      await tester.tap(
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Settings'),
        ),
      );
      await tester.pumpAndSettle();
      final libraryChip = find.widgetWithText(ChoiceChip, 'Library');
      await tester.ensureVisible(libraryChip);
      await tester.pumpAndSettle();
      await tester.tap(libraryChip);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Rescan Library'),
            )
            .onPressed,
        isNull,
      );
      expect(scanner.calls, isEmpty);
    },
  );

  testWidgets('a failed refresh can retry only the failed folder', (
    tester,
  ) async {
    final scanner = _Scanner()..failures.add('/second');
    final container = await mount(tester, scanner);
    await openDrawer(tester);
    await tester.tap(drawerRescan());
    await tester.pumpAndSettle();
    expect(container.read(scanProvider).errors, ['/second']);
    expect(container.read(savedFoldersProvider), ['/first', '/second']);
    expect(
      find.text('Scan incomplete. Imported titles are kept.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(scanner.calls, ['/first', '/second', '/second']);
    expect(container.read(scanProvider).errors, isEmpty);
  });

  testWidgets('a denied folder prompts reconnection and hides provider text', (
    tester,
  ) async {
    final scanner = _Scanner();
    final gate = scanner.gateFor('/private');
    final container = await mount(tester, scanner);
    final pending = container.read(scanProvider.notifier).addFolder('/private');
    gate.completeError(
      PlatformException(code: 'access_denied', message: 'content://private'),
    );
    await pending;
    await tester.pumpAndSettle();
    expect(
      find.text('Folder access denied. Select the folder again to reconnect.'),
      findsOneWidget,
    );
    expect(find.textContaining('private'), findsNothing);
    expect(find.text('Reconnect').hitTestable(), findsOneWidget);
  });

  testWidgets('cancelling refresh does not scan the next saved folder', (
    tester,
  ) async {
    final scanner = _Scanner();
    scanner.gateFor('/first');
    final container = await mount(tester, scanner);
    await tapRescanInDrawer(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(scanner.calls, ['/first']);
    expect(container.read(scanProvider).cancelled, isTrue);
    expect(container.read(scanProvider).attempted, 1);
    expect(container.read(scanProvider).committed, 0);
    expect(container.read(scanProvider).skipped, 1);
    await openDrawer(tester);
    expect(drawerRescanInk(tester).onTap, isNotNull);
  });

  testWidgets(
    'phone refresh shows progress and recovers through the failed folder only',
    (tester) async {
      final scanner = _Scanner()
        ..failures.add('/second')
        ..gateFor('/second');
      final first = scanner.gateFor('/first');
      final container = await mount(
        tester,
        scanner,
        size: const Size(390, 800),
        animes: _library(1),
      );
      expect(find.text('Orbit'), findsOneWidget);
      await tapRescanInDrawer(tester);
      expect(container.read(scanProvider).running, isTrue);
      expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      expect(find.text('Orbit'), findsOneWidget);
      await openDrawer(tester);
      await tester.tap(drawerRescan());
      expect(scanner.calls, ['/first']);
      await tester.pump(const Duration(seconds: 2));
      expect(container.read(scanProvider).running, isTrue);
      expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);
      await closeDrawer(tester);

      first.complete(const ScanResult());
      await tester.pumpAndSettle();
      expect(container.read(scanProvider).errors, ['/second']);
      expect(find.text('Try again').hitTestable(), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pump();
      expect(scanner.calls, ['/first', '/second', '/second']);
      expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
      scanner.gates['/second']!.complete(const ScanResult());
      await tester.pumpAndSettle();
      expect(container.read(scanProvider).errors, isEmpty);
      expect(find.text('Scan completed!').hitTestable(), findsOneWidget);
      expect(find.text('Scanning folder...'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'fixed toolbar keeps status and cancel when a scan starts from the drawer',
    (tester) async {
      final scanner = _Scanner();
      final first = scanner.gateFor('/first');
      final container = await mount(
        tester,
        scanner,
        size: const Size(390, 800),
        animes: _library(),
      );
      final toolbar = find.byKey(const ValueKey('library-toolbar'));
      await tester.dragFrom(const Offset(200, 620), const Offset(0, -260));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(toolbar).height,
        closeTo(kLibraryToolbarHeight, .5),
      );

      await openDrawer(tester);
      await tester.tap(drawerRescan());
      await tester.pump();
      expect(scanner.calls, ['/first']);
      expect(container.read(scanProvider).running, isTrue);
      expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);

      await closeDrawer(tester);
      expect(
        tester.getSize(toolbar).height,
        closeTo(kLibraryToolbarHeight, .5),
      );
      expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
      expect(find.text('Cancel').hitTestable(), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(scanner.calls, ['/first']);
      expect(container.read(scanProvider).cancelled, isTrue);
      expect(
        find
            .text('Scan cancelled. Already imported files are kept.')
            .hitTestable(),
        findsOneWidget,
      );
      expect(first.isCompleted, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('settings shows scan status, cancel and failed-folder retry', (
    tester,
  ) async {
    final scanner = _Scanner()
      ..failures.add('/second')
      ..gateFor('/second');
    final first = scanner.gateFor('/first');
    final container = await mount(
      tester,
      scanner,
      size: const Size(390, 800),
      animes: _library(1),
    );
    await openSettingsLibrary(tester);
    final rescan = find.widgetWithText(ElevatedButton, 'Rescan Library');
    await tester.ensureVisible(rescan);
    await tester.pumpAndSettle();

    await tester.tap(rescan);
    await tester.pump();
    expect(container.read(scanProvider).running, isTrue);
    expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    expect(tester.widget<ElevatedButton>(rescan).onPressed, isNull);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(scanner.calls, ['/first']);
    expect(container.read(scanProvider).cancelled, isTrue);
    expect(
      find
          .text('Scan cancelled. Already imported files are kept.')
          .hitTestable(),
      findsOneWidget,
    );
    expect(tester.widget<ElevatedButton>(rescan).onPressed, isNotNull);

    await tester.tap(rescan);
    await tester.pump();
    expect(scanner.calls, ['/first', '/first']);
    expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
    first.complete(const ScanResult());
    await tester.pumpAndSettle();
    expect(container.read(scanProvider).errors, ['/second']);
    expect(find.text('Try again').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(scanner.calls, ['/first', '/first', '/second', '/second']);
    expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
    scanner.gates['/second']!.complete(const ScanResult());
    await tester.pumpAndSettle();
    expect(container.read(scanProvider).errors, isEmpty);
    expect(find.text('Scan completed!').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel keeps stopping pending until native I/O returns', (
    tester,
  ) async {
    final scanner = _Scanner()..honorCancellation = false;
    final first = scanner.gateFor('/first');
    final container = await mount(
      tester,
      scanner,
      size: const Size(390, 800),
      animes: _library(1),
    );
    await tapRescanInDrawer(tester);
    expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(container.read(scanProvider).running, isTrue);
    expect(container.read(scanProvider).stopping, isTrue);
    expect(container.read(scanProvider).outcome, ScanOutcome.stopping);
    expect(find.text('Stopping scan...').hitTestable(), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    expect(scanner.calls, ['/first']);

    first.complete(const ScanResult());
    await tester.pumpAndSettle();
    expect(container.read(scanProvider).running, isFalse);
    expect(container.read(scanProvider).stopping, isFalse);
    expect(container.read(scanProvider).cancelled, isTrue);
    expect(scanner.calls, ['/first']);
    expect(find.text('Stopping scan...'), findsNothing);
    expect(
      find
          .text('Scan cancelled. Already imported files are kept.')
          .hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Orbit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('metadata-only warning stays distinct from local failure', (
    tester,
  ) async {
    final scanner = _Scanner()..warnings.add('/first');
    final container = await mount(
      tester,
      scanner,
      size: const Size(390, 800),
      animes: _library(1),
    );
    await tapRescanInDrawer(tester);
    await tester.pumpAndSettle();
    expect(container.read(scanProvider).errors, isEmpty);
    expect(container.read(scanProvider).warnings, 1);
    expect(container.read(scanProvider).outcome, ScanOutcome.warning);
    expect(
      find
          .text(
            'Local files imported. Some online metadata could not be loaded.',
          )
          .hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Scan completed!'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('800x360 library shows progress and failed-folder retry', (
    tester,
  ) async {
    final scanner = _Scanner()
      ..failures.add('/second')
      ..gateFor('/second');
    final first = scanner.gateFor('/first');
    final container = await mount(
      tester,
      scanner,
      size: const Size(800, 360),
      animes: _library(4),
    );
    await tapRescanInDrawer(tester);
    expect(container.read(scanProvider).running, isTrue);
    expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    first.complete(const ScanResult());
    await tester.pumpAndSettle();
    expect(container.read(scanProvider).errors, ['/second']);
    expect(find.text('Try again').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(scanner.calls, ['/first', '/second', '/second']);
    expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
    scanner.gates['/second']!.complete(const ScanResult());
    await tester.pumpAndSettle();
    expect(container.read(scanProvider).errors, isEmpty);
    expect(find.text('Scan completed!').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320x640 at 1.3 text keeps scan status actions reachable', (
    tester,
  ) async {
    final scanner = _Scanner()..failures.add('/second');
    final first = scanner.gateFor('/first');
    final container = await mount(
      tester,
      scanner,
      size: const Size(320, 640),
      textScale: 1.3,
      animes: _library(1),
    );
    await tapRescanInDrawer(tester);
    expect(find.text('Scanning folder...').hitTestable(), findsOneWidget);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    final cancelRect = tester.getRect(
      find.byKey(const ValueKey('scan-cancel')),
    );
    expect(cancelRect.left, greaterThanOrEqualTo(0));
    expect(cancelRect.right, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);

    first.complete(const ScanResult());
    await tester.pumpAndSettle();
    expect(container.read(scanProvider).errors, ['/second']);
    expect(find.text('Try again').hitTestable(), findsOneWidget);
    final retryRect = tester.getRect(find.byKey(const ValueKey('scan-retry')));
    expect(retryRect.left, greaterThanOrEqualTo(0));
    expect(retryRect.right, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'retrying a failed new folder with no saved roots saves it once',
    (tester) async {
      SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
      final scanner = _Scanner()..failures.add('/new');
      final container = await mount(
        tester,
        scanner,
        size: const Size(390, 800),
        animes: _library(1),
      );
      final first = await container
          .read(scanProvider.notifier)
          .addFolder('/new');
      await tester.pumpAndSettle();

      expect(first.errors, ['/new']);
      expect(first.attempted, 1);
      expect(first.committed, 0);
      expect(first.failed, 1);
      expect(scanner.calls, ['/new']);
      expect(container.read(savedFoldersProvider), isEmpty);
      expect(find.text('Try again').hitTestable(), findsOneWidget);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(scanner.calls, ['/new', '/new']);
      expect(container.read(scanProvider).errors, isEmpty);
      expect(container.read(scanProvider).committed, 1);
      expect(container.read(savedFoldersProvider), ['/new']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('library_folders'), ['/new']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'retrying a failed new folder with one saved root targets only it and survives restart',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'has_seen_vpn_warning': true,
        'library_folders': ['/existing'],
      });
      final scanner = _Scanner()..failures.add('/new');
      final container = await mount(
        tester,
        scanner,
        size: const Size(390, 800),
        animes: _library(1),
      );
      final first = await container
          .read(scanProvider.notifier)
          .addFolder('/new');
      await tester.pumpAndSettle();
      expect(first.errors, ['/new']);
      expect(scanner.calls, ['/new']);
      expect(container.read(savedFoldersProvider), ['/existing']);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(scanner.calls, ['/new', '/new']);
      expect(container.read(savedFoldersProvider), ['/existing', '/new']);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('library_folders'), ['/existing', '/new']);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      final restartedScanner = _Scanner();
      final restarted = await mount(
        tester,
        restartedScanner,
        size: const Size(390, 800),
        animes: _library(1),
      );
      expect(restarted.read(savedFoldersProvider), ['/existing', '/new']);
      await restarted
          .read(scanProvider.notifier)
          .scan(restarted.read(savedFoldersProvider));
      expect(restartedScanner.calls, ['/existing', '/new']);
      expect(prefs.getStringList('library_folders'), ['/existing', '/new']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cancelling enrichment after local commit still saves the new root',
    (tester) async {
      SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
      final scanner = _Scanner()..honorCancellation = false;
      final gate = scanner.gateFor('/new');
      final container = await mount(
        tester,
        scanner,
        size: const Size(390, 800),
        animes: _library(1),
      );
      final pending = container.read(scanProvider.notifier).addFolder('/new');
      await tester.pump();
      expect(scanner.calls, ['/new']);
      container.read(scanProvider.notifier).cancel();
      expect(container.read(scanProvider).stopping, isTrue);
      gate.complete(const ScanResult(committed: true, cancelled: true));
      await pending;
      await tester.pumpAndSettle();

      expect(container.read(scanProvider).cancelled, isTrue);
      expect(container.read(scanProvider).committed, 1);
      expect(container.read(savedFoldersProvider), ['/new']);
      expect(
        (await SharedPreferences.getInstance()).getStringList(
          'library_folders',
        ),
        ['/new'],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'cancelling before local commit keeps a failed new root unsaved',
    (tester) async {
      SharedPreferences.setMockInitialValues({'has_seen_vpn_warning': true});
      final scanner = _Scanner()..honorCancellation = false;
      final gate = scanner.gateFor('/new');
      final container = await mount(
        tester,
        scanner,
        size: const Size(390, 800),
        animes: _library(1),
      );
      final pending = container.read(scanProvider.notifier).addFolder('/new');
      await tester.pump();
      container.read(scanProvider.notifier).cancel();
      gate.complete(const ScanResult(cancelled: true));
      await pending;
      await tester.pumpAndSettle();

      expect(container.read(scanProvider).cancelled, isTrue);
      expect(container.read(scanProvider).committed, 0);
      expect(container.read(savedFoldersProvider), isEmpty);
      expect(
        (await SharedPreferences.getInstance()).getStringList(
          'library_folders',
        ),
        isNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'removing an anime source during scan updates roots only and keeps shared manga source',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'has_seen_vpn_warning': true,
        'library_folders': ['/shared'],
        'manga_folders': ['/shared'],
      });
      final scanner = _Scanner();
      final gate = scanner.gateFor('/shared');
      final container = await mount(
        tester,
        scanner,
        size: const Size(390, 800),
        animes: _library(1),
      );
      await openSettingsLibrary(tester);
      final rescan = find.widgetWithText(ElevatedButton, 'Rescan Library');
      await tester.ensureVisible(rescan);
      await tester.pumpAndSettle();
      await tester.tap(rescan);
      await tester.pump();
      expect(container.read(scanProvider).running, isTrue);

      final remove = find.byTooltip('Remove from sources');
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(container.read(savedFoldersProvider), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('library_folders'), isEmpty);
      expect(prefs.getStringList('manga_folders'), ['/shared']);
      expect(container.read(scanProvider).running, isTrue);

      gate.complete(const ScanResult(committed: true));
      await tester.pumpAndSettle();
      expect(container.read(scanProvider).committed, 1);
      expect(container.read(scanProvider).errors, isEmpty);
      expect(scanner.calls, ['/shared']);

      expect(
        await container
            .read(savedFoldersProvider.notifier)
            .addFolder('/shared'),
        isTrue,
      );
      expect(container.read(savedFoldersProvider), ['/shared']);
      expect(prefs.getStringList('library_folders'), ['/shared']);
      expect(prefs.getStringList('manga_folders'), ['/shared']);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      final restarted = await mount(
        tester,
        _Scanner(),
        size: const Size(390, 800),
        animes: _library(1),
      );
      expect(restarted.read(savedFoldersProvider), ['/shared']);
      expect(prefs.getStringList('manga_folders'), ['/shared']);
      expect(tester.takeException(), isNull);
    },
  );
}
