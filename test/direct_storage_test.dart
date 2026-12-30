import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/operation.dart';
import 'package:nekaido_pre/data/services/android_documents.dart';
import 'package:nekaido_pre/data/services/direct_storage.dart';
import 'package:nekaido_pre/data/services/manga_documents.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('hialyth/direct_storage');
  const storage = DirectStorage(android: true);
  const tree =
      'content://com.android.externalstorage.documents/tree/primary%3AShows';
  const path = '/storage/emulated/0/Shows';
  const cloud = 'content://example.provider/tree/primary%3AShows';
  const alias = '$tree%2F';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  late String permission;
  late bool readable;
  late bool grant;

  setUp(() {
    calls.clear();
    permission = 'available';
    readable = true;
    grant = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'resolve':
          return {tree, alias}.contains(call.arguments['uri']) ? path : null;
        case 'validate':
          expect(call.arguments['path'], path);
          if (permission != 'granted') return 'access_denied';
          return readable ? 'available' : 'unavailable';
        case 'status':
          return permission;
        case 'request':
          if (grant) permission = 'granted';
          return grant;
        default:
          fail('Unexpected method ${call.method}');
      }
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<String?> choose({
    String picked = tree,
    List<String> roots = const [],
    bool? choice = true,
  }) => storage.chooseRoot(
    picked,
    existingRoots: roots,
    askForDirectAccess: () async {
      calls.add('prompt');
      return choice;
    },
  );

  test('a direct path needs a user grant and successful listing', () async {
    grant = true;
    expect(await choose(), path);
    expect(calls, ['resolve', 'status', 'prompt', 'request', 'validate']);
    calls.clear();
    readable = false;
    expect(await choose(), tree);
    expect(calls, ['resolve', 'status', 'validate']);
  });

  test('decline and denial retain SAF, dismiss cancels the add', () async {
    expect(await choose(choice: null), isNull);
    expect(await choose(choice: false), tree);
    expect(calls, isNot(contains('request')));
    expect(await choose(), tree);
    expect(calls.where((c) => c == 'request'), hasLength(1));
    expect(calls, isNot(contains('validate')));
  });

  test(
    'unmapped providers, unsupported devices and desktop never prompt',
    () async {
      expect(await choose(picked: cloud), cloud);
      permission = 'unsupported';
      expect(await choose(), tree);
      expect(
        await const DirectStorage(android: false).chooseRoot(
          path,
          existingRoots: [],
          askForDirectAccess: () async => fail('prompt'),
        ),
        path,
      );
      expect(calls, ['resolve', 'resolve', 'status']);
    },
  );

  test(
    'reselecting preserves stored identity even after a grant change',
    () async {
      expect(await choose(roots: [path], choice: false), isNull);
      expect(calls, ['resolve', 'status', 'prompt']);
      calls.clear();
      expect(await choose(roots: [path]), isNull);
      grant = true;
      expect(await choose(roots: [path]), path);
      expect(calls.where((method) => method == 'request'), hasLength(2));
      calls.clear();
      permission = 'granted';
      expect(await choose(roots: [tree]), tree);
      expect(await choose(roots: [alias]), alias);
      expect(calls, everyElement('resolve'));
    },
  );

  test(
    'reconnecting a different folder does not prompt for broad access',
    () async {
      final selected = await storage.chooseRoot(
        tree,
        existingRoots: const ['/another'],
        allowNewDirectRoot: false,
        askForDirectAccess: () async => fail('unexpected prompt'),
      );
      expect(selected, tree);
      expect(calls, ['resolve']);
    },
  );

  test('missing bridge can only fall back for a newly picked tree', () async {
    messenger.setMockMethodCallHandler(channel, null);
    expect(await choose(), tree);
    await storage.requireRoot(tree);
    await expectLater(
      storage.requireRoot(path),
      throwsA(isA<PlatformException>()),
    );
  });

  test(
    'direct probes distinguish revocation, unmount and confirmed deletion',
    () async {
      final dir = Directory.systemTemp.createTempSync('direct-probe');
      addTearDown(() => dir.deleteSync(recursive: true));
      Future<FailureReason> probe(String name) async {
        final result = await AndroidDocuments.probe(
          '${dir.path}/$name',
          directStorage: storage,
          logFailure: false,
        );
        return (result as OperationFailure).reason;
      }

      expect(await probe('missing.mkv'), FailureReason.accessDenied);
      permission = 'granted';
      expect(await probe('missing.mkv'), FailureReason.missing);
      expect(await probe('unmounted/movie.mkv'), FailureReason.unavailable);
    },
  );

  test(
    'Android local archives are read in place without materialization',
    () async {
      final source = AndroidMangaSourceAccess();
      const archive = '$path/Vol 01.cbz';
      expect(await source.localPath(archive, cacheKey: 'fixture'), archive);
      expect(calls, isEmpty);
    },
  );
}
