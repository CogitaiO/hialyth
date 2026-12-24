import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_archive_reader.dart';
import 'package:nekaido_pre/data/services/manga_source.dart';

import 'manga_test_support.dart';

String _comicInfoXml({
  String series = 'Test Series',
  String title = 'Chapter 1',
  String writer = 'Test Writer',
  String summary = 'A short summary.',
  String? readingDirection = 'RightToLeft',
  String? manga,
  String genre = 'Action, Comedy',
  String volume = '2',
  String number = '7',
  String pages = '''
    <Pages>
      <Page Image="0" Type="FrontCover" />
      <Page Image="1" Type="Other" />
    </Pages>''',
}) =>
    '''<?xml version="1.0" encoding="utf-8"?>
<ComicInfo xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <Series>$series</Series>
  <Title>$title</Title>
  <Writer>$writer</Writer>
  <Summary>$summary</Summary>
  ${readingDirection == null ? '' : '<ReadingDirection>$readingDirection</ReadingDirection>'}
  ${manga == null ? '' : '<Manga>$manga</Manga>'}
  <Genre>$genre</Genre>
  <Volume>$volume</Volume>
  <Number>$number</Number>
  $pages
</ComicInfo>''';

Uint8List _lieAboutComicInfoSize(Uint8List archive, int fakeSize) {
  final bytes = Uint8List.fromList(archive);
  final data = ByteData.sublistView(bytes);
  for (var offset = 0; offset + 46 <= bytes.length; offset++) {
    if (data.getUint32(offset, Endian.little) != 0x02014b50) continue;
    final nameLength = data.getUint16(offset + 28, Endian.little);
    final extraLength = data.getUint16(offset + 30, Endian.little);
    final commentLength = data.getUint16(offset + 32, Endian.little);
    if (offset + 46 + nameLength > bytes.length) continue;
    final name = utf8.decode(
      bytes.sublist(offset + 46, offset + 46 + nameLength),
    );
    if (name == 'ComicInfo.xml') {
      data.setUint32(offset + 24, fakeSize, Endian.little);
      return bytes;
    }
    offset += 45 + nameLength + extraLength + commentLength;
  }
  throw StateError('ComicInfo.xml central directory entry not found');
}

void main() {
  late Directory temp;
  late MangaArchiveRegistry registry;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('hialyth_manga_comic_info_');
    registry = MangaArchiveRegistry(const LocalMangaSourceAccess());
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  Future<String> writeCbz(Map<String, List<int>> files) async {
    final path = '${temp.path}/chapter.cbz';
    await File(path).writeAsBytes(buildCbz(files));
    return path;
  }

  test('reads ComicInfo fields from a CBZ archive', () async {
    final path = await writeCbz({
      '1.jpg': [1],
      'ComicInfo.xml': _comicInfoXml().codeUnits,
    });

    final info = await registry.readComicInfo(path, cacheKey: 'comic');
    expect(info, isNotNull);
    expect(info!.series, 'Test Series');
    expect(info.title, 'Chapter 1');
    expect(info.writer, 'Test Writer');
    expect(info.summary, 'A short summary.');
    expect(info.readingDirection, 'RightToLeft');
    expect(info.genres, ['Action', 'Comedy']);
    expect(info.volume, 2);
    expect(info.number, 7);
    expect(info.frontCoverIndex, 0);
  });

  test('listing CBZ entries exposes whether ComicInfo exists', () async {
    final withInfo = await writeCbz({
      '1.jpg': [1],
      'ComicInfo.xml': _comicInfoXml().codeUnits,
    });
    final entries = await registry.listEntries(withInfo, cacheKey: 'comic');
    expect(entries, isNotEmpty);
    expect(entries.every((entry) => entry.hasComicInfo), isTrue);

    final withoutInfo = await writeCbz({
      '1.jpg': [1],
    });
    final plainEntries = await registry.listEntries(
      withoutInfo,
      cacheKey: 'plain',
    );
    expect(plainEntries.every((entry) => entry.hasComicInfo), isFalse);
    expect(
      await registry.readComicInfo(withoutInfo, cacheKey: 'plain'),
      isNull,
    );
  });

  test(
    'malformed ComicInfo and malformed optional values are handled',
    () async {
      final malformed = await writeCbz({
        '1.jpg': [1],
        'ComicInfo.xml': '<ComicInfo><Series>Broken'.codeUnits,
      });
      expect(
        await registry.readComicInfo(malformed, cacheKey: 'malformed'),
        isNull,
      );

      final partial = await writeCbz({
        '1.jpg': [1],
        'ComicInfo.xml': _comicInfoXml(
          volume: 'not-a-number',
          number: '?',
          pages: '''
    <Pages>
      <Page Image="oops" Type="FrontCover" />
      <Page Image="2" Type="FrontCover" />
    </Pages>''',
        ).codeUnits,
      });
      final info = await registry.readComicInfo(partial, cacheKey: 'partial');
      expect(info, isNotNull);
      expect(info!.series, 'Test Series');
      expect(info.volume, isNull);
      expect(info.number, isNull);
      expect(info.frontCoverIndex, 2);
    },
  );

  test(
    'maps Manga YesAndRightToLeft to rtl alongside ReadingDirection',
    () async {
      final mangaOnly = await writeCbz({
        '1.jpg': [1],
        'ComicInfo.xml': _comicInfoXml(
          readingDirection: null,
          manga: 'YesAndRightToLeft',
        ).codeUnits,
      });
      final mangaInfo = await registry.readComicInfo(
        mangaOnly,
        cacheKey: 'manga',
      );
      expect(mangaInfo, isNotNull);
      expect(mangaInfo!.readingDirection, 'rtl');

      final explicit = await writeCbz({
        '1.jpg': [1],
        'ComicInfo.xml': _comicInfoXml(
          readingDirection: 'LeftToRight',
          manga: 'YesAndRightToLeft',
        ).codeUnits,
      });
      final explicitInfo = await registry.readComicInfo(
        explicit,
        cacheKey: 'explicit',
      );
      expect(explicitInfo, isNotNull);
      expect(explicitInfo!.readingDirection, 'LeftToRight');
    },
  );

  test('rejects doctype declarations and oversized ComicInfo files', () async {
    final doctype = await writeCbz({
      '1.jpg': [1],
      'ComicInfo.xml':
          '''<?xml version="1.0"?>
<!DOCTYPE ComicInfo [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>
<ComicInfo><Series>&xxe;</Series></ComicInfo>'''
              .codeUnits,
    });
    expect(await registry.readComicInfo(doctype, cacheKey: 'doctype'), isNull);

    final oversized = await writeCbz({
      '1.jpg': [1],
      'ComicInfo.xml': _comicInfoXml(
        summary: 'x' * (maxMangaComicInfoBytes + 1),
      ).codeUnits,
    });
    expect(
      await registry.readComicInfo(oversized, cacheKey: 'oversized'),
      isNull,
    );
  });

  test('caps actual inflated bytes when the declared size lies', () async {
    final xml = _comicInfoXml(
      summary: 'x' * (maxMangaComicInfoBytes + 1),
    ).codeUnits;
    final lying = _lieAboutComicInfoSize(
      buildCbz({
        '1.jpg': [1],
        'ComicInfo.xml': xml,
      }),
      64,
    );
    final path = '${temp.path}/lying.cbz';
    await File(path).writeAsBytes(lying);

    final entries = await registry.listEntries(path, cacheKey: 'lying');
    expect(entries.every((entry) => entry.hasComicInfo), isTrue);
    expect(await registry.readComicInfo(path, cacheKey: 'lying'), isNull);
  });
}
