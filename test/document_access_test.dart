import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/android_documents.dart';
import 'package:nekaido_pre/data/services/app_data_reset_service.dart';
import 'package:nekaido_pre/data/services/document_access.dart';
import 'package:nekaido_pre/data/services/manga_documents.dart';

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
    'missing or partial SAF payload cannot replace the saved tree',
    () async {
      for (final result in [
        {'name': 'A B'},
        {
          'entries': [
            {'name': '01.cbz'},
          ],
        },
      ]) {
        messenger.setMockMethodCallHandler(channel, (_) async => result);
        await expectLater(
          manga.scanTree(root),
          throwsA(isA<MangaDocumentsException>()),
        );
      }
      messenger.setMockMethodCallHandler(channel, (_) async => {'entries': []});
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
          'scan' => [
            {'name': '01.MKV', 'uri': '$root/document/video'},
          ],
          'scanTree' => {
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
      expect(await AndroidDocuments.exists(entry.uri), isTrue);
      expect(await manga.readBytes(entry.uri), [1, 2]);
      expect(
        await manga.materialize(file, cacheKey: 'key', overwrite: true),
        '/cache/01.cbz',
      );
      expect(calls.last.arguments, {
        'uri': file,
        'cacheKey': 'key',
        'overwrite': true,
      });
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
    },
  );

  test(
    'revoked grants surface scan failures instead of empty libraries',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'document_access', message: 'revoked');
      });
      expect(await AndroidDocuments.exists(file), isFalse);
      await expectLater(
        AndroidDocuments.scan(root),
        throwsA(isA<PlatformException>()),
      );
      await expectLater(
        manga.scanTree(root),
        throwsA(isA<MangaDocumentsException>()),
      );
    },
  );
}
