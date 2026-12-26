import 'package:flutter_test/flutter_test.dart';
import 'package:nekaido_pre/utils/media_label_formatter.dart';

void main() {
  const safEpisode =
      'content://com.android.externalstorage.documents/tree/primary%3ADownload%2FAnime/document/primary%3ADownload%2FAnime%2F%5BNC-Raws%5D%20Show%20-%2001%20%5B1080p%5D.mkv';
  const safArchive =
      'content://com.android.externalstorage.documents/document/primary%3ADownload%2F%5BNC-Raws%5D%20Show.cbz';

  test('decodes SAF document URIs into readable names and details', () {
    expect(
      MediaLabelFormatter.displayName(safEpisode),
      '[NC-Raws] Show - 01 [1080p].mkv',
    );
    expect(
      MediaLabelFormatter.detailedLocation(safEpisode),
      'primary:Download/Anime/[NC-Raws] Show - 01 [1080p].mkv',
    );
    expect(MediaLabelFormatter.displayName(safArchive), '[NC-Raws] Show.cbz');
    expect(
      MediaLabelFormatter.displayName(
        'content://provider/tree/primary%3AAnime%2FShow',
      ),
      'Show',
    );
    expect(
      MediaLabelFormatter.displayName(
        'content://provider/tree/primary%3AAnime%2FShow/',
      ),
      'Show',
    );
  });

  test('decodes Cyrillic, Japanese, spaces and query/fragment suffixes', () {
    final encodedDoc = Uri.encodeComponent(
      'primary:Библиотека/Аниме/Серия 02 - 日本語.mkv',
    );
    final uri = 'content://provider/document/$encodedDoc?version=2#playback';
    expect(MediaLabelFormatter.displayName(uri), 'Серия 02 - 日本語.mkv');
    expect(
      MediaLabelFormatter.detailedLocation(uri),
      'primary:Библиотека/Аниме/Серия 02 - 日本語.mkv',
    );

    expect(
      MediaLabelFormatter.displayName(
        'content://provider//tree//primary%3AAnime//document//'
        'primary%3AAnime%2FEpisode%2001.mkv',
      ),
      'Episode 01.mkv',
    );
    expect(
      MediaLabelFormatter.displayName(
        'content://provider/document/'
        '%D0%90%D0%BD%D0%B8%D0%BC%D0%B5%2F'
        '%D0%A1%D0%B5%D1%80%D0%B8%D1%8F%2001.mkv',
      ),
      'Серия 01.mkv',
    );
  });

  test('formats playback positions as m:ss', () {
    expect(MediaLabelFormatter.playbackTime(0), '0:00');
    expect(MediaLabelFormatter.playbackTime(5), '0:05');
    expect(MediaLabelFormatter.playbackTime(125), '2:05');
    expect(MediaLabelFormatter.playbackTime(8 * 60 + 24), '8:24');
    expect(MediaLabelFormatter.playbackTime(3600), '60:00');
    expect(MediaLabelFormatter.playbackTime(-5), '0:00');
  });

  test('tolerates malformed percent sequences and keeps them literal', () {
    expect(
      MediaLabelFormatter.displayName('/library/100% done.mkv'),
      '100% done.mkv',
    );
    expect(MediaLabelFormatter.displayName('/library/file%2'), 'file%2');
    expect(
      MediaLabelFormatter.displayName('/library/100%25%20done%2%ZZ.mkv'),
      '100% done%2%ZZ.mkv',
    );
    expect(
      MediaLabelFormatter.displayName('/library/%FF%20clip.mkv'),
      '%FF clip.mkv',
    );
    expect(
      MediaLabelFormatter.displayName('/library/%D0%9F%D0.mkv'),
      'П%D0.mkv',
    );
    expect(
      MediaLabelFormatter.displayName(
        'content://provider/document/%E3%82%A2%E3%83%8B%E3%83%A1.cbz',
      ),
      'アニメ.cbz',
    );
  });

  test('handles local and Windows paths without filesystem access', () {
    expect(
      MediaLabelFormatter.displayName(
        '/storage/emulated/0/Anime/Show/Episode 01.mkv',
      ),
      'Episode 01.mkv',
    );
    expect(
      MediaLabelFormatter.detailedLocation('/storage/emulated/0/Anime/Show'),
      '/storage/emulated/0/Anime/Show',
    );
    expect(
      MediaLabelFormatter.displayName(r'C:\Library\Show\Episode 01.mkv'),
      'Episode 01.mkv',
    );
    expect(
      MediaLabelFormatter.detailedLocation(r'C:\Library\Show'),
      'C:/Library/Show',
    );
    expect(MediaLabelFormatter.displayName(' /library//Show// '), 'Show');
    expect(
      MediaLabelFormatter.detailedLocation(' /library//Show// '),
      '/library/Show',
    );
    expect(MediaLabelFormatter.displayName(''), '');
    expect(MediaLabelFormatter.detailedLocation(''), '');
    expect(MediaLabelFormatter.displayName('/'), '/');
  });

  test('keeps trailing folder segments and disambiguates equal leaves', () {
    expect(
      MediaLabelFormatter.folderLabel(
        'content://provider/tree/primary%3ADownload%2FManga',
      ),
      'Download / Manga',
    );
    expect(
      MediaLabelFormatter.folderLabels([
        'content://provider/tree/primary%3AAnime%2FManga',
        'content://provider/tree/primary%3ADownload%2FManga',
      ]),
      ['Anime / Manga', 'Download / Manga'],
    );
    expect(
      MediaLabelFormatter.folderLabels([
        'content://provider/tree/primary%3ADownload%2FAnime%2FManga',
        'content://provider/tree/primary%3AArchive%2FAnime%2FManga',
      ]),
      ['Download / Anime / Manga', 'Archive / Anime / Manga'],
    );
    expect(
      MediaLabelFormatter.folderLabels([
        'content://provider/tree/primary%3AAnime%2FManga',
        'content://provider/tree/1234-ABCD%3AAnime%2FManga',
      ]),
      ['primary / Anime / Manga', '1234-ABCD / Anime / Manga'],
    );
    expect(
      MediaLabelFormatter.folderLabels([
        '/library/Anime/Manga',
        '/backup/Anime/Manga',
      ]),
      ['library / Anime / Manga', 'backup / Anime / Manga'],
    );
    expect(MediaLabelFormatter.folderLabels(['/first', '/second', '/']), [
      'first',
      'second',
      '/',
    ]);
  });

  test('file labels disambiguate duplicate basenames deterministically', () {
    final paths = [
      '/library/Season 1/01.mkv',
      '/library/Season 2/01.mkv',
      '/library/Season 2/02.mkv',
    ];
    expect(MediaLabelFormatter.fileLabels(paths), [
      'Season 1 / 01.mkv',
      'Season 2 / 01.mkv',
      '02.mkv',
    ]);
    expect(MediaLabelFormatter.fileLabels(paths.reversed), [
      '02.mkv',
      'Season 2 / 01.mkv',
      'Season 1 / 01.mkv',
    ]);

    final safCopies = [
      'content://provider/document/'
          '${Uri.encodeComponent('primary:Download/Сезон 1/01.mkv')}',
      'content://provider/document/'
          '${Uri.encodeComponent('primary:Download/Сезон 2/01.mkv')}',
    ];
    expect(MediaLabelFormatter.fileLabels(safCopies), [
      'Сезон 1 / 01.mkv',
      'Сезон 2 / 01.mkv',
    ]);
    expect(MediaLabelFormatter.fileLabels(const []), isEmpty);
    expect(MediaLabelFormatter.fileLabels(['', '']), ['', '']);
  });
}
