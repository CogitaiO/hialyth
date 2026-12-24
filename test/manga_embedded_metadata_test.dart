import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_cover_cache.dart';
import 'package:nekaido_pre/data/services/manga_scanner.dart';

import 'manga_test_support.dart';

void main() {
  late Directory root;
  late MangaScanner scanner;

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('hialyth_comicinfo_');
    addTearDown(() => temp.deleteSync(recursive: true));
    root = Directory('${temp.path}/Downloads')..createSync();
    scanner = MangaScanner(
      coverCache: MangaCoverCache(Directory('${temp.path}/covers')),
      background: false,
    );
  });

  test(
    'embedded series and cover survive repeat scans without reordering pages',
    () async {
      File('${root.path}/cover.png').writeAsBytesSync([99]);
      File('${root.path}/Title Vol 3.cbz').writeAsBytesSync(
        buildCbz({
          '001.jpg': [1],
          '002.jpg': [2],
          '003.jpg': [3],
          'ComicInfo.xml': utf8.encode('''
        <ComicInfo>
          <Series>Collected Stories</Series><Title>Winter</Title>
          <Writer>J. Lee</Writer><Summary>A story.</Summary>
          <Genre>Drama, History</Genre><Manga>YesAndRightToLeft</Manga>
          <Pages><Page Image="2" Type="FrontCover"/></Pages>
        </ComicInfo>'''),
        }),
      );
      var result = await scanner.scan(root.path);
      for (var pass = 0; pass < 2; pass++) {
        if (pass == 1) {
          result = await scanner.scan(root.path, cachedLibrary: result.mangas);
        }
        final manga = result.mangas.single;
        expect(manga.title, 'Collected Stories');
        expect(manga.author, 'J. Lee');
        expect(manga.description, 'A story.');
        expect(manga.genres, ['Drama', 'History']);
        expect(result.readingDirections[manga.sourceKey], 'rtl');
        final chapter = manga.chapters.single;
        expect(chapter.title, 'Winter');
        expect(chapter.stableKey, 'archive:Title Vol 3.cbz');
        expect(chapter.pages.map((p) => p.archiveEntry), [
          '001.jpg',
          '002.jpg',
          '003.jpg',
        ]);
        expect(File(manga.coverCachePath!).readAsBytesSync(), [3]);
      }
    },
  );

  test(
    'malformed metadata leaves a usable archive and explicit cover',
    () async {
      File('${root.path}/Story Vol 5.cbz').writeAsBytesSync(
        buildCbz({
          '001.png': [1],
          'cover.png': [2],
          'ComicInfo.xml': utf8.encode('<ComicInfo>'),
        }),
      );
      final manga = (await scanner.scan(root.path)).mangas.single;
      expect(manga.title, 'Story');
      expect(manga.chapters.single.title, 'Vol. 5');
      expect(File(manga.coverCachePath!).readAsBytesSync(), [2]);
    },
  );
}
