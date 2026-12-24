import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/data/services/manga_filename_parser.dart';

void main() {
  group('parseMangaFilename', () {
    test('parses the repeated-series Kotteri pattern', () {
      final result = parseMangaFilename(
        'Kotteri_Manga-Vual_1_Vual-Tom-1.897105 (1).cbz',
      );

      expect(result.rawTitle, 'Kotteri_Manga-Vual_1_Vual-Tom-1.897105 (1)');
      expect(result.copyBase, 'Kotteri_Manga-Vual_1_Vual-Tom-1.897105');
      expect(result.seriesTitle, 'Vual');
      expect(result.volumeNumber, 1);
      expect(result.chapterNumber, isNull);
      expect(result.isDuplicateCopy, isTrue);
      expect(result.displayTitle, 'Vol. 1');
      expect(result.confident, isTrue);
    });

    test('supports all listed volume labels and separators', () {
      final cases = <String, int>{
        'Vual Vol. 2.cbz': 2,
        'Vual_Volume_3.cbz': 3,
        'Vual-Tom-4.cbz': 4,
        'Vual Tome 5.cbz': 5,
        'Vual_Том_6.cbz': 6,
        'Vual.Книга.7.cbz': 7,
        'Vual Book 8.cbz': 8,
        'Vual_Volume_09.CBZ': 9,
      };

      for (final entry in cases.entries) {
        final result = parseMangaFilename(entry.key);
        expect(result.seriesTitle, 'Vual', reason: entry.key);
        expect(result.volumeNumber, entry.value, reason: entry.key);
        expect(result.displayTitle, 'Vol. ${entry.value}', reason: entry.key);
        expect(result.confident, isTrue, reason: entry.key);
      }
    });

    test('formats chapter and combined volume/chapter display titles', () {
      final ch = parseMangaFilename('Vual - Ch. 12.cbz');
      expect(ch.seriesTitle, 'Vual');
      expect(ch.volumeNumber, isNull);
      expect(ch.chapterNumber, 12);
      expect(ch.displayTitle, 'Ch. 12');
      expect(ch.confident, isTrue);

      final chapter = parseMangaFilename('Vual_Chapter_7.cbz');
      expect(chapter.seriesTitle, 'Vual');
      expect(chapter.chapterNumber, 7);
      expect(chapter.displayTitle, 'Ch. 7');

      final cyrillic = parseMangaFilename('Vual_Глава_3.cbz');
      expect(cyrillic.seriesTitle, 'Vual');
      expect(cyrillic.chapterNumber, 3);
      expect(cyrillic.displayTitle, 'Ch. 3');

      final both = parseMangaFilename('Vual_Vol_2_Ch_15.cbz');
      expect(both.seriesTitle, 'Vual');
      expect(both.volumeNumber, 2);
      expect(both.chapterNumber, 15);
      expect(both.displayTitle, 'Vol. 2 · Ch. 15');
      expect(both.confident, isTrue);
    });

    test('cleans separators in multi-word series names', () {
      expect(
        parseMangaFilename('My_Hero_Academia_Vol_4.cbz').seriesTitle,
        'My Hero Academia',
      );
      expect(
        parseMangaFilename('My.Hero.Academia.Tom.3.cbz').seriesTitle,
        'My Hero Academia',
      );
      expect(
        parseMangaFilename('Spider-Man_Vol_2.cbz').seriesTitle,
        'Spider-Man',
      );
    });

    test(
      'does not collapse repeated final words without a numeric separator',
      () {
        final result = parseMangaFilename(
          'The End of the World at the End Vol 1.cbz',
        );
        expect(result.seriesTitle, 'The End of the World at the End');
        expect(result.volumeNumber, 1);
        expect(result.chapterNumber, isNull);
        expect(result.displayTitle, 'Vol. 1');
        expect(result.confident, isTrue);

        final fallback = parseMangaFilename(
          'The End of the World at the End.cbz',
        );
        expect(fallback.seriesTitle, isNull);
        expect(fallback.displayTitle, fallback.rawTitle);
        expect(fallback.confident, isFalse);
      },
    );

    test('strips dotted and bracketed source identifiers', () {
      final dotted = parseMangaFilename('Vual_Vol_2.897105.cbz');
      expect(dotted.seriesTitle, 'Vual');
      expect(dotted.volumeNumber, 2);
      expect(dotted.displayTitle, 'Vol. 2');
      expect(dotted.copyBase, 'Vual_Vol_2.897105');

      final bracket = parseMangaFilename('[897105]Vual_Tom_3.cbz');
      expect(bracket.seriesTitle, 'Vual');
      expect(bracket.volumeNumber, 3);
      expect(bracket.displayTitle, 'Vol. 3');
    });

    test(
      'parses a repeated-series chapter pattern without explicit markers',
      () {
        final result = parseMangaFilename('Kotteri_Manga-Vual_5_Vual.cbz');
        expect(result.seriesTitle, 'Vual');
        expect(result.volumeNumber, isNull);
        expect(result.chapterNumber, 5);
        expect(result.displayTitle, 'Ch. 5');
        expect(result.confident, isTrue);

        final withVolume = parseMangaFilename(
          'Kotteri_Manga-Vual_5_Vual-Tom-2.cbz',
        );
        expect(withVolume.seriesTitle, 'Vual');
        expect(withVolume.volumeNumber, 2);
        expect(withVolume.chapterNumber, isNull);
        expect(withVolume.displayTitle, 'Vol. 2');
      },
    );

    test('rejects ambiguous or conflicting explicit volume markers', () {
      final cases = <String>[
        'Vual_Vol_1_Vol_2.cbz',
        'Vual_Tom_1_Volume_2.cbz',
        'Vual_Vol_1-2.cbz',
        'Vual_Vol_1.5.cbz',
        'Vual_Ch_1_Ch_2.cbz',
      ];

      for (final name in cases) {
        final result = parseMangaFilename(name);
        expect(result.rawTitle, name.substring(0, name.length - 4));
        expect(result.seriesTitle, isNull, reason: name);
        expect(result.volumeNumber, isNull, reason: name);
        expect(result.chapterNumber, isNull, reason: name);
        expect(result.displayTitle, result.rawTitle, reason: name);
        expect(result.confident, isFalse, reason: name);
      }
    });

    test('recognizes browser duplicate suffixes only', () {
      final copy = parseMangaFilename('My Series (2).cbz');
      expect(copy.rawTitle, 'My Series (2)');
      expect(copy.copyBase, 'My Series');
      expect(copy.isDuplicateCopy, isTrue);
      expect(copy.seriesTitle, isNull);
      expect(copy.displayTitle, 'My Series (2)');
      expect(copy.confident, isFalse);

      final windowsCopy = parseMangaFilename('My Series - Copy.cbz');
      expect(windowsCopy.copyBase, 'My Series');
      expect(windowsCopy.isDuplicateCopy, isTrue);

      final year = parseMangaFilename('My Series (2020).cbz');
      expect(year.copyBase, 'My Series (2020)');
      expect(year.isDuplicateCopy, isFalse);

      final titled = parseMangaFilename('My Series (Special).cbz');
      expect(titled.copyBase, 'My Series (Special)');
      expect(titled.isDuplicateCopy, isFalse);

      final notZero = parseMangaFilename('My Series (0).cbz');
      expect(notZero.isDuplicateCopy, isFalse);
    });

    test('uses a conservative raw fallback without markers', () {
      final plain = parseMangaFilename('One Piece.cbz');
      expect(plain.rawTitle, 'One Piece');
      expect(plain.copyBase, 'One Piece');
      expect(plain.seriesTitle, isNull);
      expect(plain.volumeNumber, isNull);
      expect(plain.chapterNumber, isNull);
      expect(plain.displayTitle, 'One Piece');
      expect(plain.confident, isFalse);

      final underscored = parseMangaFilename('One_Piece.cbz');
      expect(underscored.rawTitle, 'One_Piece');
      expect(underscored.seriesTitle, isNull);
      expect(underscored.displayTitle, 'One_Piece');
      expect(underscored.confident, isFalse);
    });

    test('parses standalone volume labels without a series prefix', () {
      final result = parseMangaFilename('Vol 1.cbz');
      expect(result.seriesTitle, isNull);
      expect(result.volumeNumber, 1);
      expect(result.displayTitle, 'Vol. 1');
      expect(result.confident, isTrue);
    });

    test('rejects ambiguous labels inside words and bare numbers', () {
      final negatives = <String>[
        'Volcano 01.cbz',
        'Tomato Soup 2.cbz',
        'Notebook 3.cbz',
        'Chapterhouse 4.cbz',
        'Томск 5.cbz',
        'Книгарня 6.cbz',
        'One Piece 2.cbz',
        'Book Club.cbz',
        'Love Love.cbz',
        'Vual Chapter.cbz',
      ];

      for (final name in negatives) {
        final result = parseMangaFilename(name);
        expect(result.seriesTitle, isNull, reason: name);
        expect(result.volumeNumber, isNull, reason: name);
        expect(result.chapterNumber, isNull, reason: name);
        expect(result.displayTitle, result.rawTitle, reason: name);
        expect(result.confident, isFalse, reason: name);
      }
    });

    test('ignores directories and handles case-insensitive extensions', () {
      final result = parseMangaFilename('/library/Vual/Том 2.CBZ');
      expect(result.rawTitle, 'Том 2');
      expect(result.seriesTitle, isNull);
      expect(result.volumeNumber, 2);
      expect(result.displayTitle, 'Vol. 2');
      expect(result.confident, isTrue);
    });
  });
}
