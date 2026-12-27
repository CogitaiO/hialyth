import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nekaido_pre/core/diagnostics/diagnostic_report.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/l10n/app_localizations.dart';
import 'package:nekaido_pre/presentation/settings/diagnostic_report_screen.dart';
import 'package:nekaido_pre/providers/diagnostics_provider.dart';
import 'package:nekaido_pre/theme/app_theme.dart';

void main() {
  const channel = MethodChannel('hialyth/diagnostics');
  late DiagnosticReport snapshot;
  setUpAll(() async {
    snapshot = await DiagnosticReport.create(
      environment: const {'version': '0.7.4-beta.6'},
      summary: const {},
      current: const [
        {'schema': 1, 'event': 'app.startup.completed', 'level': 'info'},
      ],
    );
  });

  Future<void> mount(WidgetTester tester, {bool failFirst = false}) async {
    var attempts = 0;
    await tester.binding.setSurfaceSize(const Size(340, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          diagnosticReportProvider(false).overrideWith((_) async {
            if (failFirst && attempts++ == 0) {
              throw StateError('private details');
            }
            return snapshot;
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.4)),
            child: child!,
          ),
          home: const DiagnosticReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.scrollUntilVisible(
      target,
      130,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'review does not share; one explicit tap sends exactly the preview',
    (tester) async {
      final pending = Completer<void>();
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        await pending.future;
        return null;
      });
      await mount(tester);
      await tap(tester, 'environment.json');
      expect(find.textContaining('0.7.4-beta.6'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      await tap(tester, 'Share ZIP');
      await tester.tap(find.text('Share ZIP'));
      await tester.pump();
      expect(calls.single.method, 'share');
      expect(calls.single.arguments, {
        'id': snapshot.id,
        'bytes': snapshot.bytes,
      });
      pending.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pending share expires and late completion cannot launch another chooser',
    (tester) async {
      final pending = Completer<void>();
      var calls = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls++;
        await pending.future;
        return null;
      });
      await mount(tester);
      await tap(tester, 'Share ZIP');
      await tester.pump(const Duration(seconds: 16));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sharing took too long'), findsOneWidget);
      pending.complete();
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'creation and sharing failures are recoverable and hide private errors',
    (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        throw PlatformException(
          code: 'storage_failed',
          message: 'private details',
        );
      });
      await mount(tester, failFirst: true);
      expect(find.text('Share ZIP'), findsNothing);
      expect(find.textContaining('private details'), findsNothing);
      await tap(tester, 'Retry');
      await tap(tester, 'Share ZIP');
      expect(find.textContaining('Could not open sharing'), findsOneWidget);
      expect(find.textContaining('private details'), findsNothing);
      expect(AppLog.recent.last.event, 'diagnostics.share.failed');
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
    },
  );
}
