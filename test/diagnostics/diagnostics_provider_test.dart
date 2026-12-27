import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/core/logger.dart';
import 'package:nekaido_pre/data/repositories/anime_repository.dart';
import 'package:nekaido_pre/data/repositories/manga_repository.dart';
import 'package:nekaido_pre/domain/anime.dart';
import 'package:nekaido_pre/domain/manga.dart';
import 'package:nekaido_pre/providers/diagnostics_provider.dart';
import 'package:nekaido_pre/providers/library_provider.dart';
import 'package:nekaido_pre/providers/manga_provider.dart';
import 'package:nekaido_pre/providers/repositories_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Anime extends Fake implements AnimeRepository {
  @override
  Future<List<Anime>> getAllAnimes() async => [
    Anime()
      ..title = 'PrivateTitle'
      ..episodePaths = ['content://PrivateTitle/1', 'content://PrivateTitle/2'],
  ];
}

class _Manga extends Fake implements MangaRepository {
  @override
  Future<List<Manga>> getAllMangas() async => throw StateError('PrivateTitle');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a failing library still permits a report without leaking data or sending it', () async {
    SharedPreferences.setMockInitialValues({
      'library_folders': ['content://PrivateTitle/anime'],
      'manga_folders': ['/home/PrivateTitle/manga'],
      'audio_language': 'PrivateTitle',
    });
    final covers = Directory.systemTemp.createTempSync('diagnostic_covers');
    addTearDown(() => covers.delete(recursive: true));
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPrefsProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        animeRepoProvider.overrideWithValue(_Anime()),
        mangaRepoProvider.overrideWithValue(_Manga()),
        mangaCoverDirectoryProvider.overrideWithValue(covers),
      ],
    );
    addTearDown(container.dispose);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('hialyth/diagnostics');
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return {'sdk': 36, 'version': '0.7.4-beta.6', 'serial': 'PrivateTitle'};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await initLogger(fileLogging: false);
    addTearDown(AppLog.resetForTests);
    AppLog.error(
      'PrivateTitle',
      event: 'player.video.load.failed',
      error: StateError('PrivateTitle'),
    );
    final provider = diagnosticReportProvider(false);
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);
    final report = await container.read(provider.future);
    expect(calls, ['environment']);
    expect(report.files.toString(), isNot(contains('PrivateTitle')));
    final library = jsonDecode(report.files['library-summary.json']!);
    expect(library['animeFolders'], 1);
    expect(library['mangaFolders'], 1);
    expect(library['documentFolders'], 1);
    expect(library['animeTitles'], 1);
    expect(library['episodes'], 2);
    expect(library.containsKey('mangaTitles'), isFalse);
    expect(
      report.files['logs/current.jsonl'],
      contains('diagnostics.counts.failed'),
    );
    expect(
      report.files['logs/current.jsonl'],
      contains('player.video.load.failed'),
    );
  });
}
