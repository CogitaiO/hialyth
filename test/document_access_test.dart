import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/diagnostics/event_projection.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/services/android_documents.dart';
import 'package:nekaido_pre/data/services/app_data_reset_service.dart';
import 'package:nekaido_pre/data/services/document_access.dart';
import 'package:nekaido_pre/data/services/manga_documents.dart';
import 'package:nekaido_pre/data/services/manga_image_limits.dart';
import 'package:nekaido_pre/data/services/manga_page_loader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('hialyth/android_documents');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const root = 'content://provider/tree/primary%3ADownload%2FA%20B';
  const file = '$root/document/primary%3ADownload%2FA%20B%2F01.cbz';
  const manga = MangaDocuments();
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'SAF image read limit keeps the native cause and its own reason',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'readBytes');
        throw PlatformException(code: 'image_too_large');
      });
      await expectLater(
        manga.readBytes(file),
        throwsA(
          isA<MangaImageException>()
              .having(
                (error) => error.reason,
                'reason',
                MangaImageFailure.tooLarge,
              )
              .having(
                (error) => error.cause,
                'cause',
                isA<PlatformException>(),
              ),
        ),
      );
    },
  );

  test(
    'missing or partial SAF payload cannot replace the saved tree',
    () async {
      for (final result in [
        {'name': 'A B'},
        {
          'complete': true,
          'entries': [
            {'name': '01.cbz'},
          ],
        },
        {'complete': false, 'entries': []},
      ]) {
        messenger.setMockMethodCallHandler(channel, (_) async => result);
        await expectLater(
          manga.scanTree(root),
          throwsA(isA<MangaDocumentsException>()),
        );
      }
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => {'complete': true, 'entries': []},
      );
      expect((await manga.scanTree(root)).entries, isEmpty);
    },
  );

  test(
    'both adapters preserve encoded SAF identifiers on one channel',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'scan' => {
            'complete': true,
            'entries': [
              {'name': '01.MKV', 'uri': '$root/document/video'},
            ],
          },
          'scanTree' => {
            'complete': true,
            'name': 'A B',
            'entries': [
              {
                'relativePath': 'Series/01.cbz',
                'name': '01.cbz',
                'uri': file,
                'isDirectory': false,
                'size': 1 << 33,
              },
            ],
          },
          'exists' || 'checkPermission' => true,
          'materialize' => '/cache/01.cbz',
          'readBytes' => Uint8List.fromList([1, 2]),
          'setCachePins' || 'trimCache' || 'releasePermission' => null,
          _ => throw MissingPluginException(),
        };
      });

      expect(await DocumentAccess.checkPermission(root), isTrue);
      final videos = await AndroidDocuments.scan(root);
      expect(videos.single['uri'], '$root/document/video');
      final tree = await manga.scanTree(root);
      expect(tree.name, 'A B');
      final entry = tree.entries.single;
      expect(entry.uri, file);
      expect(entry.relativePath, 'Series/01.cbz');
      expect(entry.size, 1 << 33);
      expect(entry.lastModified, isNull);
      expect(await AndroidDocuments.probe(entry.uri), isA<Applied<void>>());
      expect(await manga.readBytes(entry.uri), [1, 2]);
      expect(
        await manga.materialize(file, cacheKey: 'key', overwrite: true),
        '/cache/01.cbz',
      );
      expect(calls.last.arguments, containsPair('uri', file));
      expect(calls.last.arguments, containsPair('cacheKey', 'key'));
      expect(calls.last.arguments, containsPair('overwrite', true));
      await manga.setCachePins(['key']);
      await manga.trimCache();
      expect(calls.map((call) => call.method), [
        'checkPermission',
        'scan',
        'scanTree',
        'exists',
        'readBytes',
        'materialize',
        'setCachePins',
        'trimCache',
      ]);
      expect(calls.take(6).map((call) => call.arguments['uri']), [
        root,
        root,
        root,
        file,
        file,
        file,
      ]);
      await DocumentAccess.releasePermission(root);
      expect(calls.last.method, 'releasePermission');
      expect(calls.last.arguments, {'uri': root});
    },
  );

  test(
    'archive cache clear delegates to channel and tolerates desktop hosts',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      await manga.clearCache();
      expect(calls.single.method, 'clearCache');
      expect(calls.single.arguments, isNull);

      messenger.setMockMethodCallHandler(channel, (call) async {
        throw MissingPluginException();
      });
      await expectLater(manga.clearCache(), completes);
    },
  );

  test(
    'archive cleanup reports platform failures to the reset action',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'document_access',
          message: 'cannot delete',
        );
      });
      await expectLater(
        const SystemArchiveCacheCleaner().clear(),
        throwsA(isA<MangaDocumentsException>()),
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'write_rejected', message: 'disk full');
      });
      await expectLater(
        manga.clearCache(),
        throwsA(
          isA<MangaDocumentsException>().having(
            (e) => e.reason,
            'reason',
            FailureReason.writeRejected,
          ),
        ),
      );
      final probe = await AndroidDocuments.probe(file);
      expect((probe as OperationFailure).reason, FailureReason.writeRejected);
    },
  );

  test(
    'missing SAF documents keep the missing reason for probe and reads',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'missing', message: 'private path');
      });
      final probe = await AndroidDocuments.probe(file);
      expect((probe as OperationFailure).reason, FailureReason.missing);
      expect(probe.toString(), isNot(contains('private path')));
      await expectLater(
        manga.readBytes(file),
        throwsA(
          isA<MangaDocumentsException>()
              .having((error) => error.reason, 'reason', FailureReason.missing)
              .having(
                (error) => mangaPageFailureReason(error),
                'page failure reason',
                'missing',
              ),
        ),
      );
    },
  );

  test('revoked grants and unknown replies are not verified absence', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'exists') {
        throw PlatformException(code: 'access_denied', message: 'revoked');
      }
      throw PlatformException(code: 'access_denied', message: 'revoked');
    });
    final denied = await AndroidDocuments.probe(file);
    expect((denied as OperationFailure).reason, FailureReason.accessDenied);
    await expectLater(
      AndroidDocuments.scan(root),
      throwsA(isA<PlatformException>()),
    );
    await expectLater(
      manga.scanTree(root),
      throwsA(isA<MangaDocumentsException>()),
    );

    for (final reply in <Object?>[false, null, 'unavailable']) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'exists' ? reply : null,
      );
      final outcome = await AndroidDocuments.probe(file);
      expect((outcome as OperationFailure).reason, FailureReason.unavailable);
    }

    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'exists' ? 'missing' : null,
    );
    final missing = await AndroidDocuments.probe(file);
    expect((missing as OperationFailure).reason, FailureReason.missing);
  });

  test('probe retries are linked, redacted and log recovery', () async {
    await AppLog.resetForTests();
    addTearDown(AppLog.resetForTests);
    await initLogger(fileLogging: false);
    var available = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (!available) {
        throw PlatformException(code: 'unavailable', message: file);
      }
      return 'available';
    });
    final first = await AndroidDocuments.probe(file) as OperationFailure;
    expect(first.reason, FailureReason.unavailable);
    available = true;
    final retry = await AndroidDocuments.probe(file, retryOf: first.attempt);
    expect(retry, isA<Applied<void>>());
    await AppLog.flush();
    final events = AppLog.recent
        .where(
          (r) =>
              r.event == 'storage.probe.failed' ||
              r.event == 'storage.probe.recovered',
        )
        .map((r) => r.toJson())
        .toList();
    expect(events, hasLength(2));
    final projected = EventProjection().project(events);
    expect(projected.first['event'], 'storage.probe.failed');
    expect(projected.last['event'], 'storage.probe.recovered');
    final firstData = projected.first['data'] as Map;
    final retryData = projected.last['data'] as Map;
    expect(firstData['reason'], 'unavailable');
    expect(firstData['stage'], 'probe');
    expect(retryData['parentOperationId'], firstData['operationId']);
    expect(projected.toString(), isNot(contains(file)));
  });

  test('incomplete scan replies never reconcile and cancel detaches', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {'complete': false, 'entries': []},
    );
    await expectLater(
      DocumentAccess.scanTree(root),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'incomplete'),
      ),
    );
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'complete': true,
        'entries': [
          {'name': 'bad.mkv'},
        ],
      },
    );
    await expectLater(
      AndroidDocuments.scan(root),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'incomplete'),
      ),
    );

    final started = Completer<void>();
    final gate = Completer<Object?>();
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'cancel') return null;
      started.complete();
      await gate.future;
      return 'available';
    });
    final cancellation = Completer<void>();
    final pending = AndroidDocuments.scan(
      root,
      cancellation: cancellation.future,
    );
    await started.future;
    cancellation.complete();
    await expectLater(
      pending,
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'cancelled'),
      ),
    );
    expect(calls.any((c) => c.method == 'cancel'), isTrue);
    final cancel = calls.firstWhere((c) => c.method == 'cancel');
    expect(cancel.arguments['requestId'], isA<int>());
    gate.complete(null);

    final timeoutGate = Completer<Object?>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'cancel') return null;
      return timeoutGate.future;
    });
    await expectLater(
      DocumentAccess.scanTree(root, timeout: const Duration(milliseconds: 80)),
      throwsA(isA<TimeoutException>()),
    );
    timeoutGate.complete(null);
  });
}
